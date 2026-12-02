#!/usr/bin/env Rscript
## capad_download.R
## The current CAPAD (Collaborative Australian Protected Areas Database) release
## from the Department of Climate Change, Energy, the Environment and Water
## (DCCEEW), into raw/capad/, for the 'file' route of harvest.R. CAPAD is
## published every two years (CAPAD 2024: protected areas as at 30 June 2024);
## since 2024 terrestrial and marine areas are one layer, downloadable as a file
## geodatabase (about 73 MB) that DCCEEW keeps on ArcGIS Online, where its Find
## Environmental Data portal links it. The release is found by searching
## DCCEEW's items there for File Geodatabases titled CAPAD<year>_FGDB_DOWNLOAD
## and taking the latest year:
##
##   raw/capad/CAPAD.gdb.zip    the geodatabase, as published (layer CAPAD, GDA94)
##   raw/capad/release.json     which item, its title, size and modified date
##
## A copy of the same item (id, size, modified) is kept. Environment: RAW
## (default raw/capad).

suppressPackageStartupMessages(library(jsonlite))
RAW <- Sys.getenv("RAW", "raw/capad")
SEARCH <- paste0("https://www.arcgis.com/sharing/rest/search?f=json&num=100&q=",
                 utils::URLencode('owner:DCCEEW_Geospatial AND type:"File Geodatabase" AND title:CAPAD', reserved = TRUE))

hits <- fromJSON(SEARCH)$results
hits <- hits[grepl("^CAPAD[0-9]{4}_FGDB_DOWNLOAD$", hits$title), ]
if (!nrow(hits)) stop("no CAPAD<year>_FGDB_DOWNLOAD geodatabase among DCCEEW's ArcGIS Online items")
hits$year <- as.integer(sub("^CAPAD([0-9]{4}).*", "\\1", hits$title))
it <- hits[which.max(hits$year), ]
it <- fromJSON(sprintf("https://www.arcgis.com/sharing/rest/content/items/%s?f=json", it$id))   # search results give no size
rel <- list(release = paste("CAPAD", sub("^CAPAD([0-9]{4}).*", "\\1", it$title)), item = it$id, title = it$title, name = it$name, size = it$size,
            modified = format(as.POSIXct(it$modified / 1000, origin = "1970-01-01", tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ"),
            url = sprintf("https://www.arcgis.com/sharing/rest/content/items/%s/data", it$id),
            page = sprintf("https://www.arcgis.com/home/item.html?id=%s", it$id))
zip <- file.path(RAW, "CAPAD.gdb.zip"); rel_file <- file.path(RAW, "release.json")
if (file.exists(rel_file) && file.exists(zip)) {
  had <- fromJSON(rel_file)
  if (identical(had$item, rel$item) && identical(had$modified, rel$modified) && identical(as.numeric(file.size(zip)), as.numeric(rel$size))) {
    message("have ", rel$title, " (", rel$modified, ")"); quit(save = "no")
  }
}
dir.create(RAW, recursive = TRUE, showWarnings = FALSE)
message("downloading ", rel$title, " (", round(rel$size / 2^20), " MB, modified ", rel$modified, ")")
tmp <- paste0(zip, ".part")
options(timeout = 3600)
for (i in 1:3) if (identical(tryCatch(download.file(rel$url, tmp, mode = "wb", quiet = TRUE), error = function(e) 1L), 0L)) break
if (!file.exists(tmp)) stop("download failed: ", rel$url)
if (!identical(as.numeric(file.size(tmp)), as.numeric(rel$size))) stop("size ", file.size(tmp), " is not the item's ", rel$size)
invisible(file.rename(tmp, zip))
## the layer the harvest reads
lyr <- system2("ogrinfo", c("-ro", "-so", shQuote(paste0("/vsizip/", zip, "/CAPAD.gdb")), "CAPAD"), stdout = TRUE)
n <- sub(".*: ", "", grep("^Feature Count:", lyr, value = TRUE))
if (!length(n)) stop("no layer CAPAD in ", zip, "/CAPAD.gdb")
rel$features <- as.integer(n)
writeLines(toJSON(rel, auto_unbox = TRUE, pretty = TRUE), rel_file)
message(rel$title, ": ", n, " features in layer CAPAD")
