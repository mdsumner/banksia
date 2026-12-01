# Agents: Planning zones (`zones`)
General guidance for this catalogue: [AGENTS.md](../AGENTS.md).
- One item per state file (`links` with rel `item`); each item's `data` asset is one GeoParquet with the custodian's own fields.
- Each data asset gives `file:size`, `file:checksum` (sha2-256 multihash), `proj:code` (EPSG:7844), `proj:bbox`,
  `table:row_count` and `table:columns`: plan a query without opening the file.
- Filter on the `geometry_bbox` column to read only the row groups you need; never download a whole state to answer a local question.
- All states at once: `s3://us-west-2.opendata.source.coop/mdsumner/banksia/zones/state=*/*.parquet` (hive-partitioned; the files' columns differ by state).
- The same columns for every state: the `core_view` asset (https://data.source.coop/mdsumner/banksia/zones/zones_core.sql), a DuckDB view; set `dest` to the dataset folder first and `classes` to the `class_crosswalk` asset.
- `zone_group` in the core view is banksia's crosswalk, not a custodian's. QLD (zoning is per council), WA and NT (not openly licensed) are not here. A zone answers 'what zone is this place in' by location: an address point within a zone, or a parcel's interior point.
- Attribution is required: each item's description names its custodian and licence.
