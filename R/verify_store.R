#!/usr/bin/env Rscript
## verify_store.R
## Check every published file from the public side, not the local copy: the
## HTTPS object exists with the local file's size, a range request returns 206
## with the right bytes (PAR1 at both ends of a Parquet file, PMTiles at the start
## of a tileset, the PNG signature), and CORS is open. Covers out/ (data and
## tiles), the views, the log, the READMEs and, once built, the STAC catalogue
## (site/stac -> stac/).
## Exits non-zero if any check fails.
##
##   PUBLIC=https://data.source.coop/mdsumner/banksia Rscript R/verify_store.R

PUBLIC <- Sys.getenv("PUBLIC", "https://data.source.coop/mdsumner/banksia")
options(width = 200)

local <- c(list.files("out", recursive = TRUE, full.names = TRUE),
           "core_schema.sql", "roads_core.sql", "roads_class.csv", "manifest/harvest.csv",
           list.files("store/banksia", "^README[.]md$", recursive = TRUE, full.names = TRUE),
           list.files("site/stac", recursive = TRUE, full.names = TRUE))
remote <- sub("^out/", "", local)
remote[local == "core_schema.sql"] <- "cadastre/core_schema.sql"
remote[local %in% c("roads_core.sql", "roads_class.csv")] <- paste0("roads/", local[local %in% c("roads_core.sql", "roads_class.csv")])
remote <- sub("^store/banksia/", "", remote)
remote <- sub("^site/stac/", "stac/", remote)

head1 <- function(url, extra = character()) {
  h <- system2("curl", c("-s", "-I", "-H", shQuote("Origin: https://example.org"), extra, shQuote(url)),
               stdout = TRUE)
  h <- trimws(h)
  list(status = as.integer(sub("^HTTP/[0-9.]+ ([0-9]+).*", "\\1", h[1])),
       length = as.numeric(sub("(?i)^content-length:\\s*", "", grep("(?i)^content-length:", h, value = TRUE, perl = TRUE)[1], perl = TRUE)),
       cors = any(grepl("(?i)^access-control-allow-origin:", h, perl = TRUE)))
}
range_bytes <- function(url, range) {
  tmp <- tempfile(); on.exit(unlink(tmp))
  code <- system2("curl", c("-s", "-o", tmp, "-w", "%{http_code}", "-r", range, shQuote(url)), stdout = TRUE)
  list(code = as.integer(code), bytes = if (file.exists(tmp)) readBin(tmp, "raw", 16) else raw())
}

res <- do.call(rbind, lapply(seq_along(local), function(i) {
  url <- paste0(PUBLIC, "/", utils::URLencode(remote[i]))
  h <- head1(url)
  size <- file.size(local[i])
  ok_magic <- NA
  if (grepl("[.]parquet$", local[i])) {
    a <- range_bytes(url, "0-3"); z <- range_bytes(url, sprintf("%.0f-%.0f", size - 4, size - 1))
    ok_magic <- a$code == 206 && identical(rawToChar(a$bytes), "PAR1") &&
                z$code == 206 && identical(rawToChar(z$bytes), "PAR1")
  } else if (grepl("[.]pmtiles$", local[i])) {
    a <- range_bytes(url, "0-6"); ok_magic <- a$code == 206 && identical(rawToChar(a$bytes), "PMTiles")
  } else if (grepl("[.]png$", local[i])) {
    a <- range_bytes(url, "0-3"); ok_magic <- a$code == 206 && identical(a$bytes, as.raw(c(0x89, 0x50, 0x4e, 0x47)))
  }
  data.frame(path = remote[i], status = h$status, local_bytes = size, remote_bytes = h$length,
             size_ok = isTRUE(h$length == size), cors = h$cors, magic_ok = ok_magic)
}))

print(res, row.names = FALSE, right = FALSE)
bad <- !(res$status %in% 200 & res$size_ok & res$cors & (is.na(res$magic_ok) | res$magic_ok))
if (any(bad)) { message(sum(bad), " of ", nrow(res), " files failed"); quit(status = 1) }
message("all ", nrow(res), " files verified at ", PUBLIC)
