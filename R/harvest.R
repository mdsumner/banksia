#!/usr/bin/env Rscript
## harvest.R
## sources.csv -> DEST as hive-partitioned GeoParquet, native fields kept:
##
##   <DEST>/state=<STATE>/<id>.parquet            one file per service source
##   <DEST>/state=TAS/<id>_<region>.parquet       one file per LGA zip (zipset)
##
## Every source is read straight from its public endpoint by GDAL, reprojected
## to EPSG:7844 (GDA2020 geographic) and written with ogr2ogr's Parquet driver.
## Routes:
##   arcgis   ArcGIS REST MapServer/FeatureServer layer, via the ESRIJSON driver,
##            which pages with resultOffset (FEATURE_SERVER_PAGING, default on)
##   wfs      OGC WFS 2.0 (GeoServer) GetFeature as GeoJSON, keyset-paged on
##            sources.csv 'sort': each page asks for sort > last key seen, so no
##            deep offsets (Vic returns 400/500 for startIndex in the millions).
##            One parquet per page (<id>_<page>.parquet); the cursor is kept in
##            cursor/<id>.txt so a rerun resumes after the last good page
##            (delete it and the pages to start over)
##   zipset   one zip per region; regions come from thelist-opendata's
##            manifest/layers.csv (THELIST_MANIFEST)
##
## Environment:
##   DEST             GDAL path for output (default: out), e.g. /vsis3/bucket/cadastre
##   ID               regex on sources.csv id, e.g. '^(vic|qld)$'
##   OPEN_ONLY=1      skip rows with open != yes (default 1)
##   THELIST_MANIFEST path to thelist-opendata manifest/layers.csv (zipset only)
##   DRY=1            print commands only
##
## Requires GDAL >= 3.9 with the Parquet driver (ogr2ogr --formats | grep -i parquet).

DEST <- Sys.getenv("DEST", "out")
ID <- Sys.getenv("ID", "")
OPEN_ONLY <- Sys.getenv("OPEN_ONLY", "1") == "1"
THELIST_MANIFEST <- Sys.getenv("THELIST_MANIFEST", "../thelist-opendata/manifest/layers.csv")
DRY <- Sys.getenv("DRY", "0") == "1"

Sys.setenv(GDAL_HTTP_MAX_RETRY = "5", GDAL_HTTP_RETRY_DELAY = "10",
           GDAL_HTTP_CONNECTTIMEOUT = "30", GDAL_HTTP_TIMEOUT = "300",
           GDAL_HTTP_USERAGENT = "national-cadastre harvest",
           OGR_ORGANIZE_POLYGONS = "ONLY_CCW")

src <- read.csv("sources.csv", stringsAsFactors = FALSE, na.strings = "")
if (nzchar(ID)) src <- src[grepl(ID, src$id), ]
if (OPEN_ONLY) src <- src[src$open == "yes", ]

lco <- c("-lco", "COMPRESSION=ZSTD", "-lco", "ROW_GROUP_SIZE=65536",
         "-lco", "SORT_BY_BBOX=YES", "-lco", "GEOMETRY_ENCODING=WKB",
         "-lco", "GEOMETRY_NAME=geometry")  # FileGDB sources would otherwise keep SHAPE

run <- function(args, config = character(), quiet = FALSE) {
  cfg <- if (length(config)) as.vector(rbind("--config", names(config), config)) else character()
  args <- c(cfg, args)
  if (!quiet) message("ogr2ogr ", paste(shQuote(args), collapse = " "))
  if (DRY) return(0L)
  system2("ogr2ogr", shQuote(args))
}

out_path <- function(state, name) {
  dir <- file.path(DEST, paste0("state=", state))
  if (!startsWith(DEST, "/vsi")) dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  file.path(dir, paste0(name, ".parquet"))
}

esri_dsn <- function(url, where, page) {
  q <- paste0("where=", utils::URLencode(ifelse(is.na(where), "1=1", where), reserved = TRUE),
              "&outFields=*&returnGeometry=true&f=json",
              "&resultRecordCount=", page)
  paste0("ESRIJSON:", url, "/query?", q)
}

## keyset paging over WFS 2.0: sortBy=<sort>, CQL_FILTER=<sort> > '<last>'.
## The key is compared as a string on both sides (Vic parcel_pfi is a string),
## so sort order and filter agree. Each page is fetched to a temp file, its last
## key read off the text, then converted.
wfs_keyset <- function(s, common) {
  base <- paste0(s$dsn, "?service=WFS&version=2.0.0&request=GetFeature",
                 "&typeNames=", s$layer, "&outputFormat=application/json",
                 "&sortBy=", s$sort, "&count=", s$page_size)
  dir.create("cursor", showWarnings = FALSE)
  curf <- file.path("cursor", paste0(s$id, ".txt"))
  page <- 0L; last <- ""
  if (file.exists(curf)) {
    cur <- strsplit(readLines(curf, warn = FALSE)[1], "\t")[[1]]
    page <- as.integer(cur[1]); last <- if (length(cur) > 1) cur[2] else ""
    message("resuming ", s$id, " at page ", page, " after key '", last, "'")
  }
  key_re <- sprintf('"%s":"?([^",}]*)"?', s$sort)
  tmp <- tempfile(fileext = ".geojson"); on.exit(unlink(tmp))
  repeat {
    url <- base
    if (nzchar(last)) url <- paste0(url, "&CQL_FILTER=",
                                    utils::URLencode(sprintf("%s>'%s'", s$sort, last), reserved = TRUE))
    if (DRY) { message("GET ", url); return(0L) }
    ok <- FALSE
    for (try in 1:5) {
      ok <- tryCatch(download.file(url, tmp, quiet = TRUE, mode = "wb") == 0, error = function(e) FALSE)
      if (ok) break
      message("  page ", page, " failed, retry ", try); Sys.sleep(10 * try)
    }
    if (!ok) { message("giving up at page ", page, "; rerun to resume"); return(1L) }
    txt <- readLines(tmp, warn = FALSE)
    keys <- regmatches(txt, gregexpr(key_re, txt))
    keys <- unlist(keys)
    n <- length(keys)
    if (n == 0L) { message(s$id, ": done, ", page, " pages"); return(0L) }
    out <- out_path(s$state, sprintf("%s_%06d", s$id, page))
    st <- run(c(common, "-overwrite", out, tmp), quiet = TRUE)
    if (!identical(as.integer(st), 0L)) { message("convert failed at page ", page); return(1L) }
    last <- sub(key_re, "\\1", keys[n])
    page <- page + 1L
    writeLines(paste(page, last, sep = "\t"), curf)
    if (page %% 20L == 0L) message("  ", s$id, ": ", page, " pages, last key ", last)
    if (n < s$page_size) { message(s$id, ": done, ", page, " pages"); return(0L) }
  }
}

harvest_one <- function(s) {
  common <- c("-f", "Parquet", "-t_srs", "EPSG:7844", "-nlt", "CONVERT_TO_LINEAR", "-nlt", "PROMOTE_TO_MULTI", lco)
  switch(s$route,
    arcgis = run(c(common, out_path(s$state, s$id), esri_dsn(s$dsn, s$where, s$page_size))),
    wfs = wfs_keyset(s, common),
    zipset = {
      lay <- read.csv(THELIST_MANIFEST, stringsAsFactors = FALSE)
      regions <- unique(lay$region[lay$product == "LIST_PARCELS" & lay$format == "gdb" &
                                   startsWith(lay$layer, "list_parcels")])
      bad <- character()
      for (r in regions) {
        url <- sub("{REGION}", r, s$dsn, fixed = TRUE)
        layer <- sub("{region}", tolower(r), s$layer, fixed = TRUE)
        st <- run(c(common, out_path(s$state, paste0(s$id, "_", tolower(r))),
                    paste0("/vsizip//vsicurl/", url, "/", layer, ".gdb"), layer))
        if (!identical(as.integer(st), 0L)) bad <- c(bad, r)
      }
      if (length(bad)) { message("failed regions: ", paste(bad, collapse = ", ")); 1L } else 0L
    },
    stop("unknown route: ", s$route))
}

for (i in seq_len(nrow(src))) {
  s <- src[i, ]
  message("== ", s$id, " (", s$state, ", ", s$route, ")")
  st <- tryCatch(harvest_one(s), error = function(e) { message("FAILED: ", conditionMessage(e)); 1L })
  if (!identical(as.integer(st), 0L)) message("non-zero status for ", s$id)
}
