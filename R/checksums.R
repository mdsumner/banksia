#!/usr/bin/env Rscript
## checksums.R
## manifest/checksums.csv: sha256 of every file in the store (except the STAC
## catalogue itself, stac/, which is rebuilt from these), for the catalogue:
## Portolan asks every asset for file:size and file:checksum.
##
## The file list comes from the store (an anonymous S3 listing), so what is
## hashed is what is published. Keyed by path + size + last_modified, so a rerun
## hashes only new or changed files. A file is hashed from DEST when a local
## copy of the same size is there (just harvested), otherwise streamed from the
## public store.
##
##   Rscript R/checksums.R            # CORES=8 by default
## (after thelist-opendata's R/21_checksums.R)

suppressPackageStartupMessages({ library(duckdb); library(parallel) })

PUBLIC <- Sys.getenv("PUBLIC", "https://data.source.coop/mdsumner/banksia")
S3     <- Sys.getenv("S3", "s3://us-west-2.opendata.source.coop/mdsumner/banksia")
DEST   <- Sys.getenv("DEST", "out")
CORES  <- as.integer(Sys.getenv("CORES", "8"))
OUTF   <- "manifest/checksums.csv"

## the harvested data is hashed from its local copy under DEST (same bytes, checked
## by size); anything else (READMEs, views, the log) is small and read from the store,
## so a local edit not yet published is never hashed in its place
local_of <- function(p) file.path(DEST, p)

con <- dbConnect(duckdb(shared_home = FALSE))
## an explicit anonymous secret: otherwise DuckDB signs with any AWS_* key in the environment
## (a Source Cooperative key, in CI and make dispatch), which the public bucket refuses
invisible(dbExecute(con, "INSTALL httpfs; LOAD httpfs; CREATE OR REPLACE SECRET anon (TYPE s3, PROVIDER config, KEY_ID '', SECRET '', SESSION_TOKEN '', REGION 'us-west-2', URL_STYLE 'path');"))
ls <- dbGetQuery(con, sprintf("SELECT filename, size, strftime(last_modified, '%%Y-%%m-%%dT%%H:%%M:%%SZ') AS last_modified
                               FROM read_blob('%s/**')", S3))
dbDisconnect(con, shutdown = TRUE)
ls$path <- sub(paste0("^", S3, "/"), "", ls$filename)
ls <- ls[!startsWith(ls$path, "stac/"), ]
bytes <- function(x) format(x, scientific = FALSE, trim = TRUE)

old <- if (file.exists(OUTF)) read.csv(OUTF, colClasses = "character") else
  data.frame(path = character(), bytes = character(), last_modified = character(), sha256 = character())
key <- function(p, b, m) paste(p, b, m)
have <- setNames(old$sha256, key(old$path, old$bytes, old$last_modified))
todo <- ls[is.na(have[key(ls$path, bytes(ls$size), ls$last_modified)]), ]
message(nrow(ls), " files in the store; ", nrow(todo), " to hash (", round(sum(todo$size) / 1e9, 2), " GB)")

hash_one <- function(i) {
  p <- todo$path[i]; loc <- local_of(p)
  cmd <- if (file.exists(loc) && file.size(loc) == todo$size[i]) sprintf("sha256sum %s", shQuote(loc))
         else sprintf("curl -sSfL --retry 5 %s | sha256sum", shQuote(paste0(PUBLIC, "/", p)))
  h <- sub(" .*", "", system(cmd, intern = TRUE))
  if (!grepl("^[0-9a-f]{64}$", h)) stop("hash failed: ", p)
  h
}
h <- unlist(mclapply(seq_len(nrow(todo)), function(i) tryCatch(hash_one(i), error = function(e) NA_character_),
                     mc.cores = CORES))
if (anyNA(h)) message("failed: ", paste(todo$path[is.na(h)], collapse = ", "))

new <- data.frame(path = todo$path, bytes = bytes(todo$size), last_modified = todo$last_modified, sha256 = h)[!is.na(h), ]
cur <- data.frame(path = ls$path, bytes = bytes(ls$size), last_modified = ls$last_modified)
cur$sha256 <- have[key(cur$path, cur$bytes, cur$last_modified)]
out <- rbind(cur[!is.na(cur$sha256), ], new)
out <- out[order(out$path), ]
dir.create(dirname(OUTF), showWarnings = FALSE)
write.csv(out, OUTF, row.names = FALSE)
message("wrote ", OUTF, ": ", nrow(out), " of ", nrow(ls), " files hashed")
