# Agents: Suburbs and localities (`localities`)
General guidance for this catalogue: [AGENTS.md](../AGENTS.md).
- One item per file (`links` with rel `item`): a state's, or a Queensland council's for zones; each item's `data` asset is one GeoParquet with the custodian's own fields.
- Each data asset gives `file:size`, `file:checksum` (sha2-256 multihash), `proj:code` (EPSG:7844), `proj:bbox`,
  `table:row_count` and `table:columns`: plan a query without opening the file.
- Filter on the `geometry_bbox` column to read only the row groups you need; never download a whole state to answer a local question.
- All states at once: `s3://us-west-2.opendata.source.coop/mdsumner/banksia/localities/state=*/*.parquet` (hive-partitioned; the files' columns differ by custodian).
- The same columns for every state: the `core_view` asset (https://data.source.coop/mdsumner/banksia/localities/localities_core.sql), a DuckDB view; set `dest` to the dataset folder first.
- One national product (Geoscape's Administrative Boundaries, quarterly with G-NAF), not the states': every file has the same columns. Rows are polygons; an id with islands repeats.
- `LOC_PID` (`locality_id` in the core view) is G-NAF's `LOCALITY_PID`: join addresses to localities on it, no geometry needed.
- Licence: CC BY 4.0; Geoscape's terms also ask that the data be used consistently with the Australian Privacy Principles.
- Attribution is required: each item's description names its custodian and licence.
