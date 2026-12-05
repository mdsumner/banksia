# banksia

Australian open spatial data, cloud-native. Openly licensed data from the
state and territory custodians, harvested straight from their public
services, and joined into national datasets where the states publish the
same kind of thing. Datasets are added one at a time as candidates are
identified.

Published on Source Cooperative as
[`mdsumner/banksia`](https://source.coop/mdsumner/banksia) (Australian Open
Spatial Data); the store's READMEs are in `store/banksia/` (the collection,
then one per dataset).

Datasets so far:

- **cadastre**: every openly licensed Australian land-parcel cadastre (VIC,
  NSW, QLD, ACT, TAS; 12.0M parcels), core view `core_schema.sql`.
- **roads**: the open road networks of VIC, NSW, QLD, SA, WA, TAS and ACT,
  and the NT Government's own roads (4.19M segments), core view `roads_core.sql` with a common class from the
  crosswalk `roads_class.csv`; survey and per-source notes in
  [docs/roads.md](docs/roads.md), the store README in
  `store/banksia/roads/README.md`.
- **addresses**: G-NAF, Geoscape's national address file (every state and
  territory; 16.0M addresses), core view `addresses_core.sql`, linked to the
  cadastre by `address_parcel.sql` and to the statistical areas by G-NAF's own
  2026 mesh block code; store README `store/banksia/addresses/README.md`.
- **zones**: the open statewide planning zones of VIC, NSW, ACT, TAS and SA,
  and those of eight Queensland councils (Queensland has no statewide zoning;
  one file per council), 515k zone polygons, core view `zones_core.sql` with a common zone group
  from the crosswalk `zones_class.csv`; survey in [docs/zones.md](docs/zones.md),
  store README `store/banksia/zones/README.md`.
- **localities** and **lgas**: suburbs and towns (15,669) and local government
  areas (564), from Geoscape's Administrative Boundaries (national, quarterly
  with G-NAF; `R/ab_download.R` copies the two themes out of the release),
  core views `localities_core.sql` and `lgas_core.sql`; a locality's id is
  G-NAF's `LOCALITY_PID`, and `lga_locality.csv` links LGAs to localities.
- **protected**: Australia's protected areas on land and at sea (11,567 areas,
  19,829 polygons) from CAPAD 2024, the Commonwealth's compilation of the state
  and territory agencies' (national, every two years; `R/capad_download.R`
  fetches the release's geodatabase), one file per CAPAD state including COM
  (Commonwealth waters) and EXT (external territories), core view
  `protected_core.sql`; store README `store/banksia/protected/README.md`.
- **meshblocks**, **sa1**, **sa2**, **sa3**, **sa4**, **gccsa**: the ABS's
  statistical areas, the Australian Statistical Geography Standard (ASGS)
  Edition 4 (2026) main structure, one dataset per level (374,916 mesh blocks
  up to 34 GCCSAs; `R/asgs_download.R` fetches the ABS's GeoPackage), one file
  per state, each with a core view (`meshblocks_core.sql`, `sa1_core.sql`, ...);
  store READMEs `store/banksia/<level>/README.md`.

All are GeoParquet (GDA2020, EPSG:7844), one bbox-sorted file per state.
The rest of this README is about the cadastre, the first; the harvester,
routes and CRS rules are shared.

Built on the approach of [hypertidy/thelist-opendata](https://github.com/hypertidy/thelist-opendata):
GDAL reads directly from the public source, nothing is unpacked or staged by hand.

## Coverage

| State | Parcels | Route | Licence |
|---|---|---|---|
| VIC | 4,314,247 | GeoServer WFS, keyset-paged on `parcel_pfi` | CC BY 4.0 |
| QLD | 3,755,358 | ArcGIS REST (QSCF cadastral parcels), keyset-paged on `objectid` | CC BY 4.0 |
| NSW | 3,358,006 | ArcGIS REST (Lot layer), keyset-paged on `objectid` | CC BY 4.0 |
| TAS | 433,845 | thelist-opendata's statewide parcels (GeoParquet, read in place) | CC BY 3.0 AU |
| ACT | 139,923 | ArcGIS Online (current blocks), keyset-paged on `OBJECTID` | CC BY 4.0 |

12,001,379 parcels, harvested 2026-11-30. Every file has exactly the
service's own count at the start of its harvest, with no repeated keys;
`manifest/harvest.csv` has the numbers. WA, SA and NT publish their cadastre
without an open licence and are not harvested; see
[docs/cadastre.md](docs/cadastre.md) for what exists there and for every
endpoint, field list and quirk found along the way.

## Layout

    sources.csv          one row per source: route, endpoint, layer, filter, page size,
                         key, workers, stored and requested CRS, explicit transformation, licence;
                         'area' names the part of a state a source covers (a Queensland council)
    R/harvest.R          sources.csv -> out/<dataset>/state=XX/<id>.parquet (native fields kept)
    R/gnaf_download.R    the current G-NAF release into raw/gnaf/ (make gnaf), for the addresses
    R/ab_download.R      localities and LGAs from the current Administrative Boundaries into raw/ab/ (make ab)
    R/capad_download.R   the current CAPAD geodatabase (protected areas) into raw/capad/ (make capad)
    R/asgs_download.R    the ABS's ASGS main structure GeoPackage (statistical areas) into raw/asgs/ (make asgs)
    R/verify_store.R     checks the published files from the public side
    R/checksums.R        manifest/checksums.csv: sha256 of every file in the store
    R/catalog.R          site/catalog.json: the store's files, footers and provenance
    R/thumbnails.R       stac-thumbs/: a PNG per dataset and per state file
    R/pmtiles.R          out/pmtiles/: map tiles per state file; stac-styles/: a MapLibre style per dataset
    R/stac.R             site/stac/: the STAC catalogue (Portolan profile); R/stac_index.R its flat index
    site/                the listing site (GitHub Pages): index.html, app.js, catalog.json, stac/
    core_schema.sql      DuckDB view cadastre_core over all states
    roads_core.sql       DuckDB view roads_core over all states; roads_class.csv its class crosswalk
    addresses_core.sql   DuckDB view addresses_core over all states (a one-line address label)
    address_parcel.sql   DuckDB macro address_parcel(state) linking each address to its parcels (LEGAL_PARCEL_ID)
    zones_core.sql       DuckDB view zones_core over all states; zones_class.csv its zone group crosswalk
    localities_core.sql  DuckDB view localities_core; lgas_core.sql the same for the LGAs
    protected_core.sql   DuckDB view protected_core over all of CAPAD's states (governance, environment spelled out)
    meshblocks_core.sql  DuckDB view meshblocks_core; sa1_core.sql ... gccsa_core.sql the same for each ASGS level
    vrt/zones_tas.vrt    Tasmania's two planning zone layers (thelist-opendata) read as one
    manifest/harvest.csv one row per harvest: service count, rows, distinct keys, CRS handling
    docs/cadastre.md     cadastre survey of all eight jurisdictions (endpoints, counts, licences)
    docs/roads.md        roads survey of all eight jurisdictions
    docs/zones.md        planning zones survey of all eight jurisdictions (and Queensland's councils)
    store/banksia/       the store's READMEs: the collection, and one per dataset
    Makefile             harvest, publish, verify; checksums, catalog, thumbnails, pmtiles,
                         stac, check, publish-stac (make derived runs them in order)
    .github/workflows/   pages.yml (the listing site), refresh.yml (monthly, see below)

Output is hive-partitioned, one file per state, laid out as the store will be:

    out/cadastre/state=VIC/vic.parquet
    out/cadastre/state=QLD/qld.parquet
    out/cadastre/state=NSW/nsw.parquet
    out/cadastre/state=ACT/act.parquet
    out/cadastre/state=TAS/tas.parquet

Every file is GeoParquet 1.1 and keeps the custodian's own fields (with the
types the service declares), geometry as WKB MultiPolygon in a column named
`geometry` in EPSG:7844, curves linearised, rows sorted by bbox with a
`geometry_bbox` covering column.

## Running

Needs GDAL >= 3.11 (the `gdal` CLI) with the Parquet driver, and R with
jsonlite and duckdb. The `ghcr.io/hypertidy/gdal-r-python-extras` image has
them; run from the repo root:

    ID='^cadastre/(act|tas)$' Rscript R/harvest.R

    docker run --rm -it -u $(id -u):$(id -g) -e HOME=/tmp -e ID='^cadastre/(vic|qld)$' \
      -v "$PWD":/work -w /work ghcr.io/hypertidy/gdal-r-python-extras:latest Rscript R/harvest.R

The sources are on different servers, so they can run side by side (one
process per `ID`). On 2026-11-30: TAS 1 minute, ACT 3-5, QLD about 20 (2
workers), VIC about an hour, NSW about 1.5 hours (4 workers; 100 rows a page).

Environment variables:

| Variable | Meaning |
|---|---|
| `ID` | regex on `<dataset>/<id>` from `sources.csv`, e.g. `'^roads/'` or `'^cadastre/(act|tas)$'` (default: all) |
| `DEST` | output root, one folder per dataset; a local path or GDAL path such as `/vsis3/bucket/banksia` (default `out`) |
| `STAGE` | staging root for pages, batches and cursors (default `stage`) |
| `BATCH_ROWS` | rows per staged batch (default 100000) |
| `DRY=1` | print the first request or command of each source only |
| `OPEN_ONLY` | `1` (default) skips rows whose licence is not open |

A harvest is resumable: rerun the same command and each worker carries on
after its last finished batch (delete `stage/<dataset>/<id>` to start a source over).

Then query everything at once:

    duckdb -c "SET VARIABLE dest='out/cadastre'; .read core_schema.sql;
               SELECT state, count(*) FROM cadastre_core GROUP BY ALL"

## Listing, catalogue, thumbnails and tiles

After a harvest is published, everything else is derived from what is in the
store, in the order of thelist-opendata's
[CLOUDIFY.md](https://github.com/hypertidy/thelist-opendata/blob/main/CLOUDIFY.md),
each step redoing only what changed:

    make checksums catalog thumbnails pmtiles   # sha256s, site/catalog.json, PNGs, PMTiles
    make publish                                # the tiles go up before the catalogue links them
    make stac check publish-stac verify         # STAC, portolan check, into the store, verified

- **Listing site** (`site/`, GitHub Pages): one card per dataset, one row per
  state file with its columns, provenance and copy-ready examples (DuckDB,
  GDAL, R, Python, QGIS) using a 10 km window at the state's capital.
- **STAC** (`site/stac/`, also in the store at `stac/`): one collection per
  dataset, one item per state file. Not Portolan's partition extension: a
  partitioned collection must share one Parquet schema (rule PTL-DAT-014), and
  each state keeps its custodian's fields. The core view (and the roads class
  crosswalk) are collection assets. Validated with `portolan check` (portolan-cli).
- **Thumbnails**: parcels as a count of bbox centres per pixel (no geometry
  read), roads as their lines (controlledburn), in GDA2020 Albers (EPSG:9473)
  over Natural Earth's state outlines.
- **PMTiles**: one tileset per state file, from the core view (so every state
  has the same fields and one style draws all of them). Parcels from zoom 12;
  roads in two layers, the major classes from zoom 5 and every segment from
  zoom 10. Built in parallel (about 25 minutes for VIC parcels); a single
  national tileset would take hours.

`refresh.yml` harvests the two datasets as parallel jobs, then rebuilds all of
this and opens a PR. It runs on a 12-hour key from the Source Cooperative CLI,
which covers a run but not a month, so it is started by hand: `make dispatch`,
on a machine logged in with `source-coop login`, sets a fresh key as the
repository's secrets and starts the workflow, which checks the key before
harvesting. A monthly schedule waits for a longer-lived credential (an IAM
role). NT roads are refreshed by hand.

## CRS

Every file is GDA2020 geographic (EPSG:7844). `sources.csv` records what each
service stores (`native_crs`, from the layer's `sourceSpatialReference`) and
what banksia asks it for (`request_crs`). Within GDA2020 the step to 7844 is a
projection only. A datum change is never left to PROJ's default, which for
GDA94 to GDA2020 is the 7-parameter Helmert (EPSG:8048): the harvester refuses
a non-GDA2020 `request_crs` unless `ct` gives the operation.

- NSW stores GDA94 and its service returns GDA2020 by the ICSM conformal +
  distortion grid (EPSG:8447), checked to 0.0 mm at sampled points, so banksia
  asks for 7844.
- TAS (thelist-opendata, GDA94 / MGA55) is moved by an explicit PROJ pipeline
  through the same grid.
- QLD stores 7844 behind a 3857 map service: asking for 7844 returns the
  stored coordinates. VIC is native 7844; ACT is MGA2020 zone 55.
- Roads: NT's KMZ says WGS 84 but holds GDA94 (its vertices equal NT's stored
  coordinates to 1 mm), so it is read as 4283 and moved by EPSG:8447, given in
  `ct` as the EPSG URN. The other road sources are in
  [docs/roads.md](docs/roads.md).
- Planning zones: NSW's zoning service stores GDA94 and only relabels it when
  asked for 7844, so it is read as 4283 and moved by EPSG:8447 (Lord Howe
  Island, beyond the grid, by EPSG:8048, via `ct2_where`/`ct2`). Of the
  Queensland councils, Brisbane and Gold Coast store GDA94 (read as 4283,
  EPSG:8447); Moreton Bay and Sunshine Coast serve Web Mercator, read as stored
  and unprojected by `ct`, Sunshine Coast's through the grid as well: measured
  against the GDA2020 cadastre, its coordinates are GDA94 ones and Moreton
  Bay's GDA2020 ones.
- Protected areas: CAPAD is published in GDA94 (its geodatabase says so, and
  NSW, QLD and TAS reserve boundaries sit 1.4 m from the GDA2020 cadastre until
  moved). The state files are moved by EPSG:8447, Lord Howe and Macquarie
  Islands by EPSG:8048 (`ct2_where`); the COM (Commonwealth marine) and EXT
  (external territories) files by EPSG:8048 throughout (`ct` alone): offshore,
  coordinate-defined boundaries and islands beyond the grid, where ICSM's
  choice is the conformal transformation. The file route applies `where`
  (`STATE = 'NSW'`) to the one national layer.
- Statistical areas: the ABS publishes ASGS Edition 4 in GDA2020, read as is
  (split by `STATE_CODE_2026` with `where`). Mesh block edges follow the
  states' road centrelines and parcel boundaries: the median vertex lies 2 to
  4 cm from banksia's road centrelines in central Hobart, Melbourne, Sydney and
  Brisbane.

## Core schema

`cadastre_core` gives every state the same columns; the native fields stay in
the per-state files.

| Column | Meaning |
|---|---|
| `state` | jurisdiction code |
| `parcel_id` | custodian's stable parcel key, as text |
| `lot`, `plan` | lot number and plan label as the custodian writes them |
| `lotplan` | custodian's combined lot/plan string (Tas: title volume/folio) |
| `area_m2` | stated or surveyed area in square metres, NULL where none is published |
| `geometry` | GDA2020 MultiPolygon, WKB |

## Things learned per source

- **All ArcGIS sources** are keyset-paged on the object id, never by
  `resultOffset` (how GDAL's ESRIJSON driver pages): on NSW a 100-row page at
  offset 2,000,000 took 24 s against 0.36 s by keyset, which is why the
  October NSW harvest never finished. Keyset paging also cannot repeat or skip
  rows when the layer changes mid-harvest.
- **VIC** GeoServer refuses unsorted paging and errors on deep `startIndex`
  (millions), so the harvester keyset-pages on `parcel_pfi` (a string).
  GeoJSON pages type their own fields (a column null throughout a page comes
  out String), so the final step casts every field to the type the WFS
  declares. No stated area field.
- **QLD** QSCF layer 115 mixes base, strata, easement and volumetric parcels;
  filter on `is_base` / `parcel_state` as needed. Updated nightly. A page of
  4000 is about 4.6 MB on one line: the keys are matched by bytes, since R's
  character matching is quadratic on long UTF-8 lines (3.3 minutes a page).
- **NSW** 100 features per request (~33.6k requests). Easements, roads, rail
  and water are separate layers, not included.
- **ACT** the `_5_view` excludes retired blocks; areas are strings in the source.
- **TAS** from thelist-opendata's statewide file: the 276 parcels LIST clips at
  council boundaries rejoined, one row per `LIST_GUID` (the October harvest
  of the 29 council zips counted them per piece, 434,126 rows). `CID` is the
  parcel key, `PID` the property id, `lga` the source councils.

## Status and next steps

- [x] Survey all eight jurisdictions
- [x] Keyset paging for every service, one bbox-sorted file per state, harvest log
- [x] TAS from thelist-opendata's rejoined statewide parcels
- [x] Harvest all five (2026-11-30)
- [x] Area unit codes: NSW `Meters`, QLD `Square Meter`/`Hectare` (spelled out)
- [x] Publish to Source Cooperative (`mdsumner/banksia`), verify from the public side
- [x] Roads: seven open networks and NT's government-controlled roads (2026-11-30)
- [ ] VIC road classes 3 and up: Vicmap's TRROADCLASS table is a DataShare order (parked)
- [x] Checksums, listing site, STAC (Portolan; one item per state file), thumbnails,
      PMTiles: the thelist-opendata treatment (its CLOUDIFY.md)
- [x] Monthly refresh workflow (`refresh.yml`)
- [x] Refresh started by hand on a 12-hour key (`make dispatch`)
- [ ] A longer-lived credential (an IAM role), so the refresh can run on a schedule
- [x] GitHub Pages enabled for the repository (Settings > Pages > GitHub Actions)
- [x] Addresses: G-NAF November 2026, 16.0 million, linked to parcels by G-NAF's
      parcel identifier (`address_parcel.sql`; 97.7-99.6% of those with one)
- [x] Addresses to statistical areas: each address's 2026 mesh block, from G-NAF's
      own ADDRESS_MESH_BLOCK_2026 (2026-12-05)
- [x] Planning zones: VIC, NSW, ACT, TAS, SA statewide (2026-12-01), 146,776 zones,
      a common zone group (`zones_class.csv`)
- [x] QLD planning zones council by council (2026-12-01): Brisbane, Gold Coast,
      Moreton Bay, Logan, Sunshine Coast, Townsville, Bundaberg, Rockhampton,
      367,771 zones, one file per council (`area` in sources.csv)
- [ ] More Queensland councils: the smaller ones are not surveyed (docs/zones.md)
- [x] Localities and LGAs: Administrative Boundaries November 2026 (2026-12-01),
      15,787 locality and 2,210 LGA polygons, the LGA-locality links
- [ ] More of Administrative Boundaries: wards, electoral boundaries
- [x] Protected areas: CAPAD 2024 (2026-12-02), 19,829 polygons in 11 files,
      GDA94 moved by EPSG:8447 (EPSG:8048 offshore and beyond the grid)
- [x] Statistical areas: ASGS Edition 4 main structure (2026-12-04), six levels
      from mesh blocks (374,916) to GCCSAs, 54 files
- [ ] More of the ASGS: the Indigenous Structure; Remoteness Areas, Significant
      Urban Areas and Urban Centres and Localities when the ABS releases them

## Data licences and attribution

The code here is MIT licensed. The data it produces belongs to the custodians
and carries their licences; attribute them when you use or share it:

- VIC: (c) State of Victoria (Department of Transport and Planning), CC BY 4.0
- QLD: (c) State of Queensland (Department of Natural Resources and Mines,
  Manufacturing and Regional and Rural Development), CC BY 4.0
- NSW: (c) State of New South Wales (Spatial Services, a business unit of the
  Department of Customer Service NSW), CC BY 4.0
- ACT: (c) Australian Capital Territory, CC BY 4.0
- TAS: "LIST Parcels" from theLIST (c) State of Tasmania, CC BY 3.0 AU
- Localities and LGAs: incorporates or developed using Administrative
  Boundaries (c) Geoscape Australia licensed by the Commonwealth of Australia
  under CC BY 4.0
- Statistical areas: Australian Statistical Geography Standard (ASGS) Edition
  4, (c) Commonwealth of Australia (Australian Bureau of Statistics), CC BY 4.0
- Protected areas: Collaborative Australian Protected Areas Database (CAPAD)
  2024, (c) Commonwealth of Australia 2025 (Department of Climate Change,
  Energy, the Environment and Water), from the state and territory agencies,
  CC BY 4.0
- Addresses: incorporates or developed using G-NAF (c) Geoscape Australia
  licensed by the Commonwealth of Australia under the Open G-NAF End User
  Licence Agreement (CC BY 4.0 with a restriction: not to compile addresses for
  sending mail unless each is verified from another source)
- Planning zones: VIC Vicmap Planning (c) State of Victoria (DTP), CC BY 4.0;
  NSW (c) State of New South Wales (Department of Planning, Housing and
  Infrastructure), CC BY 4.0; ACT "Territory Plan Land Use Zones" from ACTmapi
  (c) Australian Capital Territory, CC BY 4.0; TAS theLIST (c) State of
  Tasmania, CC BY 3.0 AU; SA (c) Government of South Australia (Department for
  Housing and Urban Development), CC BY 4.0; QLD (c) each council: Brisbane City
  Council, City of Gold Coast, City of Moreton Bay, Townsville City Council,
  Bundaberg Regional Council and Rockhampton Regional Council, CC BY 4.0; Logan
  City Council and Sunshine Coast Council, CC BY 3.0 AU
