#!/usr/bin/env Rscript
## gnaf_download.R
## The current G-NAF release (GDA2020, pipe-separated) from data.gov.au into
## raw/gnaf/, for the 'gnaf' route of harvest.R. The release is found through
## the data.gov.au (CKAN) API: the dataset's ZIP resource named for GDA2020.
## G-NAF is released quarterly (Feb, May, Aug, Nov) and each zip has a new name,
## so the file keeps its name and raw/gnaf/gnaf-gda2020.zip links to it;
## raw/gnaf/release.json records which release that is. An existing download
## of the same size is kept. The licence agreement and the use-restriction fact
## sheet come with it.
##
## Environment: RAW (default raw/gnaf).

suppressPackageStartupMessages(library(jsonlite))
RAW <- Sys.getenv("RAW", "raw/gnaf")
API <- "https://data.gov.au/data/api/3/action/package_show?id=geocoded-national-address-file-g-naf"
dir.create(RAW, recursive = TRUE, showWarnings = FALSE)
options(timeout = 3600)

pkg <- fromJSON(API)$result
res <- pkg$resources
zip <- res[grepl("GDA2020", res$name) & toupper(res$format) == "ZIP", ]
if (nrow(zip) != 1L) stop("expected one GDA2020 zip in the G-NAF dataset, found ", nrow(zip))
docs <- res[grepl("Licence|Restriction", res$name), ]

get <- function(url, size = NA) {
  f <- file.path(RAW, basename(url))
  if (file.exists(f) && (is.na(size) || identical(as.numeric(file.size(f)), as.numeric(size)))) {
    message("have ", f); return(f)
  }
  message("downloading ", url)
  if (system2("curl", c("-fsSL", "--retry", "5", "-o", shQuote(paste0(f, ".part")), shQuote(url))) != 0L)
    stop("download failed: ", url)
  file.rename(paste0(f, ".part"), f)
  if (!is.na(size) && !identical(as.numeric(file.size(f)), as.numeric(size))) stop(f, ": size differs from the catalogue's")
  f
}

f <- get(zip$url, zip$size)
for (u in docs$url) get(u)
link <- file.path(RAW, "gnaf-gda2020.zip")
unlink(link)
invisible(file.symlink(basename(f), link))
write_json(list(release = zip$name, file = basename(f), url = zip$url, bytes = as.numeric(zip$size),
                last_modified = zip$last_modified, dataset = "https://data.gov.au/data/dataset/geocoded-national-address-file-g-naf",
                licence = pkg$license_title),
           file.path(RAW, "release.json"), auto_unbox = TRUE, pretty = TRUE)
message(zip$name, " -> ", link)
