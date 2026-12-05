#!/usr/bin/env Rscript
## thumbnails.R
## Small PNG previews for the STAC catalogue (Portolan asks every geospatial
## collection for a thumbnail) and the listing site, in GDA2020 Australian
## Albers (EPSG:9473) over the outline of the states (from site/catalog.json):
##
##   stac-thumbs/<dataset>.png            the whole dataset
##   stac-thumbs/<dataset>-<state>.png    one state file (<dataset>-<state>-<id>.png: a file
##                                        covering part of a state, as its STAC item)
##   stac-thumbs/index.csv                name, sha256 of what was drawn (redrawn only on change)
##
## Polygons (parcels, mesh blocks, SA1s): too many and too small to draw at 256 px, and a
## boundary falls in nearly every pixel of a settled area, so each pixel shows
## how many have their bbox centre there (geometry_bbox only: no geometry
## is read). Boundaries (the datasets in OUTLINE: localities, LGAs, SA2s and up, at most a few
## thousand polygons that tile the country) are drawn by their outlines, burned as lines; areas (FILL:
## protected areas) by the cells they cover. Lines (roads): the lines themselves, burned with controlledburn
## (cells touched), ink by segment count per pixel. Both scaled to each image's
## own 95th percentile. The data is read from DEST where a local copy of the
## same size is there, otherwise over HTTPS.
##
##   Rscript R/thumbnails.R               # THUMB=regex on names
## (after thelist-opendata's R/23_thumbnails.R)

suppressPackageStartupMessages({ library(jsonlite); library(duckdb); library(controlledburn); library(wk); library(PROJ); library(parallel) })

PUBLIC <- Sys.getenv("PUBLIC", "https://data.source.coop/mdsumner/banksia")
DEST   <- Sys.getenv("DEST", "out")
OUT    <- Sys.getenv("THUMBS", "stac-thumbs")
CORES  <- as.integer(Sys.getenv("CORES", "4"))
SIZE   <- 256L
ALBERS <- "EPSG:9473"
INK <- "#1f6f5c"; LAND <- "#e6e8e1"; LAND_LINE <- "#c4c8bc"

cat_json <- fromJSON("site/catalog.json", simplifyVector = FALSE)
sums <- read.csv("manifest/checksums.csv", colClasses = "character"); sha <- setNames(sums$sha256, sums$path)
dir.create(OUT, showWarnings = FALSE)
idxf <- file.path(OUT, "index.csv")
idx <- if (file.exists(idxf)) read.csv(idxf, colClasses = "character") else data.frame(name = character(), sha256 = character())

## the states outline (km, y negated, as the site draws it) back to Albers metres
rings <- lapply(strsplit(sub("^M", "", cat_json$outline), "M")[[1]], function(r) {
  xy <- do.call(rbind, lapply(strsplit(strsplit(sub("Z$", "", r), "L")[[1]], " "), as.numeric))
  cbind(xy[, 1] * 1000, -xy[, 2] * 1000)
})

## what to draw: each state file, and each dataset from all its files
items <- cat_json$items
src_of <- function(it) { loc <- file.path(DEST, it$path)
  if (file.exists(loc) && file.size(loc) == it$bytes) loc else paste0(PUBLIC, "/", it$path) }
jobs <- c(lapply(items, function(it) list(name = it$stac_id %||% paste0(it$dataset, "-", tolower(it$state)), its = list(it),
                                          bbox = unlist(it$bbox_albers) * 1000, sha = sha[[it$path]])),
          lapply(cat_json$datasets, function(d) {
            its <- Filter(function(it) it$dataset == d$id, items)
            ob <- unlist(cat_json$outline_bbox) * 1000
            list(name = d$id, its = its, bbox = ob,
                 sha = paste(sort(vapply(its, function(it) sha[[it$path]], "")), collapse = ""))
          }))
todo <- Filter(function(j) { r <- idx[idx$name == j$name, ]
  !(nrow(r) && r$sha256[1] == j$sha && file.exists(file.path(OUT, paste0(j$name, ".png")))) }, jobs)
if (nzchar(Sys.getenv("THUMB"))) todo <- todo[grepl(Sys.getenv("THUMB"), vapply(todo, `[[`, "", "name"))]
message(length(jobs), " thumbnails; ", length(todo), " to draw")

frame <- function(b) {
  w <- b[3] - b[1]; h <- b[4] - b[2]; pad <- 0.03 * max(w, h)
  b <- b + c(-pad, -pad, pad, pad); w <- b[3] - b[1]; h <- b[4] - b[2]
  dim <- if (w >= h) c(SIZE, max(32L, as.integer(round(SIZE * h / w)))) else c(max(32L, as.integer(round(SIZE * w / h))), SIZE)
  list(ext = c(b[1], b[3], b[2], b[4]), dim = dim)
}
tr <- function() proj_trans_create("OGC:CRS84", ALBERS)
OUTLINE <- c("localities", "lgas", "sa2", "sa3", "sa4", "gccsa")
## areas drawn filled (cells covered, ink by how many cover them): protected areas, a few large polygons
FILL <- c("protected")

## counts per pixel (bbox centres: polygons and points), as a matrix with rows from the top
count_centres <- function(it, fr) {
  con <- dbConnect(duckdb(shared_home = FALSE)); on.exit(dbDisconnect(con, shutdown = TRUE))
  invisible(dbExecute(con, "INSTALL httpfs; LOAD httpfs;"))
  d <- dbGetQuery(con, sprintf("SELECT (geometry_bbox.xmin + geometry_bbox.xmax) / 2 AS x,
                                       (geometry_bbox.ymin + geometry_bbox.ymax) / 2 AS y FROM read_parquet('%s') WHERE geometry_bbox IS NOT NULL", src_of(it)))
  p <- wk_coords(wk_transform(xy(d$x, d$y), tr()))
  e <- fr$ext; nx <- fr$dim[1]; ny <- fr$dim[2]
  col <- floor((p$x - e[1]) / (e[2] - e[1]) * nx) + 1; row <- floor((e[4] - p$y) / (e[4] - e[3]) * ny) + 1
  ok <- col >= 1 & col <= nx & row >= 1 & row <= ny
  m <- matrix(0, ny, nx); t <- table(factor(row[ok], 1:ny), factor(col[ok], 1:nx)); m[] <- as.numeric(t); m
}
burn_lines <- function(it, fr, outline = FALSE) {
  con <- dbConnect(duckdb(shared_home = FALSE)); on.exit(dbDisconnect(con, shutdown = TRUE))
  invisible(dbExecute(con, "INSTALL httpfs; LOAD httpfs; SET enable_geoparquet_conversion = false;"))
  d <- dbGetQuery(con, sprintf("SELECT geometry AS g FROM read_parquet('%s') WHERE geometry IS NOT NULL", src_of(it)))
  g <- wk_transform(wk::wkb(unname(lapply(d$g, as.raw))), tr()); rm(d)
  if (outline) g <- as_wkb(geos::geos_boundary(geos::as_geos_geometry(g)))
  x <- burn(g, extent = fr$ext, dimension = fr$dim)
  m <- materialise_chunk(x, "sum"); m[is.na(m)] <- 0; m
}
draw <- function(m, fr, f) {
  png(f, width = fr$dim[1], height = fr$dim[2], type = if (capabilities("cairo")) "cairo" else "Xlib", bg = "white")
  on.exit(dev.off())
  par(mar = c(0, 0, 0, 0)); plot.new(); plot.window(fr$ext[1:2], fr$ext[3:4], xaxs = "i", yaxs = "i", asp = 1)
  for (r in rings) polygon(r[, 1], r[, 2], col = LAND, border = LAND_LINE, lwd = 0.6)
  q <- if (any(m > 0)) quantile(m[m > 0], 0.95) else 1
  a <- pmin(1, 0.25 + 0.75 * log1p(m) / log1p(q)); a[m <= 0] <- 0
  k <- col2rgb(INK) / 255; img <- matrix(rgb(k[1], k[2], k[3], alpha = a), nrow(m)); img[a == 0] <- NA
  rasterImage(as.raster(img), fr$ext[1], fr$ext[3], fr$ext[2], fr$ext[4], interpolate = FALSE)
}
draw_job <- function(j) {
  fr <- frame(j$bbox)
  m <- Reduce(`+`, lapply(j$its, function(it) {
    if (grepl("Point", it$geometry)) count_centres(it, fr)
    else if (grepl("Polygon", it$geometry)) {
      if (it$dataset %in% OUTLINE) burn_lines(it, fr, outline = TRUE) else if (it$dataset %in% FILL) burn_lines(it, fr) else count_centres(it, fr) }
    else burn_lines(it, fr) }))
  draw(m, fr, file.path(OUT, paste0(j$name, ".png")))
  j$name
}

res <- mclapply(todo, function(j) { t0 <- Sys.time()
  ok <- tryCatch({ draw_job(j); TRUE }, error = function(e) { message(j$name, ": ", conditionMessage(e)); FALSE })
  if (ok) message(j$name, ": ", round(as.numeric(difftime(Sys.time(), t0, units = "secs"))), " s")
  data.frame(name = j$name, sha256 = if (ok) j$sha else NA_character_) }, mc.cores = CORES, mc.preschedule = FALSE)
res <- do.call(rbind, res)
if (!is.null(res)) {
  idx <- rbind(idx[!idx$name %in% res$name, ], res[!is.na(res$sha256), ])
  write.csv(idx[order(idx$name), ], idxf, row.names = FALSE)
}
message("thumbnails: ", sum(file.exists(file.path(OUT, paste0(vapply(jobs, `[[`, "", "name"), ".png")))), " of ", length(jobs),
        if (!is.null(res) && anyNA(res$sha256)) paste0("; failed: ", paste(res$name[is.na(res$sha256)], collapse = ", ")) else "")
