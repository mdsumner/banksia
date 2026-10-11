# banksia

Australian open cadastre. Every openly licensed Australian land-parcel cadastre, harvested straight from
the custodians' public endpoints into GeoParquet (GDA2020, EPSG:7844), one
partition per state, with a small shared core schema across all of them.

Built on the approach of [hypertidy/thelist-opendata](https://github.com/hypertidy/thelist-opendata):
GDAL reads directly from the public source, nothing is unpacked or staged by hand.

## Coverage

| State | Parcels | Route | Licence |
|---|---|---|---|
| VIC | 4,308,790 | GeoServer WFS, keyset-paged | CC BY 4.0 |
| QLD | 3,749,351 | ArcGIS REST (QSCF cadastral parcels) | CC BY 4.0 |
| NSW | ~3.35M | ArcGIS REST (Lot layer) | CC BY 4.0 |
| TAS | 434,126 | LIST open data zips, one per council | CC BY |
| ACT | 139,925 | ArcGIS Online (current blocks) | CC BY 4.0 |

Counts are from the harvest of 2026-10-11 (NSW from the live service, harvest in
progress). WA, SA and NT publish their cadastre without an open licence and are
not harvested; see [docs/sources.md](docs/sources.md) for what exists there and
for every endpoint, field list and quirk found along the way.

## Layout

    sources.csv       one row per source: route, endpoint, layer, filter, page size, sort key, licence
    R/harvest.R       sources.csv -> out/state=XX/*.parquet (native fields kept)
    core_schema.sql   DuckDB view cadastre_core over all states
    docs/sources.md   survey of all eight jurisdictions (endpoints, counts, licences)

Output is hive-partitioned:

    out/state=VIC/vic_000000.parquet ... vic_000861.parquet   (one per WFS page)
    out/state=QLD/qld.parquet
    out/state=NSW/nsw.parquet
    out/state=ACT/act.parquet
    out/state=TAS/tas_<council>.parquet                        (29 files)

Every file keeps the custodian's own fields, with geometry as WKB MultiPolygon
in a column named `geometry`, reprojected to EPSG:7844 and with curves
linearised.

## Running

Needs GDAL >= 3.9 with the Parquet driver, and R. The simplest route is the
`ghcr.io/hypertidy/gdal-r-python-extras` image, run from the repo root:

    docker run --rm -it -u $(id -u):$(id -g) -e HOME=/tmp -e ID='^(vic|qld)$' \
      -v "$PWD":/work -w /work ghcr.io/hypertidy/gdal-r-python-extras:latest Rscript R/harvest.R

Environment variables:

| Variable | Meaning |
|---|---|
| `ID` | regex on `sources.csv` id, e.g. `'^(act|tas)$'` (default: all) |
| `DEST` | output root, a local path or GDAL path such as `/vsis3/bucket/cadastre` (default `out`) |
| `DRY=1` | print the commands or first request only |
| `OPEN_ONLY` | `1` (default) skips rows whose licence is not open |
| `THELIST_MANIFEST` | path to thelist-opendata `manifest/layers.csv`, needed for Tas |

For Tas, mount a checkout of thelist-opendata and point at its manifest:

    -v ~/Git/thelist-opendata:/thelist-opendata:ro \
    -e THELIST_MANIFEST=/thelist-opendata/manifest/layers.csv

Then query everything at once:

    duckdb -c "SET VARIABLE dest='out'; .read core_schema.sql;
               SELECT state, count(*) FROM cadastre_core GROUP BY ALL"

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

- **VIC** GeoServer refuses unsorted paging and errors on deep `startIndex`
  (millions), so the harvester keyset-pages on `parcel_pfi` (a string), one
  parquet per page, with a resumable cursor in `cursor/`. Rerun to resume.
  No stated area field.
- **QLD** QSCF layer 115 mixes base, strata, easement and volumetric parcels;
  filter on `is_base` / `parcel_state` as needed. Updated nightly.
- **NSW** 100 features per request (~33.5k requests). Easements, roads, rail
  and water are separate layers, not included.
- **ACT** the `_5_view` excludes retired blocks; areas are strings in the source.
- **TAS** geometry from FileGDB; `CID` is used as the parcel key, `PID` is the
  property id.

## Status and next steps

- [x] Survey all eight jurisdictions
- [x] Harvest VIC, QLD, ACT, TAS
- [ ] Finish NSW
- [ ] Check area unit codes (NSW `planlotareaunits`, QLD `statedareaunit`)
- [ ] Duplicate check on QLD (`uniqueid`) since it uses offset paging
- [ ] Compact VIC pages into fewer files
- [ ] Publish to object storage with a catalogue and per-state refresh

## Data licences and attribution

The code here is MIT licensed. The data it produces belongs to the custodians
and carries their licences; attribute them when you use or share it:

- VIC: (c) State of Victoria (Department of Transport and Planning), CC BY 4.0
- QLD: (c) State of Queensland (Department of Natural Resources and Mines,
  Manufacturing and Regional and Rural Development), CC BY 4.0
- NSW: (c) State of New South Wales (Spatial Services, a business unit of the
  Department of Customer Service NSW), CC BY 4.0
- ACT: (c) Australian Capital Territory, CC BY 4.0
- TAS: (c) State of Tasmania (Land Tasmania, the LIST), Creative Commons
  Attribution; check the LIST open data terms for the current version
