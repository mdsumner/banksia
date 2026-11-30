# Land parcels (cadastre)

Part of [Australian Open Spatial Data (banksia)](../README.md).

Every openly licensed Australian land-parcel cadastre in one place: Victoria,
New South Wales, Queensland, the ACT and Tasmania, about 12 million parcels.
Each state is harvested from its custodian's public service into GeoParquet
in GDA2020 (EPSG:7844), one file per state, with the custodian's own fields.
A small shared core schema (a DuckDB view) gives every state the same columns.

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to the custodians and keeps their licences (below).

WA, SA and NT publish cadastre but not under an open licence, so they are not
included.

## What is here

    cadastre/state=<STATE>/<id>.parquet   one GeoParquet per state (hive-partitioned by state)
    cadastre/core_schema.sql              DuckDB view cadastre_core: the same columns for every state
    cadastre/README.md                    this file
    manifest/harvest.csv                  (at the top of the store) one row per harvest: when, from
                                          which service, the service's count, rows written, distinct
                                          parcel keys, CRS handling, file size

| State | File | Parcels | With an area | Source |
|---|---|---|---|---|
| VIC | `cadastre/state=VIC/vic.parquet` | 4,314,247 | none published | Vicmap Property parcels, DTP GeoServer WFS (`open-data-platform:v_parcel_mp`) |
| QLD | `cadastre/state=QLD/qld.parquet` | 3,755,358 | 3,752,689 | QSCF Land Parcel Property Framework, Cadastral parcels (layer 115) |
| NSW | `cadastre/state=NSW/nsw.parquet` | 3,358,006 | 731,002 | NSW Spatial Services, Land Parcel Property Theme, Lot layer |
| TAS | `cadastre/state=TAS/tas.parquet` | 433,845 | 433,845 | LIST Parcels, via the statewide file in [thelist-opendata](https://source.coop/mdsumner/thelist-opendata) |
| ACT | `cadastre/state=ACT/act.parquet` | 139,923 | 139,923 | ACTmapi, current blocks (`ACTGOV_BLOCK_5_view`) |

12,001,379 parcels, harvested 2026-11-30; each file has the service's own
count at the start of its harvest, with no repeated parcel keys. "With an
area" counts `area_m2` in the core view.

## Reading it

Every file is GeoParquet 1.1 with rows sorted by bounding box and a covering
bbox column (`geometry_bbox`), so a spatial filter reads only the row groups
it needs. Nothing has to be downloaded whole.

    https://data.source.coop/mdsumner/banksia/<path>                (HTTPS, CORS open, range requests)
    s3://us-west-2.opendata.source.coop/mdsumner/banksia/<path>     (anonymous S3)

DuckDB, parcels in a small box in central Melbourne:

    INSTALL httpfs; LOAD httpfs;
    SELECT parcel_spi, parcel_lot_number, parcel_plan_number
    FROM read_parquet('https://data.source.coop/mdsumner/banksia/cadastre/state=VIC/vic.parquet')
    WHERE geometry_bbox.xmin > 144.96 AND geometry_bbox.xmax < 144.97
      AND geometry_bbox.ymin > -37.82 AND geometry_bbox.ymax < -37.81;

DuckDB, all states at once (S3 lists the partitions):

    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SELECT state, count(*) FROM read_parquet(
      's3://us-west-2.opendata.source.coop/mdsumner/banksia/cadastre/*/*.parquet',
      hive_partitioning = true, union_by_name = true)
    GROUP BY ALL;

(`s3_url_style = 'path'` is needed because the dots in the bucket name break
virtual-host style TLS.)

The core view gives the same columns for every state (`state`, `parcel_id`,
`lot`, `plan`, `lotplan`, `area_m2`, `geometry`). Download
`cadastre/core_schema.sql` first; it reads the files in place:

    SET VARIABLE dest = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/cadastre';
    .read core_schema.sql
    SELECT state, count(*), count(area_m2) FROM cadastre_core GROUP BY ALL;

GDAL:

    gdal vector info /vsicurl/https://data.source.coop/mdsumner/banksia/cadastre/state=ACT/act.parquet
    gdal vector filter --bbox 149.12,-35.29,149.14,-35.27 \
      /vsicurl/https://data.source.coop/mdsumner/banksia/cadastre/state=ACT/act.parquet civic.gpkg

R:

    library(gdalraster)
    v <- new(GDALVector, "/vsicurl/https://data.source.coop/mdsumner/banksia/cadastre/state=ACT/act.parquet")
    v$setSpatialFilterRect(c(149.12, -35.29, 149.14, -35.27))
    civic <- v$fetch(-1)
    plot(wk::wkb(unclass(civic$geometry)))

Python:

    import geopandas
    geopandas.read_parquet(
        "https://data.source.coop/mdsumner/banksia/cadastre/state=ACT/act.parquet",
        bbox=(149.12, -35.29, 149.14, -35.27))

Set `AWS_NO_SIGN_REQUEST=YES` for anonymous S3 access with GDAL.

## What the harvest did and did not do

- Fields are the custodian's, with the names and types the service declares.
  Nothing was renamed, recoded or filtered beyond what is listed here.
- Every file is GDA2020 geographic (EPSG:7844). How each state got there:
  - VIC is served in 7844.
  - QLD stores 7844 behind a Web Mercator map service, and was asked for its
    stored coordinates.
  - NSW stores GDA94. Its service converts to GDA2020, and at sampled points
    that conversion matches the ICSM conformal + distortion grid (EPSG:8447)
    to the millimetre.
  - The ACT is MGA zone 55 on GDA2020, projected to 7844 (no datum change).
  - TAS is GDA94 / MGA zone 55, moved to GDA2020 here by the ICSM conformal +
    distortion grid (EPSG:8447), named explicitly rather than left to PROJ's
    default (the 7-parameter Helmert).
- Geometries are MultiPolygon, with any curves linearised.
- Each state's content is what its service publishes:
  - QLD layer 115 mixes base, strata, easement and volumetric parcels (see
    `parcel_state`, `is_base`).
  - VIC includes proposed parcels (`parcel_status`).
  - NSW is the Lot layer only; easements, roads, rail and water are separate
    layers there and not included.
  - The ACT has current blocks only.
- TAS is one row per parcel. LIST's per-council files clip 276 parcels at
  council boundaries; thelist-opendata's statewide file puts them back
  together, with an `lga` column naming the councils.
- Paging was by key (`objectid > last`, or `parcel_pfi > last` for VIC), never
  by offset. Each file's `manifest/harvest.csv` row compares the rows written
  with the service's own count at the start of the harvest, and counts
  distinct parcel keys.
- There is no object versioning here: a refresh overwrites in place. The
  harvest date of every file is in `manifest/harvest.csv`.

## Maps and catalogue

- Map tiles: `pmtiles/cadastre/state=<STATE>/<id>.pmtiles` at the top of the store,
  one per state file, with the core view's columns: layers `parcels` from zoom 12.
  At zoom 12 parcels smaller than about 5 m (stacked strata lots, mostly) drop
  out of the tiles; from zoom 13 they are complete.
  The STAC collection's style (`stac/cadastre/styles/default.json`) draws every
  state's tiles at once.
- STAC: `stac/cadastre/collection.json`, one item per state file with its columns,
  row count, size and sha256.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=cadastre

## Licences and attribution

Attribute the custodian of each state you use:

- VIC: © State of Victoria (Department of Transport and Planning), CC BY 4.0
- NSW: © State of New South Wales (Spatial Services, a business unit of the
  Department of Customer Service NSW), CC BY 4.0
- QLD: © State of Queensland (Department of Natural Resources and Mines,
  Manufacturing and Regional and Rural Development), CC BY 4.0
- ACT: © Australian Capital Territory, CC BY 4.0
- TAS: "LIST Parcels" from theLIST © State of Tasmania, CC BY 3.0 AU

No custodian endorses this collection or any use of it. A cadastre is a map
of parcels, not a legal record of title or boundaries.
