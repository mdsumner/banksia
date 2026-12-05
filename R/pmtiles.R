#!/usr/bin/env Rscript
## pmtiles.R
## PMTiles map tiles for every state file of every dataset, so MapLibre clients
## (and the Portolan Browser, which draws a GeoParquet directly only up to 10,000
## features and 50 MB) can show them.
##
##   <DEST>/pmtiles/<dataset>/<id>.pmtiles   one tileset per state: from its file, or from all its
##                                   files (Queensland's council zones) as <state>.pmtiles
##   stac-styles/<dataset>.json      MapLibre GL style (v8): every state's tileset as a
##                                   source, drawn alike, with a legend in its metadata
##   manifest/pmtiles.json           per tileset: layers, zooms, fields, size, sha256, and
##                                   the sha256 of the GeoParquet it was built from
##                                   (rebuilt only when that or the tile config changes)
##
## The tiles carry the core view's columns, not the custodians' fields, so every
## state's tiles have the same names and one style draws them all: DuckDB writes
## one state of the view (core_schema.sql, roads_core.sql) to a staging Parquet,
## then GDAL's PMTiles (MVT) writer tiles it in Web Mercator, simplified at low
## zooms. Per-state tilesets build in parallel; a single national one would take
## hours. Roads have two layers: the major classes from zoom 5, every segment
## from zoom 10. Parcels start at zoom 12, where the densest tiles stay well
## under the writer's per-tile feature limit; at zoom 12 parcels smaller than
## about 5 m (stacked strata lots) collapse and drop out, so the tiles are
## complete from zoom 13 (central Melbourne, 2 km box: 44,024 of 76,040
## parcels at z12, 76,003 at z13).
##
##   Rscript R/pmtiles.R               # TILES=regex on <dataset>/<STATE>; CORES=13; DRY=1 lists
## (after thelist-opendata's R/24_pmtiles.R)

suppressPackageStartupMessages({ library(jsonlite); library(duckdb); library(parallel) })

PUBLIC <- Sys.getenv("PUBLIC", "https://data.source.coop/mdsumner/banksia")
S3     <- Sys.getenv("S3", "s3://us-west-2.opendata.source.coop/mdsumner/banksia")
DEST   <- Sys.getenv("DEST", "out")
STAGE  <- file.path(Sys.getenv("STAGE", "stage"), "pmtiles")
CORES  <- as.integer(Sys.getenv("CORES", "13"))
MANF   <- "manifest/pmtiles.json"
STYLES <- "stac-styles"
sums <- read.csv("manifest/checksums.csv", colClasses = "character"); sha <- setNames(sums$sha256, sums$path)

## classes drawn from zoom 5 (roads_major); every class from zoom 10 (roads)
MAJOR <- c("motorway", "highway", "arterial")
CLASS_COLOURS <- c(motorway = "#7f0000", highway = "#b30000", arterial = "#d7301f", sub_arterial = "#ef6548",
                   collector = "#fc8d59", local = "#737373", access = "#969696", track = "#a6761d", path = "#1b9e77",
                   busway = "#7570b3", ferry = "#1f78b4", rail = "#252525", other = "#bdbdbd")
## zones_class.csv groups, after the usual planning-map colours
GROUP_COLOURS <- c(residential = "#f4a6a6", rural_residential = "#f7d6b5", village = "#e07b7b", commercial = "#4a7fd6",
                   mixed_use = "#c51b7d", industrial = "#6a3d9a", rural = "#e8e3a3", conservation = "#1b7837",
                   recreation = "#7fbf7b", community = "#f1c232", infrastructure = "#969696", special_purpose = "#bf812d",
                   future_urban = "#fdb863", waterway = "#6baed6", not_zoned = "#d9d9d9")
## protected areas: marine ones blue, the rest by who governs them (CAPAD GOVERNANCE)
PROTECTED_COLOURS <- c(marine = "#2b8cbe", government = "#238b45", joint = "#66c2a4", community = "#d95f0e", private = "#8856a7")
## mesh blocks by the ABS's category (MB_CATEGORY), after the planning-map colours of the zone groups
MB_COLOURS <- c(Residential = "#f4a6a6", Commercial = "#4a7fd6", Industrial = "#6a3d9a", Education = "#f1c232",
                `Hospital/Medical` = "#e31a1c", Parkland = "#7fbf7b", Water = "#6baed6", Transport = "#969696",
                `Primary Production` = "#e8e3a3", Other = "#d9d9d9")
## each statistical area level's outline, darker as the areas grow
LEVEL_LINES <- c(sa1 = "#737373", sa2 = "#525252", sa3 = "#3f007d", sa4 = "#54278f", gccsa = "#7f2704")
STATE_COLOURS <- c(VIC = "#1b9e77", NSW = "#d95f02", QLD = "#7570b3", TAS = "#e7298a", ACT = "#66a61e",
                   SA = "#e6ab02", WA = "#a6761d", NT = "#1f78b4", OT = "#666666")
ATTRIBUTION <- "banksia: data (c) the Australian state and territory custodians (CC BY); see each dataset's README"

DATASETS <- list(
  cadastre = list(view = "core_schema.sql", name = "cadastre_core", title = "Land parcels",
                  fields = c("state", "parcel_id", "lotplan"),
                  layers = list(parcels = list(minzoom = 12, maxzoom = 15, where = NULL))),
  roads = list(view = "roads_core.sql", name = "roads_core", title = "Roads",
               fields = c("state", "segment_id", "name", "class", "class_native"), classes = "roads_class.csv",
               layers = list(roads_major = list(minzoom = 5, maxzoom = 9,
                                                where = sprintf("class IN (%s)", paste0("'", MAJOR, "'", collapse = ", "))),
                             roads = list(minzoom = 10, maxzoom = 14, where = NULL))),
  ## points from zoom 14 (a z14 tile is about 2.4 km): a city's tile at z12 would hold too many to keep
  addresses = list(view = "addresses_core.sql", name = "addresses_core", title = "Addresses",
                   fields = c("state", "address_id", "address", "legal_parcel_id"),
                   attribution = "banksia: G-NAF (c) Geoscape Australia, Open G-NAF EULA (CC BY 4.0 with a use restriction on mailing); see the README",
                   layers = list(addresses = list(minzoom = 14, maxzoom = 15, where = NULL))),
  ## zones are larger than parcels: from zoom 8 (a z8 tile is about 150 km), simplified below 14
  zones = list(view = "zones_core.sql", name = "zones_core", title = "Planning zones",
               fields = c("state", "zone_id", "scheme", "zone_code", "zone_name", "zone_group"), classes = "zones_class.csv",
               layers = list(zones = list(minzoom = 8, maxzoom = 14, where = NULL))),
  ## boundaries: LGAs from zoom 4 (a state on a screen), localities from zoom 7, both simplified below their maxzoom
  localities = list(view = "localities_core.sql", name = "localities_core", title = "Suburbs and localities",
                    fields = c("state", "locality_id", "locality_name", "locality_class"),
                    attribution = "banksia: Administrative Boundaries (c) Geoscape Australia, licensed by the Commonwealth of Australia, CC BY 4.0",
                    layers = list(localities = list(minzoom = 7, maxzoom = 13, where = NULL))),
  lgas = list(view = "lgas_core.sql", name = "lgas_core", title = "Local government areas",
              fields = c("state", "lga_id", "lga_name", "lga_short_name"),
              attribution = "banksia: Administrative Boundaries (c) Geoscape Australia, licensed by the Commonwealth of Australia, CC BY 4.0",
              layers = list(lgas = list(minzoom = 4, maxzoom = 11, where = NULL))),
  ## protected areas from zoom 4 (the largest are bigger than some states), simplified below 13
  protected = list(view = "protected_core.sql", name = "protected_core", title = "Protected areas",
                   fields = c("state", "object_id", "pa_id", "name", "type", "iucn", "governance", "environment", "overlap"),
                   attribution = "banksia: CAPAD 2024 (c) Commonwealth of Australia (DCCEEW), from the state and territory agencies, CC BY 4.0",
                   layers = list(protected = list(minzoom = 4, maxzoom = 13, where = NULL))))
## the ABS's statistical areas, one dataset per level: mesh blocks from zoom 10 (a city's are a
## few hundred metres across), each level up from a lower zoom; the areas without geometry left out
ASGS <- list(meshblocks = list("Mesh Blocks", c("mb_code", "mb_category", "sa2_name"), 10, 14),
             sa1 = list("Statistical Areas Level 1", c("sa1_code", "sa2_name"), 8, 13),
             sa2 = list("Statistical Areas Level 2", c("sa2_code", "sa2_name"), 5, 12),
             sa3 = list("Statistical Areas Level 3", c("sa3_code", "sa3_name"), 4, 11),
             sa4 = list("Statistical Areas Level 4", c("sa4_code", "sa4_name"), 3, 10),
             gccsa = list("Greater Capital City Statistical Areas", c("gccsa_code", "gccsa_name"), 2, 9))
for (d in names(ASGS)) DATASETS[[d]] <- list(view = paste0(d, "_core.sql"), name = paste0(d, "_core"), title = ASGS[[d]][[1]],
  fields = c("state", ASGS[[d]][[2]]),
  attribution = "banksia: ASGS Edition 4 (2026) (c) Commonwealth of Australia (Australian Bureau of Statistics), CC BY 4.0",
  layers = setNames(list(list(minzoom = ASGS[[d]][[3]], maxzoom = ASGS[[d]][[4]], where = "geometry IS NOT NULL")), d))

## the state files in the store (from the checksums: what is published); one job per state, over
## all of that state's files
files <- sums$path[grepl("^[a-z0-9]+/state=[A-Z]+/[a-z]+\\.parquet$", sums$path)]
files <- data.frame(path = files, dataset = sub("/.*", "", files), state = sub(".*state=([A-Z]+)/.*", "\\1", files),
                    id = sub("\\.parquet$", "", basename(files)))
files <- files[files$dataset %in% names(DATASETS), ]
files$key <- paste0(files$dataset, "/", files$state)
jobs <- files[!duplicated(files$key), c("dataset", "state", "id", "key")]
multi <- jobs$key %in% files$key[duplicated(files$key)]
jobs$id[multi] <- tolower(jobs$state[multi])
if (nzchar(Sys.getenv("TILES"))) jobs <- jobs[grepl(Sys.getenv("TILES"), jobs$key), ]
paths_of <- function(j) files$path[files$key == j$key]
## the sha256 of a job's source: its file's, or of its files' paths and sha256s together
source_sha <- function(paths) if (length(paths) == 1) sha[[paths]] else {
  f <- tempfile(); writeLines(paste(paths, sha[paths]), f); h <- sha_file(f); unlink(f); h }
man <- if (file.exists(MANF)) fromJSON(MANF, simplifyVector = FALSE) else list()

md5_of <- function(x) { f <- tempfile(); writeLines(as.character(toJSON(x, auto_unbox = TRUE)), f); h <- unname(tools::md5sum(f)); unlink(f); h }
sha_file <- function(f) sub(" .*", "", system(sprintf("sha256sum %s", shQuote(f)), intern = TRUE))
remote_size <- function(url) {                     # Content-Length from a HEAD request; NA if unreachable
  h <- tryCatch(curlGetHeaders(url), error = function(e) character())
  cl <- grep("^content-length:", h, ignore.case = TRUE, value = TRUE)
  if (length(cl)) as.numeric(trimws(sub("^[^:]*:", "", cl[length(cl)]))) else NA_real_
}
## no hive folder for tiles: nothing reads them as partitions, and an "=" in the URL breaks
## viewers that pass it on unencoded (pmtiles.io's ?url= cuts it at the "=")
tile_path <- function(j) sprintf("pmtiles/%s/%s.pmtiles", j$dataset, j$id)

build <- function(i) {
  j <- jobs[i, ]; ds <- DATASETS[[j$dataset]]
  rel <- tile_path(j); out <- file.path(DEST, rel)
  cfg_md5 <- md5_of(ds[c("fields", "layers")])
  prev <- man[[j$key]]; paths <- paths_of(j); src_sha <- source_sha(paths)
  have <- file.exists(out) || (!is.null(prev$bytes) && identical(remote_size(paste0(PUBLIC, "/", rel)), as.numeric(prev$bytes)))
  if (!is.null(prev) && identical(prev$source_sha256, src_sha) && identical(prev$tiles_md5, cfg_md5) && have) { prev$path <- rel; return(prev) }
  if (Sys.getenv("DRY") == "1") { message("would build ", rel); return(prev) }
  t0 <- Sys.time()
  stage <- file.path(STAGE, j$dataset, j$state); dir.create(stage, recursive = TRUE, showWarnings = FALSE)
  ## one staging Parquet per layer, from the core view over the local file (the same bytes as the
  ## store's, checked by size), or over the store itself when there is no local copy (CI)
  con <- dbConnect(duckdb(shared_home = FALSE)); on.exit(dbDisconnect(con, shutdown = TRUE), add = TRUE)
  loc <- file.path(DEST, paths)
  local_ok <- all(file.exists(loc)) && identical(as.numeric(file.size(loc)), as.numeric(sums$bytes[match(paths, sums$path)]))
  ## an explicit anonymous secret: otherwise DuckDB signs with any AWS_* key in the environment
  ## (a Source Cooperative key, in CI and make dispatch), which the public bucket refuses
  if (!local_ok) invisible(dbExecute(con, "INSTALL httpfs; LOAD httpfs; CREATE OR REPLACE SECRET anon (TYPE s3, PROVIDER config, KEY_ID '', SECRET '', SESSION_TOKEN '', REGION 'us-west-2', URL_STYLE 'path');"))
  invisible(dbExecute(con, sprintf("SET VARIABLE dest = '%s/%s'", if (local_ok) DEST else S3, j$dataset)))
  if (!is.null(ds$classes)) invisible(dbExecute(con, sprintf("SET VARIABLE classes = '%s'", ds$classes)))
  invisible(dbExecute(con, paste(readLines(ds$view), collapse = "\n")))
  for (ly in names(ds$layers)) {
    w <- ds$layers[[ly]]$where
    invisible(dbExecute(con, sprintf("COPY (SELECT %s, geometry FROM %s WHERE state = '%s'%s) TO '%s' (FORMAT parquet)",
      paste(ds$fields, collapse = ", "), ds$name, j$state, if (is.null(w)) "" else paste(" AND", w),
      file.path(stage, paste0(ly, ".parquet")))))
  }
  ## a VRT naming each layer; CONF gives each its zooms
  vrt <- file.path(stage, "layers.vrt")
  writeLines(c("<OGRVRTDataSource>", vapply(names(ds$layers), function(ly) sprintf(
    "  <OGRVRTLayer name=\"%s\"><SrcDataSource>%s</SrcDataSource><SrcLayer>%s</SrcLayer><LayerSRS>EPSG:7844</LayerSRS></OGRVRTLayer>",
    ly, normalizePath(file.path(stage, paste0(ly, ".parquet"))), ly), ""), "</OGRVRTDataSource>"), vrt)
  conf <- toJSON(lapply(ds$layers, function(l) list(minzoom = l$minzoom, maxzoom = l$maxzoom)), auto_unbox = TRUE)
  zooms <- range(unlist(lapply(ds$layers, function(l) c(l$minzoom, l$maxzoom))))
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE); unlink(out)
  log <- file.path(stage, "gdal.log")
  rc <- system2("ogr2ogr", c("-f", "PMTiles", shQuote(out), shQuote(vrt),
    "-dsco", sprintf("MINZOOM=%d", zooms[1]), "-dsco", sprintf("MAXZOOM=%d", zooms[2]),
    "-dsco", shQuote(paste0("CONF=", conf)),
    "-dsco", "SIMPLIFICATION=2", "-dsco", "SIMPLIFICATION_MAX_ZOOM=1",
    "-dsco", "MAX_SIZE=2000000", "-dsco", "MAX_FEATURES=400000",
    "-dsco", shQuote(sprintf("NAME=%s, %s", ds$title, j$state)),
    "-dsco", shQuote(sprintf("DESCRIPTION=%s. From %s/%s", ds$attribution %||% ATTRIBUTION, PUBLIC,
                             if (length(paths) == 1) paths else paste0(dirname(paths[1]), "/"))),
    "-dsco", shQuote(paste0("TEMPORARY_DB=", normalizePath(stage), "/tmp.db"))),
    stdout = log, stderr = log)
  if (rc != 0L || !file.exists(out)) stop(j$key, ": ogr2ogr failed, see ", log)
  unlink(list.files(stage, "\\.(parquet|db)$", full.names = TRUE))
  message(j$key, ": ", round(file.size(out) / 1e6, 1), " MB in ", round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1), " min")
  list(path = rel, dataset = j$dataset, state = j$state, layers = I(names(ds$layers)),
       zooms = lapply(ds$layers, function(l) c(l$minzoom, l$maxzoom)), fields = I(ds$fields),
       bytes = file.size(out), sha256 = sha_file(out), source = if (length(paths) == 1) paths else I(paths), source_sha256 = src_sha,
       tiles_md5 = cfg_md5, built = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
}

## ---- styles: every state's tileset as a source, drawn alike ---------------------------------------
match_on <- function(field, colours, fallback = "#bdbdbd")
  c(list("match", list("get", field)), unlist(Map(function(v, k) list(v, k), names(colours), unname(colours)),
                                              recursive = FALSE, use.names = FALSE), list(fallback))
style_for <- function(dataset, tiles) {
  ds <- DATASETS[[dataset]]
  src <- setNames(lapply(tiles, function(t) list(type = "vector", url = paste0("pmtiles://", PUBLIC, "/", t$path),
                                                  attribution = ds$attribution %||% ATTRIBUTION)),
                  vapply(tiles, function(t) tolower(t$state), ""))
  layers <- unlist(lapply(names(src), function(s) {
    if (dataset == "cadastre") list(
      list(id = paste0(s, "-parcels-fill"), type = "fill", source = s, `source-layer` = "parcels",
           paint = list(`fill-color` = match_on("state", STATE_COLOURS), `fill-opacity` = 0.25)),
      list(id = paste0(s, "-parcels-line"), type = "line", source = s, `source-layer` = "parcels",
           paint = list(`line-color` = "#1f4e45", `line-width` = list("interpolate", list("linear"), list("zoom"), 12, 0.2, 16, 1.2))))
    else if (dataset == "zones") list(
      list(id = paste0(s, "-zones-fill"), type = "fill", source = s, `source-layer` = "zones",
           paint = list(`fill-color` = match_on("zone_group", GROUP_COLOURS), `fill-opacity` = 0.6)),
      list(id = paste0(s, "-zones-line"), type = "line", source = s, `source-layer` = "zones",
           paint = list(`line-color` = "#555555", `line-width` = list("interpolate", list("linear"), list("zoom"), 8, 0.1, 15, 0.8))))
    else if (dataset %in% c("localities", "lgas")) list(
      list(id = paste0(s, "-", dataset, "-fill"), type = "fill", source = s, `source-layer` = dataset,
           paint = list(`fill-color` = match_on("state", STATE_COLOURS), `fill-opacity` = 0.12)),
      list(id = paste0(s, "-", dataset, "-line"), type = "line", source = s, `source-layer` = dataset,
           paint = list(`line-color` = if (dataset == "lgas") "#3f007d" else "#525252",
                        `line-width` = list("interpolate", list("linear"), list("zoom"), 4, 0.4, 13, if (dataset == "lgas") 2 else 1.2))))
    else if (dataset == "protected") {
      kind <- list("case", list("==", list("get", "environment"), "marine"), PROTECTED_COLOURS[["marine"]],
                   match_on("governance", PROTECTED_COLOURS[-1]))
      list(list(id = paste0(s, "-protected-fill"), type = "fill", source = s, `source-layer` = "protected",
                paint = list(`fill-color` = kind, `fill-opacity` = 0.45)),
           list(id = paste0(s, "-protected-line"), type = "line", source = s, `source-layer` = "protected",
                paint = list(`line-color` = kind, `line-width` = list("interpolate", list("linear"), list("zoom"), 4, 0.3, 13, 1.2))))
    }
    else if (dataset == "meshblocks") list(
      list(id = paste0(s, "-meshblocks-fill"), type = "fill", source = s, `source-layer` = "meshblocks",
           paint = list(`fill-color` = match_on("mb_category", MB_COLOURS), `fill-opacity` = 0.55)),
      list(id = paste0(s, "-meshblocks-line"), type = "line", source = s, `source-layer` = "meshblocks",
           paint = list(`line-color` = "#555555", `line-width` = list("interpolate", list("linear"), list("zoom"), 10, 0.1, 15, 0.8))))
    else if (dataset %in% names(LEVEL_LINES)) list(
      list(id = paste0(s, "-", dataset, "-fill"), type = "fill", source = s, `source-layer` = dataset,
           paint = list(`fill-color` = match_on("state", STATE_COLOURS), `fill-opacity` = 0.12)),
      list(id = paste0(s, "-", dataset, "-line"), type = "line", source = s, `source-layer` = dataset,
           paint = list(`line-color` = LEVEL_LINES[[dataset]],
                        `line-width` = list("interpolate", list("linear"), list("zoom"), DATASETS[[dataset]]$layers[[1]]$minzoom, 0.4,
                                            DATASETS[[dataset]]$layers[[1]]$maxzoom, 1.6))))
    else if (dataset == "addresses") list(
      list(id = paste0(s, "-addresses"), type = "circle", source = s, `source-layer` = "addresses",
           paint = list(`circle-color` = "#08519c", `circle-opacity` = 0.8, `circle-stroke-color` = "#ffffff",
                        `circle-stroke-width` = list("interpolate", list("linear"), list("zoom"), 14, 0, 16, 0.6),
                        `circle-radius` = list("interpolate", list("linear"), list("zoom"), 14, 1.2, 16, 3.5))))
    else lapply(c("roads_major", "roads"), function(ly) {
      major <- list("in", list("get", "class"), list("literal", c(MAJOR, "sub_arterial")))
      list(id = paste0(s, "-", ly), type = "line", source = s, `source-layer` = ly,
           paint = list(`line-color` = match_on("class", CLASS_COLOURS),
                        `line-width` = list("interpolate", list("linear"), list("zoom"),
                                            5, list("case", major, 1, 0.3), 14, list("case", major, 3.5, 1.2))))
    })
  }), recursive = FALSE)
  legend <- switch(dataset, cadastre = , localities = , lgas = , sa1 = , sa2 = , sa3 = , sa4 = , gccsa = STATE_COLOURS[intersect(names(STATE_COLOURS), vapply(tiles, `[[`, "", "state"))],
                   addresses = c(address = "#08519c"), zones = GROUP_COLOURS, protected = PROTECTED_COLOURS, meshblocks = MB_COLOURS, CLASS_COLOURS)
  list(version = 8, name = paste(ds$title, switch(dataset, cadastre = , localities = , lgas = , sa1 = , sa2 = , sa3 = , sa4 = , gccsa = "by state", addresses = "(default geocode)", zones = "by group", protected = "by governance (marine in blue)", meshblocks = "by category", "by class")),
       metadata = list(legend = unname(Map(function(v, k) list(label = v, value = v, color = k), names(legend), unname(legend))),
                       attribution = ds$attribution %||% ATTRIBUTION),
       sources = src, layers = unname(layers))
}

if (Sys.getenv("DRY") == "1") { invisible(lapply(seq_len(nrow(jobs)), build)); quit(save = "no") }
res <- mclapply(seq_len(nrow(jobs)), function(i) tryCatch(build(i), error = function(e) { message(conditionMessage(e)); NULL }),
                mc.cores = CORES, mc.preschedule = FALSE)
names(res) <- jobs$key
for (k in jobs$key) if (!is.null(res[[k]])) man[[k]] <- res[[k]]
man <- man[order(names(man))]
writeLines(toJSON(man, auto_unbox = TRUE, pretty = TRUE, null = "null"), MANF)
dir.create(STYLES, showWarnings = FALSE)
for (d in unique(vapply(man, `[[`, "", "dataset"))) {
  tiles <- Filter(function(t) t$dataset == d, man)
  writeLines(toJSON(style_for(d, tiles), auto_unbox = TRUE, pretty = TRUE), file.path(STYLES, paste0(d, ".json")))
}
failed <- setdiff(jobs$key, names(Filter(Negate(is.null), res)))
message("tilesets in ", MANF, ": ", length(man), if (length(failed)) paste0("; failed: ", paste(failed, collapse = ", ")) else "")
