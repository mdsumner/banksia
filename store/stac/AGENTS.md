# Guidance for agents: banksia catalogue

This is a STAC 1.1 catalogue (Portolan profile) of banksia: openly licensed
spatial data from Australia's state and territory custodians, joined into
national datasets, one GeoParquet per state. Every file is public and read in
place; nothing needs downloading first.

## Finding data

- Quickest: `collections.parquet` beside `catalog.json` lists every asset of
  every collection and item in one GeoParquet table (absolute `href`,
  `media_type`, `roles`, `proj_code`, `row_count`, `column_names`, `file_size`,
  `file_checksum`; geometry is the lon/lat bbox). Filter
  `list_contains(roles, 'data')` for the data files.
- Or walk from `catalog.json`: its children are one collection per dataset
  (`cadastre`, `roads`); each collection's `item` links lead to one item per
  state file (`<dataset>-<state>`).
- Data asset fields: `href` (HTTPS), `file:size`, `file:checksum` (sha2-256
  multihash), `proj:code`, `proj:bbox`, `table:row_count` and `table:columns`
  (names and types), so you can plan a query without opening the file.

## Reading

- GeoParquet 1.1 with a `geometry_bbox` covering column, rows sorted by bbox,
  65,536-row groups. Filter on `geometry_bbox` to read only the row groups you
  need; do not download a whole state to answer a local question.
  - DuckDB: `SELECT ... FROM read_parquet('<href>') WHERE geometry_bbox.xmax > ...`
    For `s3://us-west-2.opendata.source.coop/...` paths first
    `SET s3_region = 'us-west-2'; SET s3_url_style = 'path';` (the dots in the
    bucket name break virtual-host style).
  - GDAL: prefix the href with `/vsicurl/` (or use `/vsis3/` with
    `AWS_NO_SIGN_REQUEST=YES`).
- A whole dataset: `<dataset>/state=*/*.parquet` (hive-partitioned by `state`).
  The files' columns differ by state; use the collection's `core_view` asset (a
  DuckDB view) for the same columns everywhere.

## Coordinates

- Every file is GDA2020 geographic, EPSG:7844 (longitude, latitude). GDA2020
  differs from WGS 84 / GDA94 by about 1.8 m.
- Where a source was GDA94, it was moved by EPSG:8447 (the ICSM conformal +
  distortion grid), named explicitly; each item's description says how.

## What the files are

- The custodian's own fields, names and types, as their service declares
  them; geometries promoted to multi, curves linearised. Nothing else changed.
- Counts: each file has exactly the source service's count at harvest, with no
  repeated keys (`manifest/harvest.csv` in the store has the numbers).
- Scope differs between states: read each dataset's README.md.

## Obligations

- Attribution is required: each item names its custodian and licence
  (CC BY 4.0; TAS CC BY 3.0 AU; NT Creative Commons Attribution, no version
  stated). No custodian endorses this collection.
- Data are refreshed in place (no object versioning); each item's `datetime`
  is when its file was harvested.
