#!/usr/bin/env Rscript
## stac.R
## A STAC 1.1 catalogue of the store, conforming to the Portolan profile
## (https://schemas.portolan-sdi.org/portolan/v0.1.0/schema.json), so it opens in
## the Portolan Browser and validates with `portolan check`.
##
##   <STAC_OUT>/catalog.json, README.md, AGENTS.md                root
##   <STAC_OUT>/<dataset>/collection.json, README.md, AGENTS.md   one collection per dataset
##     thumbnail.png, styles/default.json                         preview; MapLibre style of every state's tiles
##   <STAC_OUT>/<dataset>/<dataset>-<state>/<dataset>-<state>.json   one item per state file
##     thumbnail.png
##
## One item per state file, not Portolan's partition extension: a partitioned
## collection must share one Parquet schema (PTL-DAT-014), and banksia keeps each
## custodian's own fields, so every state file has its own `table:columns`. The
## core view (and the roads class crosswalk) that gives every state the same
## columns is a collection asset. Built from site/catalog.json (what is in the
## store; R/catalog.R), manifest/checksums.csv, stac-thumbs/ and, for tiles
## already live in the store, manifest/pmtiles.json. Asset hrefs are absolute
## https URLs into the store, so the tree can be served from anywhere: published
## in the store under stac/ (make publish-stac), with a copy on GitHub Pages.
##
##   Rscript R/stac.R            # then portolan stac-geoparquet, R/stac_index.R (make stac)
## Also writes site/stac-paths.json (dataset -> collection.json) for the site.
## (after thelist-opendata's R/22_stac.R)

suppressPackageStartupMessages({ library(jsonlite) })

ASSET_BASE <- Sys.getenv("ASSET_BASE", "https://data.source.coop/mdsumner/banksia")
STAC_OUT   <- Sys.getenv("STAC_OUT", "site/stac")
STAC_BASE  <- Sys.getenv("STAC_BASE", paste0(ASSET_BASE, "/stac"))
THUMBS     <- Sys.getenv("THUMBS", "stac-thumbs")
SITE       <- Sys.getenv("SITE", "https://mdsumner.github.io/banksia/")
STAC_VERSION <- "1.1.0"
EXT <- c(portolan = "https://schemas.portolan-sdi.org/portolan/v0.1.0/schema.json",
         file = "https://stac-extensions.github.io/file/v2.1.0/schema.json",
         proj = "https://stac-extensions.github.io/projection/v2.0.0/schema.json",
         table = "https://stac-extensions.github.io/table/v1.2.0/schema.json",
         wml = "https://stac-extensions.github.io/web-map-links/v1.3.0/schema.json")
ROOT_TITLE <- "Australian Open Spatial Data (banksia)"
## keyed by licence; spdx is what STAC's license field gets ("other" for a licence without an SPDX id)
LICENCES <- list(
  "CC-BY-4.0" = list(spdx = "CC-BY-4.0", links = list(list(url = "https://creativecommons.org/licenses/by/4.0/", title = "CC BY 4.0"))),
  "CC-BY-3.0-AU" = list(spdx = "CC-BY-3.0-AU", links = list(list(url = "https://creativecommons.org/licenses/by/3.0/au/", title = "CC BY 3.0 AU"))),
  ## NT's catalogue says only "Creative Commons Attribution", with no version
  "NT-CC-BY" = list(spdx = "other", links = list(list(url = "https://data.nt.gov.au/dataset/nt-government-controlled-roads",
                                                      title = "Creative Commons Attribution (no version stated; NT catalogue entry)"))),
  ## CC BY 4.0's text plus a use restriction on mailing: not CC-BY-4.0 itself
  "G-NAF" = list(spdx = "other", links = list(
    list(url = "https://data.gov.au/data/dataset/19432f89-dc3a-4ef3-b943-5326ef1dbecc/resource/09f74802-08b1-4214-a6ea-3591b2753d30/download/20160226-eula-open-g-naf.pdf",
         title = "Open G-NAF End User Licence Agreement (CC BY 4.0 with a use restriction)", type = "application/pdf"),
    list(url = "https://data.gov.au/data/dataset/19432f89-dc3a-4ef3-b943-5326ef1dbecc/resource/9a8f6baa-f790-49a0-84b1-3cb39a6a1b88/download/fact-sheet-open-g-naf-use-restriction.pdf",
         title = "Open G-NAF use restriction (fact sheet)", type = "application/pdf"))))
lic_key <- function(licence) {
  if (grepl("^Open G-NAF", licence)) "G-NAF" else if (grepl("^CC BY 4\\.0", licence)) "CC-BY-4.0"
  else if (grepl("^CC BY 3\\.0 AU", licence)) "CC-BY-3.0-AU" else "NT-CC-BY"
}
spdx <- function(licence) LICENCES[[lic_key(licence)]]$spdx
CUSTODIANS <- list(
  cadastre = c(VIC = "State of Victoria (Department of Transport and Planning)", NSW = "State of New South Wales (Spatial Services, Department of Customer Service)",
               QLD = "State of Queensland", TAS = "State of Tasmania (Land Tasmania, theLIST)", ACT = "Australian Capital Territory"),
  roads = c(VIC = "State of Victoria (Department of Transport and Planning)", NSW = "State of New South Wales (Spatial Services, Department of Customer Service)",
            QLD = "State of Queensland", SA = "Government of South Australia (Department for Infrastructure and Transport)",
            WA = "Main Roads Western Australia", TAS = "State of Tasmania (Land Tasmania, theLIST)", ACT = "Australian Capital Territory",
            NT = "Northern Territory Government (Department of Logistics and Infrastructure)"),
  addresses = setNames(rep("Geoscape Australia (G-NAF), licensed by the Commonwealth of Australia", 9), c("ACT", "NSW", "NT", "OT", "QLD", "SA", "TAS", "VIC", "WA")),
  zones = c(VIC = "State of Victoria (Department of Transport and Planning)", NSW = "State of New South Wales (Department of Planning, Housing and Infrastructure)",
            ACT = "Australian Capital Territory", TAS = "State of Tasmania (theLIST)",
            SA = "Government of South Australia (Department for Housing and Urban Development)",
            ## Queensland has no statewide zoning: one file per council, keyed by its id
            brisbane = "Brisbane City Council", goldcoast = "City of Gold Coast", moretonbay = "City of Moreton Bay",
            logan = "Logan City Council", sunshinecoast = "Sunshine Coast Council", townsville = "Townsville City Council",
            bundaberg = "Bundaberg Regional Council", rockhampton = "Rockhampton Regional Council"))
AB <- "Geoscape Australia (Administrative Boundaries), licensed by the Commonwealth of Australia"
CUSTODIANS$localities <- setNames(rep(AB, 9), c("ACT", "NSW", "NT", "OT", "QLD", "SA", "TAS", "VIC", "WA"))
CUSTODIANS$lgas <- setNames(rep(AB, 8), c("NSW", "NT", "OT", "QLD", "SA", "TAS", "VIC", "WA"))
CAPAD <- "Commonwealth of Australia (Department of Climate Change, Energy, the Environment and Water), CAPAD, from the state and territory agencies"
CUSTODIANS$protected <- setNames(rep(CAPAD, 11), c("ACT", "COM", "EXT", "JBT", "NSW", "NT", "QLD", "SA", "TAS", "VIC", "WA"))
ABS <- "Commonwealth of Australia (Australian Bureau of Statistics), ASGS Edition 4"
ASGS_LEVELS <- c("meshblocks", "sa1", "sa2", "sa3", "sa4", "gccsa")
for (d in ASGS_LEVELS) CUSTODIANS[[d]] <- setNames(rep(ABS, 9), c("ACT", "NSW", "NT", "OT", "QLD", "SA", "TAS", "VIC", "WA"))
## a file's custodian: the state's, or for a file covering part of a state (its 'area') that part's
custodian <- function(it) { x <- CUSTODIANS[[it$dataset]]; if (!is.null(it$area) && it$id %in% names(x)) x[[it$id]] else x[[it$state]] }
## a file's label in lists: the state, or the state and its area
label_of <- function(it) if (is.null(it$area)) it$state else sprintf("%s (%s)", it$state, it$area)
## the class crosswalk asset, per dataset
CROSSWALK_TITLE <- c(roads = "Road class crosswalk: each state's class to banksia's common class",
                     zones = "Zone group crosswalk: each state's zone to banksia's common group")

## ---- inputs --------------------------------------------------------------------------------
cat_json <- fromJSON("site/catalog.json", simplifyVector = FALSE)
sums <- read.csv(Sys.getenv("CHECKSUMS", "manifest/checksums.csv"), colClasses = "character")
sha <- setNames(sums$sha256, sums$path); size <- setNames(as.numeric(sums$bytes), sums$path)
items <- cat_json$items
nosum <- vapply(items, function(it) is.na(sha[it$path]), TRUE)
if (any(nosum)) stop(sum(nosum), " files have no checksum; run R/checksums.R first")
## tiles (R/pmtiles.R): linked only once live in the store
pmt <- if (file.exists("manifest/pmtiles.json")) fromJSON("manifest/pmtiles.json", simplifyVector = FALSE) else list()
is_live <- function(u) Sys.getenv("PMTILES_ASSUME_LIVE") == "1" ||
  identical(suppressWarnings(system2("curl", c("-sfI", "-o", "/dev/null", "-w", "%{http_code}", shQuote(u)), stdout = TRUE)), "200")
pmt <- Filter(function(t) is_live(paste0(ASSET_BASE, "/", t$path)), pmt)
message(length(pmt), " tilesets live")

## ---- helpers ------------------------------------------------------------------------------
num <- function(x) as.numeric(unlist(x))
write_json_file <- function(x, f) {
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  writeLines(toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA), f)
}
link <- function(rel, href, type, title = NULL) { l <- list(rel = rel, href = href, type = type); if (!is.null(title)) l$title <- title; l }
links <- function(...) unname(c(...))
fmt_int <- function(n) format(n, big.mark = ",", scientific = FALSE, trim = TRUE)
fmt_bytes <- function(b) { u <- c("B", "KB", "MB", "GB"); i <- max(1, min(4, floor(log(max(b, 1), 1000)) + 1)); sprintf(if (i == 1) "%.0f %s" else "%.1f %s", b / 1000^(i - 1), u[i]) }
digest_sha256 <- function(f) sub(" .*", "", system(sprintf("sha256sum %s", shQuote(f)), intern = TRUE))
site_link <- function(path) paste0(SITE, "#", URLencode(path, reserved = TRUE))
bbox_poly <- function(b) list(type = "Polygon", coordinates = list(list(c(b[1], b[2]), c(b[3], b[2]), c(b[3], b[4]), c(b[1], b[4]), c(b[1], b[2]))))
file_asset <- function(path, type, title, roles) list(href = paste0(ASSET_BASE, "/", path), type = type, title = title, roles = I(roles),
                                                      `file:size` = size[[path]], `file:checksum` = paste0("1220", sha[[path]]))
local_asset <- function(f, href, type, title, roles) list(href = href, type = type, title = title, roles = I(roles),
                                                          `file:size` = file.size(f), `file:checksum` = paste0("1220", digest_sha256(f)))
licence_links <- function(key) lapply(LICENCES[[key]]$links, function(l) link("license", l$url, l$type %||% "text/html", l$title))
tiles_of <- function(it) pmt[[paste0(it$dataset, "/", it$state)]]
tiles_asset <- function(t, title) list(href = paste0(ASSET_BASE, "/", t$path), type = "application/vnd.pmtiles",
  title = sprintf("%s (vector tiles, layers %s)", title, paste(unlist(t$layers), collapse = ", ")), roles = I("visual"),
  `file:size` = t$bytes, `file:checksum` = paste0("1220", t$sha256))
tiles_link <- function(t, title) c(link("pmtiles", paste0(ASSET_BASE, "/", t$path), "application/vnd.pmtiles", paste(title, "(vector tiles)")),
                                   list(`pmtiles:layers` = I(unlist(t$layers))))

data_asset <- function(it) {
  cols <- lapply(it$columns, function(c) list(name = c[[1]], type = c[[2]]))
  cols <- c(cols, list(list(name = "geometry", type = "binary", description = "WKB, GDA2020 (EPSG:7844)"),
                       list(name = "geometry_bbox", type = "struct<xmin: float, ymin: float, xmax: float, ymax: float>",
                            description = "bbox covering column: filter on it to read only the row groups needed")))
  c(file_asset(it$path, "application/vnd.apache.parquet", paste0(basename(it$path), " (GeoParquet)"), "data"),
    list(`proj:code` = it$crs, `proj:bbox` = num(it$bbox), `table:row_count` = it$rows, `table:columns` = cols,
         `table:primary_geometry` = "geometry"))
}
how_crs <- function(s) {
  ## the 7-parameter conformal transformation alone: a source beyond the grid or offshore
  if (!is.null(s$ct) && !is.na(s$ct) && grepl("::8048$", s$ct))
    sprintf("moved from %s to GDA2020 by EPSG:8048 (the conformal-only 7-parameter transformation), named explicitly: offshore or beyond the ICSM grid", s$request_crs)
  ## a 'ct' without the grid only unprojects (Web Mercator holding GDA2020 coordinates)
  else if (!is.null(s$ct) && !is.na(s$ct) && !grepl("hgridshift|8447", s$ct))
    sprintf("held by the custodian in %s with GDA2020 coordinates (checked against the GDA2020 cadastre), so only unprojected", s$request_crs)
  else if (!is.null(s$ct) && !is.na(s$ct) && grepl("webmerc", s$ct))
    sprintf("held by the custodian in %s with GDA94 coordinates (checked against the GDA2020 cadastre), so unprojected and moved to GDA2020 by the ICSM conformal + distortion grid (EPSG:8447's)", s$request_crs)
  else if (!is.null(s$ct) && !is.na(s$ct)) paste0(sprintf("moved from %s to GDA2020 by EPSG:8447 (the ICSM conformal + distortion grid), named explicitly", s$request_crs),
    if (!is.null(s$ct2) && !is.na(s$ct2)) sprintf("; beyond the grid (%s) by EPSG:%s", s$ct2_where, sub(".*::", "", s$ct2)) else "")
  else if (identical(s$native_crs, s$request_crs)) sprintf("served in %s (GDA2020)", s$request_crs)
  else sprintf("stored by the custodian in %s; its service's %s output was checked against EPSG:8447", s$native_crs, s$request_crs)
}

## ---- items: one per file (a state's, or part of a state's) ------------------------------------------
make_item <- function(it, ds_title) {
  s <- it$source; iid <- it$stac_id %||% paste0(it$dataset, "-", tolower(it$state)); b <- round(num(it$bbox), 6)
  lic <- spdx(s$licence)
  assets <- list(data = data_asset(it))
  thumb <- file.path(THUMBS, paste0(iid, ".png"))
  if (file.exists(thumb)) assets$thumbnail <- local_asset(thumb, "./thumbnail.png", "image/png", paste(it$title, "(preview)"), "thumbnail")
  t <- tiles_of(it)
  ## a state's tiles cover all its files: for a file covering part of a state, they are the state's
  t_title <- if (is.null(it$area)) it$title else sprintf("%s: %s (every file)", ds_title, it$state_name)
  if (!is.null(t)) assets$tiles <- tiles_asset(t, t_title)
  desc <- gsub("\\s+", " ", paste(sprintf("%s: %s %s, harvested %s from %s (%s, the service's own count; no repeated `%s`).",
    it$title, fmt_int(it$rows), DS_NOUN[[it$dataset]], substr(s$harvested, 1, 10), s$url,
    if (identical(s$service_count, s$rows)) "matching" else sprintf("service count %s", fmt_int(s$service_count)), s$key),
    sprintf("Custodian's own fields; GDA2020 geographic (EPSG:7844), %s.", how_crs(s)),
    sprintf("Licence: %s.", s$licence)))
  list(id = iid, it = it, thumb = if (file.exists(thumb)) thumb, json = list(
    type = "Feature", stac_version = STAC_VERSION,
    stac_extensions = I(unname(EXT[c("portolan", "file", "proj", "table", if (!is.null(t)) "wml")])),
    id = iid, geometry = bbox_poly(b), bbox = b,
    properties = list(title = it$title, description = desc, datetime = s$harvested, updated = s$harvested,
                      license = lic, `table:primary_geometry` = "geometry"),
    links = links(list(link("root", "../../catalog.json", "application/json", ROOT_TITLE),
                       link("parent", "../collection.json", "application/json", ds_title),
                       link("collection", "../collection.json", "application/json", ds_title),
                       link("via", s$url, "text/html", sprintf("Source: %s (%s)", custodian(it), s$route)),
                       link("alternate", site_link(it$path), "text/html", "Listing with read-in-place examples")),
                  licence_links(lic_key(s$licence)),
                  if (!is.null(t)) list(tiles_link(t, t_title))),
    assets = assets, collection = it$dataset))
}
DS_NOUN <- setNames(lapply(cat_json$datasets, `[[`, "noun"), vapply(cat_json$datasets, `[[`, "", "id"))

## ---- one collection per dataset ----------------------------------------------------------------
make_collection <- function(d) {
  its <- Filter(function(it) it$dataset == d$id, items)
  its <- its[order(vapply(its, `[[`, "", "state"), vapply(its, function(it) it$area %||% "", ""))]
  item_objs <- lapply(its, make_item, ds_title = d$title)
  lkeys <- unique(vapply(its, function(it) lic_key(it$source$licence), ""))
  lics <- unique(vapply(lkeys, function(k) LICENCES[[k]]$spdx, ""))
  harvested <- vapply(its, function(it) it$source$harvested, "")
  states <- unique(vapply(its, `[[`, "", "state")); labels <- vapply(its, label_of, "")
  custs <- vapply(its, custodian, ""); first <- !duplicated(custs)
  providers <- c(Map(function(it, cu, lb) list(name = cu, roles = I(c("producer", "licensor")), url = it$source$url,
                                               description = sprintf("Custodian of the %s data (%s).", lb, it$source$licence)),
                     its[first], custs[first], labels[first]),
                 list(list(name = "banksia", roles = I("processor"), url = "https://github.com/mdsumner/banksia",
                           description = "Harvested each source by key from its public service or file into GeoParquet, GDA2020; wrote the core views."),
                      list(name = "Source Cooperative", roles = I("host"), url = "https://source.coop/mdsumner/banksia")))
  assets <- list()
  view <- sub(paste0("^", ASSET_BASE, "/"), "", d$view)
  assets$core_view <- file_asset(view, "application/sql", sprintf("DuckDB view: the same core columns for every state (%s)", basename(view)), "metadata")
  if (!is.null(d$classes)) { cl <- sub(paste0("^", ASSET_BASE, "/"), "", d$classes)
    assets$class_crosswalk <- file_asset(cl, "text/csv", CROSSWALK_TITLE[[d$id]], "metadata") }
  if (!is.null(d$links)) { lk <- sub(paste0("^", ASSET_BASE, "/"), "", d$links)
    assets$lga_locality <- file_asset(lk, "text/csv",
      "LGA-locality links: each LGA's localities (STATE, LG_LOC_PID, DT_CREATE, LGA_PID, LOC_PID); a locality can be in more than one LGA", "metadata") }
  if (!is.null(d$parcel_link)) { pl <- sub(paste0("^", ASSET_BASE, "/"), "", d$parcel_link)
    assets$parcel_link <- file_asset(pl, "application/sql",
      "DuckDB macro and views linking each address to its land parcels (cadastre) by G-NAF's LEGAL_PARCEL_ID", "metadata") }
  thumb <- file.path(THUMBS, paste0(d$id, ".png"))
  if (file.exists(thumb)) assets$thumbnail <- local_asset(thumb, "./thumbnail.png", "image/png", paste(d$title, "(preview)"), "thumbnail")
  tiles <- Filter(Negate(is.null), lapply(its, tiles_of)); tiles <- tiles[!duplicated(vapply(tiles, `[[`, "", "path"))]
  style_src <- file.path("stac-styles", paste0(d$id, ".json"))
  has_style <- length(tiles) && file.exists(style_src)
  if (has_style) {
    for (k in seq_along(tiles)) assets[[paste0("tiles-", tolower(tiles[[k]]$state))]] <- tiles_asset(tiles[[k]], paste(d$title, tiles[[k]]$state))
    st <- fromJSON(style_src, simplifyVector = FALSE)
    assets[["style-default"]] <- local_asset(style_src, "./styles/default.json", "application/vnd.mapbox.style+json", st$name, c("style", "default"))
  }
  desc <- gsub("\\s+", " ", paste(d$description,
    sprintf("%s %s in %d files (%s): one item per file, each with its own columns.", fmt_int(d$rows), d$noun, length(its), paste(labels, collapse = ", ")),
    sprintf("The `core_view` asset is a DuckDB view giving every state the same columns%s.", if (!is.null(d$classes)) sprintf(", with a common %s from the `class_crosswalk` asset", if (d$id == "zones") "zone group" else "road class") else ""),
    if (!is.null(d$parcel_link)) "The `parcel_link` asset links each address to its land parcels in the cadastre collection, computed in place." else "",
    sprintf("Licences: %s; attribute each %s (see the README).", paste(unique(vapply(its, function(it) it$source$licence, "")), collapse = "; "),
            if (d$id == "addresses") "use as G-NAF's licence asks" else "custodian")))
  col <- list(type = "Collection", stac_version = STAC_VERSION,
              stac_extensions = I(unname(EXT[c("portolan", "file", if (has_style) "wml")])),
              id = d$id, title = d$title, description = desc,
              keywords = I(unique(c("Australia", d$id, d$noun, "GDA2020", "GeoParquet", states, unlist(lapply(its, `[[`, "area"))))),
              license = if (length(lics) == 1) lics else "other", providers = providers,
              extent = list(spatial = list(bbox = list(round(num(d$bbox), 6))),
                            temporal = list(interval = list(list(min(harvested), max(harvested))))),
              updated = max(harvested),
              links = links(
                list(link("root", "../catalog.json", "application/json", ROOT_TITLE),
                     link("parent", "../catalog.json", "application/json", ROOT_TITLE),
                     link("describedby", "./README.md", "text/markdown", paste(d$title, "documentation")),
                     link("agents", "./AGENTS.md", "text/markdown", "Guidance for agents")),
                unlist(lapply(lkeys, licence_links), recursive = FALSE),
                lapply(its, function(it) link("via", it$source$url, "text/html", sprintf("Source, %s: %s", label_of(it), custodian(it)))),
                list(link("alternate", paste0(SITE, "?d=", d$id), "text/html", "Listing with read-in-place examples (DuckDB, GDAL, R, Python, QGIS)")),
                lapply(item_objs, function(o) link("item", sprintf("./%s/%s.json", o$id, o$id), "application/geo+json", o$json$properties$title)),
                if (has_style) lapply(tiles, function(t) tiles_link(t, paste(d$title, t$state)))),
              assets = assets)
  list(collection = col, d = d, its = its, items = item_objs, thumb = if (file.exists(thumb)) thumb, style = if (has_style) style_src)
}

agents_for <- function(cl) {
  d <- cl$d
  c(sprintf("# Agents: %s (`%s`)", d$title, d$id), "",
    "General guidance for this catalogue: [AGENTS.md](../AGENTS.md).", "",
    "- One item per file (`links` with rel `item`): a state's, or a Queensland council's for zones; each item's `data` asset is one GeoParquet with the custodian's own fields.",
    "- Each data asset gives `file:size`, `file:checksum` (sha2-256 multihash), `proj:code` (EPSG:7844), `proj:bbox`,",
    "  `table:row_count` and `table:columns`: plan a query without opening the file.",
    "- Filter on the `geometry_bbox` column to read only the row groups you need; never download a whole state to answer a local question.",
    sprintf("- All states at once: `%s` (hive-partitioned; the files' columns differ by custodian).", d$glob),
    sprintf("- The same columns for every state: the `core_view` asset (%s), a DuckDB view; set `dest` to the dataset folder first%s.",
            d$view, if (!is.null(d$classes)) " and `classes` to the `class_crosswalk` asset" else ""),
    if (d$id == "roads") "- `class` in the core view is banksia's crosswalk, not a custodian's; VIC is classed only for its codes 0-2." else "",
    if (d$id == "cadastre") "- WA, SA and NT do not publish their cadastre under an open licence: they are not here." else "",
    if (d$id == "addresses") paste("- G-NAF is one national product (Geoscape Australia), not the states': every file has the same columns,",
                                   "G-NAF's own ADDRESS_VIEW. OT is its Other Territories (Jervis Bay, Christmas and Cocos Islands).") else "",
    if (d$id == "addresses") paste("- Addresses to statistical areas: `MB_CODE_2026` (`mb_code` in the core view) is the address's ABS 2026 mesh block",
                                   "as G-NAF allocates it, from G-NAF's own tables; join it to the meshblocks dataset's `MB_CODE_2026`, whose row has",
                                   "every larger area's code. `MB_MATCH_CODE` 1-3 is a confident allocation, 4-5 a street or locality level guess.") else "",
    if (d$id == "addresses") sprintf("- Addresses to parcels: the `parcel_link` asset (%s); set `addresses` and `cadastre` to the two dataset folders, then `address_parcel('<STATE>')` (a table macro reading only that state's files) or the view `address_parcel_all`.", d$parcel_link) else "",
    if (d$id == "addresses") "- Licence: CC BY 4.0 with one restriction: no compiling addresses for sending mail unless each is verified from another source. Pass it on." else "",
    if (d$id %in% c("localities", "lgas")) paste("- One national product (Geoscape's Administrative Boundaries, quarterly with G-NAF), not the states':",
                                                 "every file has the same columns. Rows are polygons; an id with islands repeats.") else "",
    if (d$id == "localities") "- `LOC_PID` (`locality_id` in the core view) is G-NAF's `LOCALITY_PID`: join addresses to localities on it, no geometry needed." else "",
    if (d$id == "lgas") "- The `lga_locality` asset links LGAs to localities (many to many). For an address's LGA, test its point against the LGA polygons." else "",
    if (d$id %in% c("localities", "lgas")) "- Licence: CC BY 4.0; Geoscape's terms also ask that the data be used consistently with the Australian Privacy Principles." else "",
    if (d$id == "protected") paste("- One national product (CAPAD, the Commonwealth's compilation of the state and territory agencies' protected areas,",
                                   "every two years), not harvested from each state: every file has the same columns. Files are by CAPAD's STATE:",
                                   "the states and territories, COM (Commonwealth marine parks), EXT (external territories, Antarctic areas",
                                   "among them) and JBT (Jervis Bay).") else "",
    if (d$id == "protected") paste("- Protected areas overlap and rows are parts: a point can be in several rows. For areas without double",
                                   "counting use OVERLAP = '1' (`overlap = 1`), with NRS_PA IN ('Y', 'I') for land or NRS_MPA IN ('Y', 'I') for sea.",
                                   "PA_ID is the protected area; PA_PID repeats where a part is split by overlap; OBJECTID is the row.") else "",
    if (d$id == "protected") paste("- Not every private agreement is here: NSW's conservation, biodiversity stewardship, registered property and",
                                   "NCT agreements and Victoria's covenants are counted in DCCEEW's statistics but their boundaries are not published.") else "",
    if (d$id %in% ASGS_LEVELS) paste("- One national product (the ABS's Australian Statistical Geography Standard, Edition 4, 2026: fixed until",
                                     "2031 but for the ABS's corrections), not the states': every file has the same columns, the ABS's. The levels nest:",
                                     "mesh blocks, SA1, SA2, SA3, SA4, GCCSA (datasets meshblocks, sa1, sa2, sa3, sa4, gccsa), each made of whole areas of",
                                     "the level below; every row carries the codes and names of the levels above it, so aggregate by code, no geometry needed.") else "",
    if (d$id %in% ASGS_LEVELS) paste("- Each state's file also holds areas without geometry (No usual address, Migratory - Offshore - Shipping):",
                                     "codes the Census tables use. Keep `geometry IS NOT NULL` for a map; keep them for a join to Census tables.",
                                     "OT is the Other Territories (Jervis Bay, Christmas, Cocos (Keeling) and Norfolk Islands).") else "",
    if (d$id %in% ASGS_LEVELS) sprintf(paste("- The core view reads its own variable (`%s`) before `dest`: to use several levels in one session (a point's",
                                             "mesh block, then its SA2's row), set each level's variable to its dataset folder. To place a point, test it",
                                             "against the mesh blocks: their row has every level's code. Addresses need no test: the addresses dataset",
                                             "carries each address's 2026 mesh block code (G-NAF's)."), d$id) else "",
    if (d$id == "zones") paste("- `zone_group` in the core view is banksia's crosswalk, not a custodian's. Queensland has no statewide zoning: its files are",
                               sprintf("one per council (%s), and the rest of Queensland is not here. WA and NT (not openly licensed) are not here.", paste(unlist(d$areas), collapse = ", ")),
                               "A zone answers 'what zone is this place in' by location: an address point within a zone, or a parcel's interior point.") else "",
    "- Attribution is required: each item's description names its custodian and licence.")
}

## ---- build ------------------------------------------------------------------------------------
unlink(STAC_OUT, recursive = TRUE)
cls <- lapply(cat_json$datasets, make_collection)
for (cl in cls) {
  dd <- file.path(STAC_OUT, cl$d$id)
  write_json_file(cl$collection, file.path(dd, "collection.json"))
  file.copy(file.path("store/banksia", cl$d$id, "README.md"), file.path(dd, "README.md"), overwrite = TRUE)
  writeLines(Filter(nzchar, agents_for(cl)), file.path(dd, "AGENTS.md"))
  if (!is.null(cl$thumb)) invisible(file.copy(cl$thumb, file.path(dd, "thumbnail.png"), overwrite = TRUE))
  if (!is.null(cl$style)) { dir.create(file.path(dd, "styles"), showWarnings = FALSE); invisible(file.copy(cl$style, file.path(dd, "styles", "default.json"), overwrite = TRUE)) }
  for (o in cl$items) {
    write_json_file(o$json, file.path(dd, o$id, paste0(o$id, ".json")))
    if (!is.null(o$thumb)) invisible(file.copy(o$thumb, file.path(dd, o$id, "thumbnail.png"), overwrite = TRUE))
  }
}
root <- list(type = "Catalog", stac_version = STAC_VERSION, stac_extensions = I(EXT[["portolan"]]),
             id = "banksia", title = ROOT_TITLE,
             description = paste("Openly licensed spatial data from Australia's state and territory custodians, harvested from their public services",
                                 "into GeoParquet (GDA2020) on Source Cooperative and read in place over HTTPS or S3. Where the states publish the same",
                                 sprintf("kind of data it is one national dataset, one file per state: %s.",
                                         paste(vapply(cls, function(cl) sprintf("%s (%s %s)", tolower(cl$d$title), fmt_int(cl$d$rows), cl$d$noun), ""), collapse = " and "))),
             links = links(list(link("root", "./catalog.json", "application/json", ROOT_TITLE),
                                link("describedby", "./README.md", "text/markdown", "About this catalogue"),
                                link("agents", "./AGENTS.md", "text/markdown", "Guidance for agents"),
                                link("canonical", paste0(STAC_BASE, "/catalog.json"), "application/json", "This catalogue in the store (the published copy)"),
                                link("alternate", "./collections.parquet", "application/vnd.apache.parquet",
                                     "Every asset of every collection and item as one GeoParquet table (R/stac_index.R)"),
                                link("alternate", SITE, "text/html", "Listing with read-in-place examples")),
                           lapply(cls, function(cl) link("child", sprintf("./%s/collection.json", cl$d$id), "application/json", cl$d$title))),
             updated = cat_json$generated)
write_json_file(root, file.path(STAC_OUT, "catalog.json"))
invisible(file.copy(c("store/stac/README.md", "store/stac/AGENTS.md"), STAC_OUT, overwrite = TRUE))
paths <- setNames(lapply(cls, function(cl) paste0(cl$d$id, "/collection.json")), vapply(cls, function(cl) cl$d$id, ""))
writeLines(toJSON(paths, auto_unbox = TRUE), Sys.getenv("STAC_PATHS", file.path(dirname(STAC_OUT), "stac-paths.json")))
message("wrote ", STAC_OUT, ": ", length(cls), " collections, ", sum(lengths(lapply(cls, `[[`, "items"))), " items")
