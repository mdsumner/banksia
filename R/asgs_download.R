#!/usr/bin/env Rscript
## asgs_download.R
## The Main Structure and Greater Capital City Statistical Areas of the ABS's
## Australian Statistical Geography Standard (ASGS), as the ABS publishes them
## (one GeoPackage, GDA2020), into raw/asgs/, for the 'file' route of harvest.R.
## An ASGS edition is fixed for five years (Edition 4: July 2026 - June 2031);
## the ABS corrects it in place now and then (its "post release changes"). The
## file is found among the links of the edition's digital boundary files page:
##
##   raw/asgs/asgs.gpkg        the GeoPackage, unzipped (layers MB_2026_AUST_GDA2020,
##                             SA1_..., SA2_..., SA3_..., SA4_..., GCCSA_..., STE_..., AUS_...)
##   raw/asgs/release.json     from where, its size and modified date, each layer's count
##
## A copy of the same file (URL, size, modified date) is kept. Environment: RAW
## (default raw/asgs), ASGS_PAGE (the edition's digital boundary files page).

suppressPackageStartupMessages(library(jsonlite))
RAW <- Sys.getenv("RAW", "raw/asgs")
PAGE <- Sys.getenv("ASGS_PAGE", paste0("https://www.abs.gov.au/statistics/standards/australian-statistical-geography-standard-asgs/",
                                       "edition-4-july-2026-june-2031/access-and-downloads/digital-boundary-files"))

html <- paste(readLines(PAGE, warn = FALSE), collapse = "\n")
href <- unique(regmatches(html, gregexpr('href="[^"]*MAIN_STRUCTURE_GPKG_GDA2020[^"]*[.]zip"', html))[[1]])
if (length(href) != 1L) stop("expected one Main Structure GeoPackage (GDA2020) link on ", PAGE, ", found ", length(href))
url <- sub('^href="(.*)"$', "\\1", href)
if (!grepl("^https?://", url)) url <- paste0("https://www.abs.gov.au", url)

## size and date from a one-byte range request (a HEAD gives no length)
hdr <- system2("curl", c("-sSL", "-D", "-", "-o", "/dev/null", "-r", "0-0", shQuote(url)), stdout = TRUE)
total <- as.numeric(sub(".*/", "", trimws(grep("^content-range:", hdr, ignore.case = TRUE, value = TRUE))))
modified <- trimws(sub("^[^:]*:", "", grep("^last-modified:", hdr, ignore.case = TRUE, value = TRUE)))
if (length(total) != 1L || is.na(total)) stop("no size for ", url)
modified <- if (length(modified)) format(as.POSIXct(modified[length(modified)], format = "%a, %d %b %Y %H:%M:%S", tz = "GMT"),
                                         "%Y-%m-%dT%H:%M:%SZ", tz = "UTC") else NA

gpkg <- file.path(RAW, "asgs.gpkg"); rel_file <- file.path(RAW, "release.json")
if (file.exists(rel_file) && file.exists(gpkg)) {
  had <- fromJSON(rel_file)
  if (identical(had$url, url) && identical(as.numeric(had$bytes), total) && identical(had$modified, modified)) {
    message("have ", basename(url), " (", modified, ")"); quit(save = "no")
  }
}
dir.create(RAW, recursive = TRUE, showWarnings = FALSE)
zip <- file.path(RAW, basename(url))
message("downloading ", basename(url), " (", round(total / 2^20), " MB, modified ", modified, ")")
if (system2("curl", c("-fsSL", "--retry", "3", "-o", shQuote(zip), shQuote(url))) != 0L) stop("download failed: ", url)
if (!identical(as.numeric(file.size(zip)), total)) stop("size ", file.size(zip), " is not the server's ", total)

inside <- unzip(zip, list = TRUE)$Name
g <- grep("[.]gpkg$", inside, value = TRUE)
if (length(g) != 1L) stop("expected one GeoPackage in ", zip, ", found ", length(g))
unzip(zip, files = g, exdir = RAW, junkpaths = TRUE)
invisible(file.rename(file.path(RAW, basename(g)), gpkg)); unlink(zip)

## each layer and its count, for the record and the harvest's checks
js <- fromJSON(paste(system2("ogrinfo", c("-ro", "-so", "-json", "-al", shQuote(gpkg)), stdout = TRUE), collapse = "\n"))$layers
layers <- setNames(as.list(js$featureCount), js$name)
write_json(list(release = "ASGS Edition 4 (2026) Main Structure and GCCSA", url = url, page = PAGE, bytes = total,
                modified = modified, gpkg = basename(g), layers = layers, licence = "CC BY 4.0"),
           rel_file, auto_unbox = TRUE, pretty = TRUE)
message(basename(g), ": ", paste(names(layers), unlist(layers), collapse = ", "))
