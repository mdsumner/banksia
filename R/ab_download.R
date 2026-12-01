#!/usr/bin/env Rscript
## ab_download.R
## Localities (suburbs) and local government areas from the current Geoscape
## Administrative Boundaries release (GDA2020 shapefiles) on data.gov.au, into
## raw/ab/, for the 'file' route of harvest.R. The release is found through the
## data.gov.au (CKAN) API: the dataset's ZIP resource named for GDA2020 shapefiles.
## It is released quarterly with G-NAF, and the zip (1.3 GB) and its folders are
## named for the release, so only the two folders needed are copied out of the
## remote zip (GDAL reads it by range requests, about 300 MB) to fixed names:
##
##   raw/ab/localities/<st>_localities.shp   one per state and OT
##   raw/ab/lgas/<st>_lga.shp                one per state but the ACT (it has no LGAs)
##   raw/ab/lga_locality.csv                 every state's LGA-locality links in one
##                                           table (each <st>_lga_locality.dbf)
##   raw/ab/release.json                     which release, from where
##
## A copy of the same release is kept. Environment: RAW (default raw/ab).

suppressPackageStartupMessages(library(jsonlite))
RAW <- Sys.getenv("RAW", "raw/ab")
API <- "https://data.gov.au/data/api/3/action/package_show?id=geoscape-administrative-boundaries"
Sys.setenv(GDAL_HTTP_MAX_RETRY = "5", GDAL_HTTP_RETRY_DELAY = "10", CPL_VSIL_CURL_CHUNK_SIZE = "4194304")

pkg <- fromJSON(API)$result
res <- pkg$resources
zip <- res[grepl("GDA2020", res$name) & grepl("Shapefile", res$name) & toupper(res$format) == "ZIP", ]
if (nrow(zip) != 1L) stop("expected one GDA2020 shapefile zip in Administrative Boundaries, found ", nrow(zip))
rel_file <- file.path(RAW, "release.json")
if (file.exists(rel_file) && identical(fromJSON(rel_file)$url, zip$url) &&
    length(list.files(file.path(RAW, "localities"), "\\.shp$")) && length(list.files(file.path(RAW, "lgas"), "\\.shp$")) &&
    file.exists(file.path(RAW, "lga_locality.csv"))) {
  message("have ", zip$name); quit(save = "no")
}

src <- paste0("/vsizip//vsicurl/", zip$url)
top <- system2("gdal", c("vsi", "list", shQuote(src)), stdout = TRUE)
folder <- function(prefix) {
  f <- grep(paste0("^", prefix), top, value = TRUE)
  if (length(f) != 1L) stop("expected one folder starting ", prefix, " in the zip, found ", length(f))
  f
}
copy <- function(prefix, to) {
  f <- folder(prefix); dest <- file.path(RAW, to)
  unlink(dest, recursive = TRUE); dir.create(dest, recursive = TRUE)
  message("copying ", f, " -> ", dest)
  if (system2("gdal", c("vsi", "copy", "--quiet", "--recursive", shQuote(paste0(src, "/", f)), shQuote(dest))) != 0L)
    stop("copy failed: ", f)
  ## the folder arrives inside dest: its files up one level
  inner <- file.path(dest, f)
  if (dir.exists(inner)) { file.rename(list.files(inner, full.names = TRUE), file.path(dest, list.files(inner))); unlink(inner, recursive = TRUE) }
  f
}
dir.create(RAW, recursive = TRUE, showWarnings = FALSE)
loc <- copy("LOCALITIES_", "localities")
lga <- copy("LOCAL-GOVERNMENT-AREAS_", "lgas")

## the link tables: one per state, the same columns; one CSV with the state from the file name
links <- list.files(file.path(RAW, "lgas"), "_lga_locality\\.dbf$", full.names = TRUE)
if (!length(links)) stop("no LGA-locality tables in ", file.path(RAW, "lgas"))
tab <- do.call(rbind, lapply(links, function(f) {
  tmp <- tempfile(fileext = ".csv"); on.exit(unlink(tmp))
  if (system2("ogr2ogr", c("-f", "CSV", shQuote(tmp), shQuote(f))) != 0L) stop("reading ", f)
  d <- read.csv(tmp, colClasses = "character")
  cbind(STATE = toupper(sub("_lga_locality\\.dbf$", "", basename(f))), d)
}))
write.csv(tab, file.path(RAW, "lga_locality.csv"), row.names = FALSE)

write_json(list(release = zip$name, url = zip$url, bytes = as.numeric(zip$size), last_modified = zip$last_modified,
                localities = loc, lgas = lga, lga_locality_rows = nrow(tab),
                dataset = "https://data.gov.au/data/dataset/geoscape-administrative-boundaries", licence = pkg$license_title),
           rel_file, auto_unbox = TRUE, pretty = TRUE)
message(zip$name, ": ", length(list.files(file.path(RAW, "localities"), "\\.shp$")), " locality files, ",
        length(list.files(file.path(RAW, "lgas"), "_lga\\.shp$")), " LGA files, ", nrow(tab), " LGA-locality links")
