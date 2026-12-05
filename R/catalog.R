#!/usr/bin/env Rscript
## catalog.R
## site/catalog.json: one entry per state file of every dataset in the store,
## for the listing site (site/index.html, GitHub Pages) and the STAC catalogue.
##
## Read from the store itself, so the listing is what is actually there:
##   file list and sizes      anonymous S3 listing (DuckDB read_blob, path style)
##   rows, columns, types     Parquet footers (parquet_file_metadata, parquet_schema)
##   geometry type, bbox, CRS GeoParquet 'geo' metadata
## joined to provenance: the store's manifest/harvest.csv (when, from which
## service, its count) and sources.csv (licence, source URL, notes). Plus the
## outline of the states (Natural Earth, public domain) in GDA2020 Australian
## Albers (EPSG:9473) for the locator map and the thumbnails.
##
##   Rscript R/catalog.R            # writes site/catalog.json
## (after thelist-opendata's R/20_catalog.R)

suppressPackageStartupMessages({ library(duckdb); library(jsonlite); library(gdalraster); library(geos); library(wk); library(PROJ) })

PUBLIC <- Sys.getenv("PUBLIC", "https://data.source.coop/mdsumner/banksia")
S3     <- Sys.getenv("S3", "s3://us-west-2.opendata.source.coop/mdsumner/banksia")
OUT    <- Sys.getenv("CATALOG", "site/catalog.json")
ALBERS <- "EPSG:9473"                    # GDA2020 / Australian Albers, metres
OUTLINE_SRC <- "/vsizip//vsicurl/https://naciscdn.org/naturalearth/50m/cultural/ne_50m_admin_1_states_provinces.zip"
Sys.setenv(GDAL_DISABLE_READDIR_ON_OPEN = "EMPTY_DIR", GDAL_HTTP_MAX_RETRY = "5", GDAL_HTTP_RETRY_DELAY = "2")

DATASETS <- list(
  cadastre = list(title = "Land parcels", noun = "parcels", view = "cadastre/core_schema.sql", view_name = "cadastre_core",
                  description = paste("Cadastral land parcels from every state and territory that publishes them openly,",
                                      "one GeoParquet per state with the custodian's own fields, GDA2020.")),
  roads = list(title = "Roads", noun = "segments", view = "roads/roads_core.sql", view_name = "roads_core", classes = "roads/roads_class.csv",
               description = paste("Road networks from every state and territory that publishes one openly (the NT",
                                   "Government's own roads only), one GeoParquet per state with the custodian's own fields, GDA2020.")),
  addresses = list(title = "Addresses", noun = "addresses", view = "addresses/addresses_core.sql", view_name = "addresses_core",
                   parcel_link = "addresses/address_parcel.sql",
                   description = paste("Every address in G-NAF, Geoscape Australia's national address file, one GeoParquet per",
                                       "state with G-NAF's own fields (its ADDRESS_VIEW), each at its default geocode, GDA2020;",
                                       "linked to land parcels by the parcel identifier G-NAF records, and to the ABS's 2026 mesh",
                                       "blocks (and so every statistical area) by G-NAF's own mesh block code.")),
  zones = list(title = "Planning zones", noun = "zone polygons", view = "zones/zones_core.sql", view_name = "zones_core",
               classes = "zones/zones_class.csv",
               description = paste("Planning scheme zones from every state and territory that publishes them openly and statewide,",
                                   "one GeoParquet per state with the custodian's own fields, GDA2020, and from the Queensland",
                                   "councils that publish theirs (Queensland has no statewide zoning), one GeoParquet per council;",
                                   "each zone also in a common group (residential, commercial, industrial, rural, conservation, ...).")),
  localities = list(title = "Suburbs and localities", noun = "locality polygons", view = "localities/localities_core.sql",
                    view_name = "localities_core",
                    description = paste("Every gazetted locality (suburb or town) in Australia, from Geoscape's Administrative Boundaries,",
                                        "one GeoParquet per state with Geoscape's own fields, GDA2020; each locality's id is G-NAF's",
                                        "LOCALITY_PID, so addresses join to their locality without geometry.")),
  lgas = list(title = "Local government areas", noun = "LGA polygons", view = "lgas/lgas_core.sql", view_name = "lgas_core",
              links = "lgas/lga_locality.csv",
              description = paste("Every local government area (council) in Australia, and the unincorporated areas, from Geoscape's",
                                  "Administrative Boundaries, one GeoParquet per state with Geoscape's own fields, GDA2020; with",
                                  "the links between LGAs and localities.")),
  protected = list(title = "Protected areas", noun = "protected area polygons", view = "protected/protected_core.sql",
                   view_name = "protected_core",
                   description = paste("Australia's terrestrial and marine protected areas (national parks, reserves, Indigenous Protected Areas,",
                                       "private covenants, marine parks) from CAPAD, the Commonwealth's Collaborative Australian Protected",
                                       "Areas Database compiled from the state and territory agencies, one GeoParquet per state (and for",
                                       "Commonwealth waters and the external territories) with CAPAD's own fields, GDA2020.")))
## the ABS's statistical areas (ASGS Edition 4, 2026): one dataset per level, each level made of whole areas of the one below
ASGS_TEXT <- paste("of the Australian Statistical Geography Standard (ASGS) Edition 4 (2026), the Australian Bureau of Statistics' areas",
                   "for the 2026 Census and its other statistics, one GeoParquet per state with the ABS's own fields, GDA2020")
ASGS <- list(meshblocks = list("Mesh Blocks", "mesh blocks", "The mesh blocks, the smallest areas (in towns 30 to 60 dwellings; each one main land use, its category),"),
             sa1 = list("Statistical Areas Level 1", "SA1s", "Statistical Areas Level 1 (200 to 800 people; the smallest areas of most Census tables),"),
             sa2 = list("Statistical Areas Level 2", "SA2s", "Statistical Areas Level 2 (3,000 to 25,000 people: a suburb, or a country town and its surrounds),"),
             sa3 = list("Statistical Areas Level 3", "SA3s", "Statistical Areas Level 3 (30,000 to 130,000 people: a city's region or a regional district),"),
             sa4 = list("Statistical Areas Level 4", "SA4s", "Statistical Areas Level 4 (100,000 to 500,000 people: labour market regions),"),
             gccsa = list("Greater Capital City Statistical Areas", "GCCSAs", "Greater Capital City Statistical Areas (each capital's labour market, and the rest of its state),"))
for (d in names(ASGS)) DATASETS[[d]] <- list(title = ASGS[[d]][[1]], noun = ASGS[[d]][[2]], view = sprintf("%s/%s_core.sql", d, d),
                                             view_name = paste0(d, "_core"), description = paste0(ASGS[[d]][[3]], " ", ASGS_TEXT, "; each area also carries the codes and names of the larger areas it lies in."))
STATE_NAMES <- c(VIC = "Victoria", NSW = "New South Wales", QLD = "Queensland", SA = "South Australia",
                 WA = "Western Australia", TAS = "Tasmania", ACT = "Australian Capital Territory", NT = "Northern Territory",
                 OT = "Other Territories",
                 ## CAPAD's own codes (protected areas): Commonwealth waters, the external territories, Jervis Bay
                 COM = "Commonwealth waters", EXT = "External Territories", JBT = "Jervis Bay Territory")
## a 10 km window at each capital for the read-in-place examples (lon, lat); OT and JBT at Jervis Bay
## village; COM (Commonwealth marine parks) at Green Island on the Great Barrier Reef, EXT at Norfolk Island
CAPITALS <- list(VIC = c(144.963, -37.814), NSW = c(151.207, -33.868), QLD = c(153.026, -27.470), SA = c(138.601, -34.929),
                 WA = c(115.861, -31.952), TAS = c(147.327, -42.882), ACT = c(149.130, -35.281), NT = c(130.845, -12.463),
                 OT = c(150.695, -35.150), JBT = c(150.695, -35.150), COM = c(145.971, -16.757), EXT = c(167.948, -29.040))
## a file covering part of a state (sources.csv 'area': a Queensland council) gets a window at its
## own centre, named for the snippets
AREA_PLACES <- list(brisbane = list("Brisbane", c(153.026, -27.470)), goldcoast = list("Southport", c(153.400, -27.967)),
                    moretonbay = list("Strathpine", c(152.990, -27.305)), logan = list("Springwood", c(153.130, -27.613)),
                    sunshinecoast = list("Maroochydore", c(153.090, -26.655)), townsville = list("Townsville", c(146.817, -19.259)),
                    bundaberg = list("Bundaberg", c(152.348, -24.866)), rockhampton = list("Rockhampton", c(150.511, -23.378)),
                    ## keyed <dataset>/<id> for one dataset's file: Jervis Bay has no LGA
                    `lgas/ot` = list("Christmas Island", c(105.672, -10.425)))
place_of <- function(dataset, id) AREA_PLACES[[paste0(dataset, "/", id)]] %||% AREA_PLACES[[id]]
window_at <- function(st, place = NULL) {
  p <- if (!is.null(place)) place[[2]] else CAPITALS[[st]]
  dy <- 0.045; dx <- round(dy / cos(p[2] * pi / 180), 3)
  round(c(p[1] - dx, p[2] - dy, p[1] + dx, p[2] + dy), 3)
}

con <- dbConnect(duckdb(shared_home = FALSE))
## an explicit anonymous secret: otherwise DuckDB signs with any AWS_* key in the environment
## (a Source Cooperative key, in CI and make dispatch), which the public bucket refuses
invisible(dbExecute(con, "INSTALL httpfs; LOAD httpfs; CREATE OR REPLACE SECRET anon (TYPE s3, PROVIDER config, KEY_ID '', SECRET '', SESSION_TOKEN '', REGION 'us-west-2', URL_STYLE 'path');
                          SET enable_geoparquet_conversion = false;"))
rel <- function(x) sub(paste0("^", S3, "/"), "", x)

## ---- files ------------------------------------------------------------------
ls <- dbGetQuery(con, sprintf("SELECT filename, size FROM read_blob('%s/*/state=*/*.parquet')", S3))
ls$path <- rel(ls$filename)
ls$dataset <- sub("/.*", "", ls$path)
ls$state <- sub(".*/state=([A-Z]+)/.*", "\\1", ls$path)
ls$id <- sub("\\.parquet$", "", basename(ls$path))
ls <- ls[ls$dataset %in% names(DATASETS), ]
message(nrow(ls), " state files")

## ---- parquet footers ------------------------------------------------------------
pq <- paste0(S3, "/*/state=*/*.parquet")
nrows <- dbGetQuery(con, sprintf("SELECT file_name, sum(num_rows) AS num_rows FROM parquet_file_metadata('%s') GROUP BY ALL", pq))
geo <- dbGetQuery(con, sprintf("SELECT file_name, decode(value) v FROM parquet_kv_metadata('%s') WHERE decode(key) = 'geo'", pq))
sch <- dbGetQuery(con, sprintf("SELECT file_name, name, type, converted_type, logical_type, num_children FROM parquet_schema('%s')", pq))
ptype <- function(type, conv) {
  out <- ifelse(is.na(conv), c(BYTE_ARRAY = "binary", INT32 = "int32", INT64 = "int64", DOUBLE = "double",
                               FLOAT = "float", BOOLEAN = "bool", FIXED_LEN_BYTE_ARRAY = "binary")[type],
                c(UTF8 = "string", INT_16 = "int16", INT_8 = "int8", DATE = "date", TIMESTAMP_MILLIS = "datetime",
                  TIMESTAMP_MICROS = "datetime", DECIMAL = "decimal")[conv])
  ifelse(is.na(out), tolower(type), out)
}
## top-level columns only: drop the root and the children of struct columns (geometry_bbox)
columns <- lapply(split(sch, sch$file_name), function(d) {
  keep <- rep(TRUE, nrow(d)); keep[1] <- FALSE
  i <- 2L
  while (i <= nrow(d)) { k <- d$num_children[i]; if (!is.na(k) && k > 0) { keep[i] <- FALSE; keep[i + seq_len(k)] <- FALSE; i <- i + k }; i <- i + 1L }
  d <- d[keep & !d$name %in% c("geometry", "geometry_bbox"), ]
  unname(Map(function(n, t) c(n, t), d$name, ptype(d$type, d$converted_type)))
})

## ---- provenance -------------------------------------------------------------------
logf <- tempfile(fileext = ".csv"); download.file(paste0(PUBLIC, "/manifest/harvest.csv"), logf, quiet = TRUE)
hlog <- read.csv(logf, colClasses = "character")
hlog <- hlog[hlog$status == "0", ]
src <- read.csv("sources.csv", colClasses = "character", na.strings = "")
provenance <- function(dataset, id) {
  h <- hlog[hlog$dataset == dataset & hlog$id == id, ]; h <- h[nrow(h), ]
  s <- src[src$dataset == dataset & src$id == id, ]
  if (!nrow(h) || !nrow(s)) return(list())
  list(url = s$source_url, route = s$route, licence = s$licence, notes = s$notes %||% NA, area = s$area %||% NA,
       native_crs = s$native_crs, request_crs = s$request_crs, ct = s$ct %||% NA,
       ct2_where = s$ct2_where %||% NA, ct2 = s$ct2 %||% NA,
       key = h$key, harvested = h$finished, service_count = as.numeric(h$service_count),
       rows = as.numeric(h$rows), distinct_keys = as.numeric(h$distinct_keys))
}

## ---- lon/lat to Albers km ------------------------------------------------------------
to_albers <- function(x, y) wk_coords(wk_transform(xy(x, y), proj_trans_create("OGC:CRS84", ALBERS)))
bbox_albers <- function(b) {           # densified edges, km
  t <- seq(0, 1, length.out = 21)
  x <- c(b[1] + t * (b[3] - b[1]), rep(b[3], 21), b[3] - t * (b[3] - b[1]), rep(b[1], 21))
  y <- c(rep(b[2], 21), b[2] + t * (b[4] - b[2]), rep(b[4], 21), b[4] - t * (b[4] - b[2]))
  p <- to_albers(x, y); round(c(min(p$x), min(p$y), max(p$x), max(p$y)) / 1000)
}

## ---- items ----------------------------------------------------------------------------
items <- lapply(seq_len(nrow(ls)), function(i) {
  r <- ls[i, ]; f <- r$filename; ds <- DATASETS[[r$dataset]]
  area <- src$area[src$dataset == r$dataset & src$id == r$id]; area <- if (length(area)) area[1] else NA
  ## the STAC item: <dataset>-<state>, or <dataset>-<state>-<id> for a file covering part of a state
  stac_id <- paste0(r$dataset, "-", tolower(r$state), if (!is.na(area)) paste0("-", r$id))
  it <- list(path = r$path, dataset = r$dataset, dataset_title = ds$title, state = r$state,
             state_name = unname(STATE_NAMES[r$state]), area = area, stac_id = stac_id,
             title = sprintf("%s: %s%s", ds$title, STATE_NAMES[[r$state]], if (is.na(area)) "" else paste0(", ", area)),
             id = r$id, bytes = r$size, rows = nrows$num_rows[match(f, nrows$file_name)], columns = columns[[f]])
  g <- geo$v[match(f, geo$file_name)]
  if (!is.na(g)) {
    g <- fromJSON(g); gc <- g$columns[[g$primary_column]]
    it$geometry <- paste(gc$geometry_types, collapse = "/")
    id <- gc$crs$id
    it$crs <- if (!is.null(id)) paste0(id$authority, ":", id$code) else if (is.null(gc$crs)) "OGC:CRS84" else gc$crs$name
    it$bbox <- round(unlist(gc$bbox), 6)
    it$bbox_albers <- bbox_albers(it$bbox)
  }
  pl <- place_of(r$dataset, r$id)
  it$window <- window_at(r$state, pl)
  it$place <- if (!is.null(pl)) pl[[1]] else NA
  it$source <- provenance(r$dataset, r$id)
  it
})
crs <- table(vapply(items, function(x) x$crs %||% "none", ""))
message("crs: ", paste(names(crs), crs, collapse = ", "))
if (!identical(names(crs), "EPSG:7844")) warning("not every file declares EPSG:7844")

datasets <- lapply(names(DATASETS), function(d) {
  its <- Filter(function(it) it$dataset == d, items); ds <- DATASETS[[d]]
  b <- do.call(rbind, lapply(its, `[[`, "bbox"))
  list(id = d, title = ds$title, noun = ds$noun, description = ds$description,
       states = I(unique(vapply(its, `[[`, "", "state"))), files = length(its),
       areas = I(Filter(Negate(is.na), vapply(its, function(x) x$area %||% NA_character_, ""))),
       rows = sum(vapply(its, function(x) as.numeric(x$rows), 0)),
       bytes = sum(vapply(its, function(x) as.numeric(x$bytes), 0)),
       bbox = c(min(b[, 1]), min(b[, 2]), max(b[, 3]), max(b[, 4])),
       readme = paste0(PUBLIC, "/", d, "/README.md"), view = paste0(PUBLIC, "/", ds$view), view_name = ds$view_name,
       classes = if (!is.null(ds$classes)) paste0(PUBLIC, "/", ds$classes),
       parcel_link = if (!is.null(ds$parcel_link)) paste0(PUBLIC, "/", ds$parcel_link),
       links = if (!is.null(ds$links)) paste0(PUBLIC, "/", ds$links),
       glob = sprintf("%s/%s/state=*/*.parquet", S3, d))
})

## ---- outline of the states, Albers km (y up -> negated for SVG) ------------------------------
v <- new(GDALVector, OUTLINE_SRC, "ne_50m_admin_1_states_provinces")
v$setAttributeFilter("adm0_a3 = 'AUS'"); v$returnGeomAs <- "WKB"   # (selecting fields would hide adm0_a3 from the filter)
d <- v$fetch(-1); gcol <- v$defaultGeomColName; v$close()          # the reader names it ('geom' for a shapefile)
g <- wk_transform(wk::wkb(unname(lapply(d[[gcol]], as.raw))), proj_trans_create("OGC:CRS84", ALBERS))
g <- geos_simplify_preserve_topology(as_geos_geometry(g), 4000)
ring_path <- function(gg) {
  rings <- wk_coords(as_wkb(gg))
  rings <- rings[order(rings$feature_id, rings$part_id, rings$ring_id), ]
  key <- paste(rings$feature_id, rings$part_id, rings$ring_id)
  paste(vapply(split(rings, factor(key, unique(key))), function(r) {
    if (nrow(r) < 4) return("")
    paste0("M", paste(sprintf("%.0f %.0f", r$x / 1000, -r$y / 1000), collapse = "L"), "Z") }, ""), collapse = "")
}
## parts smaller than 300 km2 (most islands) are dropped from the drawing
parts <- geos_unnest(g, keep_multi = FALSE); parts <- parts[geos_area(parts) > 3e8]
outline <- ring_path(parts)
ob <- round(unlist(unclass(wk_bbox(as_wkb(parts)))) / 1000)

cat_json <- list(generated = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                 https = PUBLIC, s3 = S3, albers = ALBERS, outline = outline,
                 outline_bbox = unname(ob[c("xmin", "ymin", "xmax", "ymax")]),
                 outline_source = "Natural Earth 1:50m admin-1 states (public domain), simplified",
                 datasets = datasets, items = items)
dir.create(dirname(OUT), showWarnings = FALSE, recursive = TRUE)
writeLines(toJSON(cat_json, auto_unbox = TRUE, null = "null", na = "null", digits = NA, dataframe = "rows"), OUT)
message("wrote ", OUT, " (", length(items), " items, ", round(file.size(OUT) / 1024), " KiB)")
