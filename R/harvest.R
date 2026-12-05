#!/usr/bin/env Rscript
## harvest.R
## sources.csv -> <DEST>/<dataset>/state=<STATE>/<id>.parquet: one GeoParquet
## per source, the custodian's own fields, GDA2020 (EPSG:7844), multi geometries
## with curves linearised, rows sorted by bbox with a bbox covering column.
## Every source harvested appends a row to manifest/harvest.csv (service count
## at the start, rows written, distinct keys, file size). A state can have more
## than one source where no statewide layer exists: Queensland's planning zones
## are one file per council, 'area' naming the part of the state it covers.
##
## Routes (sources.csv 'route'):
##   arcgis   ArcGIS REST layer, keyset-paged on its object id ('sort'):
##            where (<where>) AND oid > <last>, ordered by oid. Never by
##            resultOffset, which is how GDAL's ESRIJSON driver pages: at deep
##            offsets NSW takes ~24 s per 100-row page, keyset ~0.4 s
##            (2026-11-30). 'workers' > 1 splits the id range between processes.
##            With 'ct' the pages stay in 'request_crs' and the operation is
##            applied to the joined layer by ogr2ogr (NSW planning zones: the
##            server holds GDA94 and its outSR=7844 only relabels it).
##   wfs      WFS 2.0 GetFeature as GeoJSON, keyset-paged on 'sort' (a string
##            or integer, 'key_type'): GeoServer refuses unsorted paging and fails at deep
##            startIndex (Vic). GeoJSON pages type their own fields (a column
##            null throughout a page comes out String), so the final step casts
##            each field to the type the service declares (DescribeFeatureType).
##   file     a GDAL dataset read in place in one pass, 'dsn' a GDAL path
##            (/vsicurl/, /vsizip//vsicurl/): Tas from thelist-opendata's
##            statewide files, the SA roads zip; or a local copy: localities
##            and LGAs from Geoscape's Administrative Boundaries, which
##            R/ab_download.R copies out of the current release into raw/ab/. 'request_crs' is given to GDAL
##            as the source CRS, since some files carry none (GeoJSON reports
##            WGS 84 whatever it holds). 'sort' fid: a source with no key of
##            its own keeps its row number as column fid (SA planning zones);
##            a key that is the source's FID column keeps its name (Bundaberg's
##            geodatabase OBJECTID). 'where' selects rows (OGR SQL): one state's
##            from a national layer (protected areas: CAPAD's geodatabase, which
##            R/capad_download.R puts in raw/capad/, filtered on its STATE); the
##            service count is then the filtered count
##   kml      a KML/KMZ exported by ArcGIS (Layer to KML), whose fields are not
##            KML fields but an HTML table in each <description>: the layer is
##            staged by GDAL, DuckDB reads each table's name/value pairs (every
##            description must hold the same names), then as 'file'. The table
##            carries no types: values are text, empty is NULL, and FID (the
##            export's row number) is an integer. NT's government-controlled roads.
##   gnaf     G-NAF (Geoscape's national address file), 'dsn' the release zip
##            (R/gnaf_download.R puts it at raw/gnaf/gnaf-gda2020.zip). One state's
##            tables are unzipped and read with the types G-NAF's own
##            create_tables_ansi.sql gives them, then flattened by G-NAF's own
##            address_view.sql, run as it ships (one row per address with
##            CONFIDENCE > -1; its column names), the default geocode as a point.
##            Two columns are added from G-NAF's own tables: MB_CODE_2026, the
##            address's ABS 2026 mesh block, and MB_MATCH_CODE, how it was
##            allocated (1 parcel level ... 5 locality level).
##            The service count is the state's ADDRESS_DETAIL rows with
##            CONFIDENCE > -1. Points stay points (not promoted to multi).
##
## CRS: 'request_crs' is what the server is asked for (outSR) or what the file
## holds ('native_crs' records what the service stores). Going from it to 7844 must be projection only (GDA2020 on both sides)
## unless 'ct' gives the coordinate operation as a PROJ pipeline. Tas is GDA94,
## moved to GDA2020 by the ICSM conformal + distortion grid (EPSG:8447); left to
## itself PROJ picks the 7-parameter Helmert (EPSG:8048). NT's KMZ says WGS 84
## but holds GDA94 (equal to NT's stored coordinates), so request_crs is 4283 and
## 'ct' the same operation as an EPSG URN. Grids are read from cdn.proj.org
## (PROJ_NETWORK=ON). Where a source reaches beyond the grid (NSW planning
## zones on Lord Howe Island, 600 km offshore) 'ct2_where' selects those
## features and 'ct2' moves them: EPSG:8048, the national 7-parameter Helmert,
## the only GDA94 to GDA2020 operation there. A source wholly beyond the grid
## or offshore has 'ct' EPSG:8048 alone (CAPAD's Commonwealth marine parks and
## external territories: ICSM's conformal-only choice for data not tied to the
## survey control the distortion grid models). Some services hold Web Mercator
## (3857) made from either datum: they are requested as stored and 'ct'
## unprojects them, adding the grid when the coordinates are GDA94 ones. Which
## datum was measured against the GDA2020 cadastre, along shared boundaries
## (Queensland planning zones: Sunshine Coast GDA94, Moreton Bay GDA2020).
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

ogr_json <- function(dsn, layer = NULL, where = NULL) {
  js <- system2("ogrinfo", shQuote(c("-ro", "-so", "-json", if (!is.null(where)) c("-where", where), dsn, layer)), stdout = TRUE)
  jsonlite::fromJSON(paste(js, collapse = "\n"))$layers
}
## a file source's row filter: its 'where' (one state's rows of a national layer), and an extra one
file_where <- function(s, extra = NULL) {
  w <- c(if (!is.na(s$where)) sprintf("(%s)", s$where), if (!is.null(extra)) sprintf("(%s)", extra))
  if (length(w)) paste(w, collapse = " AND ")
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
arcgis_page <- function(s, last, hi, size = s$page_size) {
  key <- c(sprintf("%s > %.0f", s$sort, as.numeric(last)),
           if (!is.na(hi)) sprintf("%s <= %.0f", s$sort, as.numeric(hi)))
  arcgis_query(s, where = arcgis_where(s, key), outFields = "*", returnGeometry = "true",
               outSR = sub("^EPSG:", "", s$request_crs), orderByFields = paste(s$sort, "ASC"),
               resultRecordCount = size, f = "json")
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
                         ## with 'ct' the pages stay in the request CRS: the operation is applied last
                         if (is.na(s$ct)) c("--output-crs", "EPSG:7844"), "--of", "Parquet", "--overwrite",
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
  ## an ArcGIS server can fail a page that is too heavy (NSW planning zones: 250 polygons past
  ## OBJECTID 890460 is an error after 30 s, 100 is 15 MB in 3 s), so a failed page is asked
  ## again a quarter the size, down to 10 rows, before giving up
  size <- as.integer(s$page_size)
  repeat {
    url <- if (arcgis) arcgis_page(s, last, hi, size) else wfs_page(s, last)
    if (!fetch(url, tmp, tries = if (arcgis && size > 10L) 2L else 5L)) {
      if (arcgis && size > 10L) {
        size <- max(10L, size %/% 4L)
        message(s$id, " w", k, ": page after key ", last, " failed; pages of ", size, " from here"); next
      }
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
  joined <- if (is.na(s$ct)) out_path(s) else file.path(stage_dir(s), "joined.parquet")
  st <- sh("gdal", c("vector", "pipeline", "read", gdalg,
                     if (!is.null(sql)) c("!", "sql", sql),
                     "!", "set-geom-type", "--multi", "--linear",
                     "!", "write", "--of", "Parquet", "--overwrite",
                     if (is.na(s$ct)) as.vector(rbind("--lco", lco)), joined))
  if (st != 0L || is.na(s$ct)) return(st)
  ## GDA94 served as is (NSW planning zones): the operation to GDA2020 is applied by ogr2ogr
  harvest_file(s, dsn = joined, layer = NA)
}

## ---- a GDAL dataset read in place ------------------------------------------

harvest_file <- function(s, multi = TRUE, dsn = s$dsn, layer = s$layer) {
  ## ogr2ogr rather than gdal vector reproject, which cannot be given the operation. Locally it
  ## writes beside the output and renames on success: the Parquet driver cannot replace a layer
  ## in an existing file (-overwrite fails on a rerun), and a failed run keeps the last good file
  out <- out_path(s); local <- !startsWith(DEST, "/vsi")
  to <- if (local) paste0(out, ".tmp") else out   # not *.parquet: globs over state=*/ must not see it
  if (local) unlink(to)
  ## sort 'fid': a source with no key of its own keeps its row number as column fid. A key
  ## that is the source's FID column (a geodatabase's OBJECTID) is not a field to GDAL, so
  ## it is kept the same way, under its own name
  fid <- if (identical(s$sort, "fid")) "fid" else if (!DRY) {
    f <- tryCatch(ogr_json(dsn, if (!is.na(layer)) layer)$fidColumnName[1], error = function(e) NULL)
    if (identical(f, s$sort)) f
  }
  ## 'where' selects the source's rows (one state's, from a national layer); ct2_where splits them
  run <- function(ct, split, dest, final) { where <- file_where(s, split)
    sh("ogr2ogr", c("-f", "Parquet", "-overwrite", "-s_srs", s$request_crs, "-t_srs", "EPSG:7844",
    if (!is.na(ct)) c("-ct", ct), if (!is.null(where)) c("-where", where),
    "-nlt", "CONVERT_TO_LINEAR", if (multi) c("-nlt", "PROMOTE_TO_MULTI"),
    ## otherwise no FID column: ogr2ogr would carry a source's named one over (a GeoPackage's
    ## row number, 'id' in the ABS's ASGS file), which is not a field of the data
    if (!is.null(fid)) c("-preserve_fid", "-lco", paste0("FID=", fid)) else "-unsetFid",
    if (final) as.vector(rbind("-lco", lco)), dest, dsn, if (!is.na(layer)) layer)) }
  if (is.na(s$ct2)) {
    st <- run(s$ct, NULL, to, TRUE)
  } else {
    ## features outside the grid of 'ct' (ct2_where selects them) moved by 'ct2', then joined
    dir.create(stage_dir(s), recursive = TRUE, showWarnings = FALSE)
    a <- file.path(stage_dir(s), "ct1.parquet"); b <- file.path(stage_dir(s), "ct2.parquet"); unlink(c(a, b))
    st <- run(s$ct, sprintf("NOT (%s)", s$ct2_where), a, FALSE)
    if (st == 0L) st <- run(s$ct2, s$ct2_where, b, FALSE)
    if (st == 0L && is.null(fid)) st <- sh("gdal", c("vector", "concat", "--quiet", "--mode", "single", "--output-layer", s$id,
                                     "-i", a, b, "-o", to, "--of", "Parquet", "--overwrite", as.vector(rbind("--lco", lco))))
    ## a key that is the FID: concat numbers features afresh, so the two join in a VRT union that
    ## keeps the source FIDs (CAPAD's OBJECTID)
    if (st == 0L && !is.null(fid)) {
      vrt <- file.path(stage_dir(s), "union.vrt")
      writeLines(sprintf(paste0('<OGRVRTDataSource><OGRVRTUnionLayer name="%s"><PreserveSrcFID>ON</PreserveSrcFID>',
                                '<OGRVRTLayer name="ct1"><SrcDataSource>%s</SrcDataSource></OGRVRTLayer>',
                                '<OGRVRTLayer name="ct2"><SrcDataSource>%s</SrcDataSource></OGRVRTLayer>',
                                '</OGRVRTUnionLayer></OGRVRTDataSource>'), s$id, normalizePath(a), normalizePath(b)), vrt)
      st <- sh("ogr2ogr", c("-f", "Parquet", "-overwrite", "-preserve_fid", "-lco", paste0("FID=", fid),
                            as.vector(rbind("-lco", lco)), to, vrt))
    }
  }
  if (local && !DRY) { if (st == 0L) file.rename(to, out) else unlink(to) }
  st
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

## ---- G-NAF: one state's tables, flattened by G-NAF's own ADDRESS_VIEW ------

GNAF_STATE_TABLES <- c("ADDRESS_DETAIL", "ADDRESS_DEFAULT_GEOCODE", "STREET_LOCALITY", "LOCALITY", "STATE",
                       "ADDRESS_MESH_BLOCK_2026", "MB_2026")
## create_tables_ansi.sql stops at the 2021 mesh blocks: the 2026 tables (G-NAF from August 2026)
## as their files name the columns. Used only while the script has no definition of its own.
GNAF_TYPES_2026 <- list(
  ADDRESS_MESH_BLOCK_2026 = c(ADDRESS_MESH_BLOCK_PID_2026 = "VARCHAR", DATE_CREATED = "DATE", DATE_RETIRED = "DATE",
                              ADDRESS_DETAIL_PID = "VARCHAR", MB_MATCH_CODE = "VARCHAR", MB_PID_2026 = "VARCHAR"),
  MB_2026 = c(MB_PID_2026 = "VARCHAR", DATE_CREATED = "DATE", DATE_RETIRED = "DATE", MB_CODE_2026 = "VARCHAR"))
GNAF_AUT_TABLES <- c("FLAT_TYPE_AUT", "LEVEL_TYPE_AUT", "STREET_SUFFIX_AUT", "STREET_CLASS_AUT",
                     "STREET_TYPE_AUT", "GEOCODE_TYPE_AUT", "GEOCODED_LEVEL_TYPE_AUT")

## the zip's tables for this state, unzipped once per release (the stage folder is named for it)
gnaf_stage <- function(s) {
  zip <- normalizePath(s$dsn)
  d <- file.path(stage_dir(s), sub("\\.zip$", "", basename(zip)))
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
  want <- c(sprintf("*/Standard/%s_%s_psv.psv", s$state, GNAF_STATE_TABLES),
            sprintf("*/Authority Code/Authority_Code_%s_psv.psv", GNAF_AUT_TABLES),
            "*/create_tables_ansi.sql", "*/address_view.sql")
  if (sh("unzip", c("-q", "-j", "-n", zip, want, "-d", d), quiet = TRUE) != 0L) stop("unzip failed: ", zip)
  d
}

## CREATE TABLE <name> (<col> <type>, ...) -> per table, DuckDB types named by column (upper case,
## as the files' headers): varchar/char text, date, numeric(p) integer, numeric(p,s) double
gnaf_types <- function(sql) {
  x <- paste(readLines(sql, warn = FALSE), collapse = "\n")
  blocks <- regmatches(x, gregexpr("CREATE TABLE [A-Z_0-9]+ \\([^;]*\\);", x))[[1]]
  setNames(lapply(blocks, function(b) {
    m <- regmatches(b, gregexpr("\n\\s*[a-z_0-9]+ [a-z]+(\\([0-9]+(,[0-9]+)?\\))?", b))[[1]]
    m <- trimws(m); col <- toupper(sub(" .*", "", m)); ty <- sub("^[a-z_0-9]+ ", "", m)
    setNames(vapply(ty, function(t) {
      if (grepl("^(varchar|char)", t)) "VARCHAR" else if (t == "date") "DATE"
      else if (grepl("^numeric\\([0-9]+,[0-9]+\\)$", t)) "DOUBLE"
      else if (grepl("^numeric\\([0-9]+\\)$", t)) if (as.integer(gsub("\\D", "", t)) > 9) "BIGINT" else "INTEGER"
      else NA_character_
    }, ""), col)
  }), sub("CREATE TABLE ([A-Z_0-9]+).*", "\\1", blocks))
}

gnaf_con <- function(s) {
  d <- gnaf_stage(s)
  types <- gnaf_types(file.path(d, "create_tables_ansi.sql"))
  con <- DBI::dbConnect(duckdb::duckdb())
  for (t in c(GNAF_STATE_TABLES, GNAF_AUT_TABLES)) {
    f <- file.path(d, if (t %in% GNAF_STATE_TABLES) sprintf("%s_%s_psv.psv", s$state, t) else sprintf("Authority_Code_%s_psv.psv", t))
    ty <- if (!is.null(types[[t]])) types[[t]] else GNAF_TYPES_2026[[t]]
    if (is.null(ty) || anyNA(ty)) stop(t, ": no usable definition in create_tables_ansi.sql")
    head <- strsplit(readLines(f, n = 1L, warn = FALSE), "|", fixed = TRUE)[[1]]
    if (!identical(toupper(head), names(ty))) stop(t, ": the file's columns differ from create_tables_ansi.sql")
    DBI::dbExecute(con, sprintf("CREATE VIEW %s AS SELECT * FROM read_csv('%s', delim = '|', header = true, quote = '', columns = {%s})",
                                t, f, paste(sprintf("'%s': '%s'", names(ty), ty), collapse = ", ")))
  }
  attr(con, "view") <- file.path(d, "address_view.sql")
  con
}

gnaf_count <- function(s) {
  con <- gnaf_con(s); on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbGetQuery(con, "SELECT count(*) AS n FROM ADDRESS_DETAIL WHERE CONFIDENCE > -1")$n
}

harvest_gnaf <- function(s) {
  if (DRY) { message("would flatten ", s$state, " from ", s$dsn); return(0L) }
  con <- gnaf_con(s); on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbExecute(con, paste(readLines(attr(con, "view"), warn = FALSE), collapse = "\n"))
  DBI::dbExecute(con, "INSTALL spatial; LOAD spatial;")
  tab <- file.path(stage_dir(s), "table.parquet")
  ## the address's current 2026 mesh block: one per address, so the join adds no rows (the log's
  ## rows and distinct keys show it)
  DBI::dbExecute(con, sprintf(paste(
    "COPY (SELECT v.*, mb.MB_CODE_2026, amb.MB_MATCH_CODE, ST_Point(v.LONGITUDE, v.LATITUDE) AS geometry",
    "FROM ADDRESS_VIEW v",
    "LEFT JOIN ADDRESS_MESH_BLOCK_2026 amb ON amb.ADDRESS_DETAIL_PID = v.ADDRESS_DETAIL_PID AND amb.DATE_RETIRED IS NULL",
    "LEFT JOIN MB_2026 mb ON mb.MB_PID_2026 = amb.MB_PID_2026 AND mb.DATE_RETIRED IS NULL)",
    "TO '%s' (FORMAT parquet)"), tab))
  s$dsn <- tab; s$layer <- NA
  harvest_file(s, multi = FALSE)
}

## ---- run -------------------------------------------------------------------

service_count <- function(s) {
  switch(s$route,
    arcgis = arcgis_count(s),
    wfs = wfs_count(s),
    file = ogr_json(s$dsn, if (!is.na(s$layer)) s$layer, file_where(s))$featureCount[1],
    kml = ogr_json(s$dsn, if (!is.na(s$layer)) s$layer)$featureCount[1],
    gnaf = gnaf_count(s))
}

harvest_one <- function(s) {
  if (is.na(s$ct) && !(s$request_crs %in% GDA2020))
    stop(s$request_crs, " is not GDA2020: give the coordinate operation to 7844 in 'ct'")
  switch(s$route,
    arcgis = , wfs = harvest_keyset(s),
    file = harvest_file(s),
    kml = harvest_kml(s),
    gnaf = harvest_gnaf(s),
    stop("unknown route: ", s$route))
}

log_row <- function(s, count, started, status) {
  out <- out_path(s); rows <- keys <- bytes <- NA
  if (status == 0L && !startsWith(DEST, "/vsi")) {
    con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
    r <- DBI::dbGetQuery(con, sprintf('SELECT count(*) AS n, count(DISTINCT "%s") AS k FROM read_parquet(\'%s\')',
                                      s$sort, out))
    rows <- r$n; keys <- r$k; bytes <- file.size(out)
    ## a file without its geometry (an OGR VRT union with declared fields and no GeometryField
    ## writes one) is a failed harvest, whatever its counts
    if (!"geometry" %in% DBI::dbGetQuery(con, sprintf("SELECT name FROM parquet_schema('%s')", out))$name) {
      message(s$dataset, "/", s$id, ": no geometry column"); status <- 1L
    }
  }
  row <- data.frame(dataset = s$dataset, id = s$id, state = s$state, started = started, finished = utc(), status = status,
                    route = s$route, source = s$dsn, service_count = count, rows = rows,
                    key = s$sort, distinct_keys = keys, request_crs = s$request_crs,
                    ct = if (is.na(s$ct)) "" else if (is.na(s$ct2)) s$ct else sprintf("%s; where %s: %s", s$ct, s$ct2_where, s$ct2),
                    file = out, bytes = bytes)
  dir.create(dirname(LOG), showWarnings = FALSE)
  write.table(row, LOG, sep = ",", row.names = FALSE, qmethod = "double",
              col.names = !file.exists(LOG), append = file.exists(LOG))
  message(s$dataset, "/", s$id, ": service ", count, ", rows ", rows, ", distinct ", s$sort, " ", keys)
}

for (i in seq_len(nrow(src))) {
  s <- src[i, ]
  ## G-NAF: the log names the release file, not the link to it
  if (s$route == "gnaf" && nzchar(Sys.readlink(s$dsn))) s$dsn <- file.path(dirname(s$dsn), Sys.readlink(s$dsn))
  started <- utc()
  message("== ", s$dataset, "/", s$id, " (", s$state, ", ", s$route, ")")
  count <- if (DRY) NA else tryCatch(service_count(s), error = function(e) NA)
  st <- tryCatch(harvest_one(s), error = function(e) { message("FAILED: ", conditionMessage(e)); 1L })
  if (!DRY) log_row(s, count, started, st)
  if (st != 0L) message(s$id, ": non-zero status")
}
