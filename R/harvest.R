#!/usr/bin/env Rscript
## harvest.R
## sources.csv -> <DEST>/<dataset>/state=<STATE>/<id>.parquet: one GeoParquet
## per source, the custodian's own fields, GDA2020 (EPSG:7844), multi geometries
## with curves linearised, rows sorted by bbox with a bbox covering column.
## Every source harvested appends a row to manifest/harvest.csv (service count
## at the start, rows written, distinct keys, file size).
##
## Routes (sources.csv 'route'):
##   arcgis   ArcGIS REST layer, keyset-paged on its object id ('sort'):
##            where (<where>) AND oid > <last>, ordered by oid. Never by
##            resultOffset, which is how GDAL's ESRIJSON driver pages: at deep
##            offsets NSW takes ~24 s per 100-row page, keyset ~0.4 s
##            (2026-11-30). 'workers' > 1 splits the id range between processes.
##   wfs      WFS 2.0 GetFeature as GeoJSON, keyset-paged on 'sort' (a string
##            or integer, 'key_type'): GeoServer refuses unsorted paging and fails at deep
##            startIndex (Vic). GeoJSON pages type their own fields (a column
##            null throughout a page comes out String), so the final step casts
##            each field to the type the service declares (DescribeFeatureType).
##   file     a GDAL dataset read in place in one pass, 'dsn' a GDAL path
##            (/vsicurl/, /vsizip//vsicurl/): Tas from thelist-opendata's
##            statewide files, the SA roads zip. 'request_crs' is given to GDAL
##            as the source CRS, since some files carry none (GeoJSON reports
##            WGS 84 whatever it holds)
##   kml      a KML/KMZ exported by ArcGIS (Layer to KML), whose fields are not
##            KML fields but an HTML table in each <description>: the layer is
##            staged by GDAL, DuckDB reads each table's name/value pairs (every
##            description must hold the same names), then as 'file'. The table
##            carries no types: values are text, empty is NULL, and FID (the
##            export's row number) is an integer. NT's government-controlled roads.
##
## CRS: 'request_crs' is what the server is asked for (outSR) or what the file
## holds ('native_crs' records what the service stores). Going from it to 7844 must be projection only (GDA2020 on both sides)
## unless 'ct' gives the coordinate operation as a PROJ pipeline. Tas is GDA94,
## moved to GDA2020 by the ICSM conformal + distortion grid (EPSG:8447); left to
## itself PROJ picks the 7-parameter Helmert (EPSG:8048). NT's KMZ says WGS 84
## but holds GDA94 (equal to NT's stored coordinates), so request_crs is 4283 and
## 'ct' the same operation as an EPSG URN. Grids are read from cdn.proj.org
## (PROJ_NETWORK=ON).
##
## Staging, resumable: pages are fetched to <STAGE>/<dataset>/<id>/w<k>/pages/;
## every BATCH_ROWS rows they are combined (gdal vector concat) into
## .../w<k>/batch_<n>.parquet, and .../w<k>/cursor.txt records the batch count,
## the last key and whether the worker is done. A rerun resumes after the last
## finished batch; delete <STAGE>/<dataset>/<id> to start over. When every
## worker is done the batches are joined into the output file (gdal vector
## pipeline). The id ranges of the workers are fixed at the first run
## (.../ranges.txt) so a resume splits the same way.
##
## Environment:
##   DEST        output root, holding one folder per dataset; local or a GDAL
##               path such as /vsis3/bucket/banksia (default: out)
##   STAGE       staging root (default: stage)
##   ID          regex on <dataset>/<id>, e.g. '^roads/' or '^cadastre/(vic|qld)$'
##               (default: all)
##   OPEN_ONLY   1 (default) skips rows whose open is not yes
##   BATCH_ROWS  rows per staged batch (default 100000)
##   DRY=1       print the first request (or command) of each source only
##
## Requires GDAL >= 3.11 (the gdal CLI) with the Parquet driver, and R with
## jsonlite and duckdb (counts for the log).

DEST <- Sys.getenv("DEST", "out")
STAGE <- Sys.getenv("STAGE", "stage")
ID <- Sys.getenv("ID", "")
OPEN_ONLY <- Sys.getenv("OPEN_ONLY", "1") == "1"
BATCH_ROWS <- as.numeric(Sys.getenv("BATCH_ROWS", "100000"))
DRY <- Sys.getenv("DRY", "0") == "1"
LOG <- "manifest/harvest.csv"
UA <- "national-cadastre harvest"
## GDA2020 CRSs: geographic 2D, MGA2020 zones 46-59, Vicgrid2020
GDA2020 <- c("EPSG:7844", paste0("EPSG:", 7846:7859), "EPSG:7899")

Sys.setenv(GDAL_HTTP_MAX_RETRY = "5", GDAL_HTTP_RETRY_DELAY = "10",
           GDAL_HTTP_CONNECTTIMEOUT = "30", GDAL_HTTP_TIMEOUT = "300",
           GDAL_HTTP_USERAGENT = UA, PROJ_NETWORK = "ON",
           OGR_ORGANIZE_POLYGONS = "ONLY_CCW")
options(HTTPUserAgent = UA, timeout = 300)

src <- read.csv("sources.csv", stringsAsFactors = FALSE, na.strings = "",
                colClasses = "character")
if (nzchar(ID)) src <- src[grepl(ID, paste0(src$dataset, "/", src$id)), ]
if (OPEN_ONLY) src <- src[src$open == "yes", ]

lco <- c("COMPRESSION=ZSTD", "ROW_GROUP_SIZE=65536", "GEOMETRY_ENCODING=WKB",
         "WRITE_COVERING_BBOX=YES", "SORT_BY_BBOX=YES", "GEOMETRY_NAME=geometry")
utc <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

sh <- function(cmd, args, quiet = FALSE) {
  if (!quiet) message(cmd, " ", paste(shQuote(args), collapse = " "))
  if (DRY) return(0L)
  as.integer(system2(cmd, shQuote(args)))
}

stage_dir <- function(s) file.path(STAGE, s$dataset, s$id)
out_path <- function(s) {
  dir <- file.path(DEST, s$dataset, paste0("state=", s$state))
  if (!startsWith(DEST, "/vsi")) dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  file.path(dir, paste0(s$id, ".parquet"))
}

## GET url to file, TRUE on success. ArcGIS reports errors as JSON with HTTP
## 200 and GeoServer as an XML ExceptionReport, so both count as failures.
fetch <- function(url, file, tries = 5) {
  for (i in seq_len(tries)) {
    ok <- tryCatch(utils::download.file(url, file, quiet = TRUE, mode = "wb") == 0,
                   error = function(e) FALSE, warning = function(w) FALSE)
    if (ok && file.size(file) > 0) {
      head <- readChar(file, 300, useBytes = TRUE)
      if (!grepl('^\\s*\\{\\s*"error"', head) && !grepl("ExceptionReport", head)) return(TRUE)
    }
    if (i < tries) Sys.sleep(10 * i)
  }
  FALSE
}

get_json <- function(url) {
  tmp <- tempfile(fileext = ".json"); on.exit(unlink(tmp))
  if (!fetch(url, tmp)) stop("request failed: ", url)
  jsonlite::fromJSON(tmp)
}

ogr_json <- function(dsn, layer = NULL) {
  js <- system2("ogrinfo", shQuote(c("-ro", "-so", "-json", dsn, layer)), stdout = TRUE)
  jsonlite::fromJSON(paste(js, collapse = "\n"))$layers
}

## ---- ArcGIS REST -----------------------------------------------------------

arcgis_query <- function(s, ...) {
  q <- c(...)
  paste0(s$dsn, "/query?", paste(names(q), vapply(q, utils::URLencode, "", reserved = TRUE),
                                 sep = "=", collapse = "&"))
}
arcgis_where <- function(s, extra = NULL) {
  paste(c(sprintf("(%s)", if (is.na(s$where)) "1=1" else s$where), extra), collapse = " AND ")
}
arcgis_count <- function(s) {
  get_json(arcgis_query(s, where = arcgis_where(s), returnCountOnly = "true", f = "json"))$count
}
arcgis_range <- function(s) {
  st <- sprintf(paste0('[{"statisticType":"min","onStatisticField":"%1$s","outStatisticFieldName":"lo"},',
                       '{"statisticType":"max","onStatisticField":"%1$s","outStatisticFieldName":"hi"}]'), s$sort)
  a <- get_json(arcgis_query(s, where = arcgis_where(s), outStatistics = st, f = "json"))$features$attributes
  c(a$lo, a$hi)
}
arcgis_page <- function(s, last, hi) {
  key <- c(sprintf("%s > %.0f", s$sort, as.numeric(last)),
           if (!is.na(hi)) sprintf("%s <= %.0f", s$sort, as.numeric(hi)))
  arcgis_query(s, where = arcgis_where(s, key), outFields = "*", returnGeometry = "true",
               outSR = sub("^EPSG:", "", s$request_crs), orderByFields = paste(s$sort, "ASC"),
               resultRecordCount = s$page_size, f = "json")
}

## ---- WFS -------------------------------------------------------------------

wfs_base <- function(s) {
  paste0(s$dsn, "?service=WFS&version=2.0.0&request=GetFeature&typeNames=", s$layer)
}
wfs_cql <- function(s, last = "") {
  key <- if (s$key_type == "integer") sprintf("%s > %.0f", s$sort, as.numeric(last))
         else sprintf("%s > '%s'", s$sort, gsub("'", "''", last))
  f <- c(if (!is.na(s$where)) sprintf("(%s)", s$where), if (nzchar(last)) key)
  if (length(f)) paste0("&CQL_FILTER=", utils::URLencode(paste(f, collapse = " AND "), reserved = TRUE)) else ""
}
wfs_page <- function(s, last) {
  paste0(wfs_base(s), "&outputFormat=application/json&sortBy=", s$sort,
         "&count=", s$page_size, wfs_cql(s, last))
}
wfs_count <- function(s) {
  tmp <- tempfile(); on.exit(unlink(tmp))
  if (!fetch(paste0(wfs_base(s), "&resultType=hits", wfs_cql(s)), tmp)) stop("hits request failed")
  as.numeric(sub('.*numberMatched="([0-9]+)".*', "\\1", readChar(tmp, 2000)))
}
## OGR SQL restoring the declared type of every field (GDAL's WFS driver reads
## DescribeFeatureType); 'fields' are the names in the staged batches
wfs_sql <- function(s, fields) {
  decl <- ogr_json(paste0("WFS:", s$dsn), s$layer)$fields[[1]]
  sub <- if (is.null(decl$subType)) rep(NA, nrow(decl)) else decl$subType
  type <- ifelse(!is.na(sub) & sub == "Boolean", "Boolean", decl$type)
  cast <- c(Integer = "integer", Integer64 = "integer64", Real = "float",
            Date = "date", DateTime = "timestamp", Boolean = "boolean")
  to <- cast[type[match(fields, decl$name)]]
  sel <- ifelse(is.na(to), sprintf('"%s"', fields), sprintf('CAST("%s" AS %s) AS "%s"', fields, to, fields))
  sprintf('SELECT %s FROM "%s"', paste(sel, collapse = ", "), s$id)
}

## ---- keyset paging into staged batches -------------------------------------

## Page one key range (lo, hi] of a source; 0 when the range is complete.
keyset_worker <- function(s, k, lo, hi) {
  arcgis <- s$route == "arcgis"; numeric <- s$key_type == "integer"
  if (DRY) { message("GET ", if (arcgis) arcgis_page(s, lo, hi) else wfs_page(s, lo)); return(0L) }
  dir <- file.path(stage_dir(s), sprintf("w%d", k)); pages <- file.path(dir, "pages")
  curf <- file.path(dir, "cursor.txt")
  batch <- 0L; last <- lo
  if (file.exists(curf)) {
    cur <- strsplit(readLines(curf, warn = FALSE)[1], "\t", fixed = TRUE)[[1]]
    if (cur[3] == "1") return(0L)
    batch <- as.integer(cur[1]); last <- cur[2]
    message(s$id, " w", k, ": resuming after batch ", batch, ", key '", last, "'")
  }
  unlink(pages, recursive = TRUE); dir.create(pages, recursive = TRUE, showWarnings = FALSE)
  key_re <- if (numeric) sprintf('(?i)"%s":\\s*(-?[0-9]+)', s$sort) else sprintf('"%s":\\s*"([^"]*)"', s$sort)
  np <- 0L; rows <- 0
  flush <- function(final) {
    files <- sort(list.files(pages, full.names = TRUE))
    if (length(files)) {
      out <- file.path(dir, sprintf("batch_%05d.parquet", batch))
      st <- sh("gdal", c("vector", "concat", "--quiet", "--mode", "single", "--output-layer", s$id,
                         "--input-format", if (arcgis) "ESRIJSON" else "GeoJSON",
                         "--output-crs", "EPSG:7844", "--of", "Parquet", "--overwrite",
                         "--lco", "COMPRESSION=ZSTD", "--lco", "GEOMETRY_ENCODING=WKB",
                         "-i", files, "-o", out), quiet = TRUE)
      if (st != 0L) { message(s$id, " w", k, ": combining batch ", batch, " failed"); return(FALSE) }
      batch <<- batch + 1L
    }
    writeLines(paste(batch, last, as.integer(final), sep = "\t"), curf)
    unlink(files); np <<- 0L; rows <<- 0
    if (!final) message("  ", s$id, " w", k, ": ", batch, " batches, last key ", last)
    TRUE
  }
  tmp <- file.path(dir, "page.tmp")
  repeat {
    url <- if (arcgis) arcgis_page(s, last, hi) else wfs_page(s, last)
    if (!fetch(url, tmp)) {
      message(s$id, " w", k, ": giving up after key ", last, "; rerun to resume"); return(1L)
    }
    txt <- readLines(tmp, warn = FALSE)
    ## useBytes: a page is one long line, and with any non-ASCII text in it (QLD
    ## has a superscript 2 in a field alias) character-offset matching is quadratic:
    ## 3.3 minutes for a 4.6 MB page against 0.03 s by bytes
    keys <- sub(key_re, "\\1", unlist(regmatches(txt, gregexpr(key_re, txt, perl = TRUE, useBytes = TRUE))),
                perl = TRUE, useBytes = TRUE)
    n <- length(keys)
    if (n == 0L) { unlink(tmp); return(if (flush(TRUE)) 0L else 1L) }
    np <- np + 1L
    file.rename(tmp, file.path(pages, sprintf("p%06d.json", np)))
    last <- if (numeric) sprintf("%.0f", max(as.numeric(keys))) else keys[n]
    rows <- rows + n
    if (rows >= BATCH_ROWS && !flush(FALSE)) return(1L)
  }
}

harvest_keyset <- function(s) {
  W <- if (s$route == "arcgis") max(1L, as.integer(s$workers), na.rm = TRUE) else 1L
  rangef <- file.path(stage_dir(s), "ranges.txt")
  if (s$route != "arcgis") {
    lo <- if (s$key_type == "integer") "-1" else ""; hi <- NA
  } else if (file.exists(rangef)) {
    r <- read.table(rangef, header = TRUE, colClasses = "character")  # "NA" reads as NA
    lo <- r$lo; hi <- r$hi; W <- length(lo)
  } else {
    r <- if (DRY) c(0, 0) else arcgis_range(s)
    cuts <- floor(seq(r[1] - 1, r[2], length.out = W + 1))
    lo <- sprintf("%.0f", cuts[-(W + 1)]); hi <- sprintf("%.0f", cuts[-1])
    hi[W] <- NA  # the last range is open, so ids issued during the harvest are included
    if (!DRY) {
      dir.create(dirname(rangef), recursive = TRUE, showWarnings = FALSE)
      write.table(data.frame(lo, hi), rangef, row.names = FALSE, quote = FALSE)
    }
  }
  run <- function(k) keyset_worker(s, k, lo[k], hi[k])
  st <- if (W > 1L && !DRY) parallel::mclapply(seq_len(W), run, mc.cores = W) else lapply(seq_len(W), run)
  st <- vapply(st, function(x) if (is.numeric(x)) as.integer(x) else 1L, 1L)
  if (DRY) return(0L)
  if (any(st != 0L)) return(1L)
  batches <- sort(list.files(stage_dir(s), "^batch_.*[.]parquet$", recursive = TRUE, full.names = TRUE))
  if (!length(batches)) stop("no batches staged")
  sql <- if (s$route == "wfs") wfs_sql(s, ogr_json(batches[1])$fields[[1]]$name) else NULL
  gdalg <- file.path(stage_dir(s), "all.gdalg.json")
  st <- sh("gdal", c("vector", "concat", "--quiet", "--mode", "single", "--output-layer", s$id,
                     "-i", normalizePath(batches), "-o", gdalg, "--of", "GDALG", "--overwrite"), quiet = TRUE)
  if (st != 0L) return(st)
  sh("gdal", c("vector", "pipeline", "read", gdalg,
               if (!is.null(sql)) c("!", "sql", sql),
               "!", "set-geom-type", "--multi", "--linear",
               "!", "write", "--of", "Parquet", "--overwrite", as.vector(rbind("--lco", lco)), out_path(s)))
}

## ---- a GDAL dataset read in place ------------------------------------------

harvest_file <- function(s) {
  ## ogr2ogr rather than gdal vector reproject, which cannot be given the operation
  sh("ogr2ogr", c("-f", "Parquet", "-overwrite", "-s_srs", s$request_crs, "-t_srs", "EPSG:7844",
                  if (!is.na(s$ct)) c("-ct", s$ct),
                  "-nlt", "CONVERT_TO_LINEAR", "-nlt", "PROMOTE_TO_MULTI",
                  as.vector(rbind("-lco", lco)), out_path(s), s$dsn, if (!is.na(s$layer)) s$layer))
}

## ---- an ArcGIS KML export: fields in an HTML table per description ---------

harvest_kml <- function(s) {
  dir.create(stage_dir(s), recursive = TRUE, showWarnings = FALSE)
  raw <- file.path(stage_dir(s), "kml.parquet"); tab <- file.path(stage_dir(s), "table.parquet")
  st <- sh("ogr2ogr", c("-f", "Parquet", "-overwrite", "-dim", "XY", "-select", "description",
                        raw, s$dsn, if (!is.na(s$layer)) s$layer))
  if (DRY || st != 0L) return(st)
  con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  pair <- "<td>%s</td>\\s*<td>([^<]*)</td>"
  keys <- DBI::dbGetQuery(con, sprintf("SELECT DISTINCT regexp_extract_all(description, '%s', 1) AS k
                                        FROM read_parquet('%s')", sprintf(pair, "([A-Za-z0-9_]+)"), raw))$k
  ## regexp_extract_all returns group 1 of the pattern above: the names, in order
  if (length(keys) != 1L || !length(keys[[1]])) stop("descriptions do not all hold the same table")
  keys <- keys[[1]]
  col <- sprintf("nullif(regexp_extract(description, '%s', 1), '')", sprintf(pair, keys))
  col <- ifelse(keys == "FID", sprintf("CAST(%s AS INTEGER)", col), col)
  DBI::dbExecute(con, sprintf("COPY (SELECT %s, geometry FROM read_parquet('%s')) TO '%s' (FORMAT parquet)",
                              paste(sprintf('%s AS "%s"', col, keys), collapse = ", "), raw, tab))
  s$dsn <- tab; s$layer <- NA
  harvest_file(s)
}

## ---- run -------------------------------------------------------------------

service_count <- function(s) {
  switch(s$route,
    arcgis = arcgis_count(s),
    wfs = wfs_count(s),
    file = , kml = ogr_json(s$dsn, if (!is.na(s$layer)) s$layer)$featureCount[1])
}

harvest_one <- function(s) {
  if (is.na(s$ct) && !(s$request_crs %in% GDA2020))
    stop(s$request_crs, " is not GDA2020: give the coordinate operation to 7844 in 'ct'")
  switch(s$route,
    arcgis = , wfs = harvest_keyset(s),
    file = harvest_file(s),
    kml = harvest_kml(s),
    stop("unknown route: ", s$route))
}

log_row <- function(s, count, started, status) {
  out <- out_path(s); rows <- keys <- bytes <- NA
  if (status == 0L && !startsWith(DEST, "/vsi")) {
    con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
    r <- DBI::dbGetQuery(con, sprintf('SELECT count(*) AS n, count(DISTINCT "%s") AS k FROM read_parquet(\'%s\')',
                                      s$sort, out))
    rows <- r$n; keys <- r$k; bytes <- file.size(out)
  }
  row <- data.frame(dataset = s$dataset, id = s$id, state = s$state, started = started, finished = utc(), status = status,
                    route = s$route, source = s$dsn, service_count = count, rows = rows,
                    key = s$sort, distinct_keys = keys, request_crs = s$request_crs,
                    ct = if (is.na(s$ct)) "" else s$ct, file = out, bytes = bytes)
  dir.create(dirname(LOG), showWarnings = FALSE)
  write.table(row, LOG, sep = ",", row.names = FALSE, qmethod = "double",
              col.names = !file.exists(LOG), append = file.exists(LOG))
  message(s$dataset, "/", s$id, ": service ", count, ", rows ", rows, ", distinct ", s$sort, " ", keys)
}

for (i in seq_len(nrow(src))) {
  s <- src[i, ]
  started <- utc()
  message("== ", s$dataset, "/", s$id, " (", s$state, ", ", s$route, ")")
  count <- if (DRY) NA else tryCatch(service_count(s), error = function(e) NA)
  st <- tryCatch(harvest_one(s), error = function(e) { message("FAILED: ", conditionMessage(e)); 1L })
  if (!DRY) log_row(s, count, started, st)
  if (st != 0L) message(s$id, ": non-zero status")
}
