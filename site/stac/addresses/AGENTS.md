# Agents: Addresses (`addresses`)
General guidance for this catalogue: [AGENTS.md](../AGENTS.md).
- One item per file (`links` with rel `item`): a state's, or a Queensland council's for zones; each item's `data` asset is one GeoParquet with the custodian's own fields.
- Each data asset gives `file:size`, `file:checksum` (sha2-256 multihash), `proj:code` (EPSG:7844), `proj:bbox`,
  `table:row_count` and `table:columns`: plan a query without opening the file.
- Filter on the `geometry_bbox` column to read only the row groups you need; never download a whole state to answer a local question.
- All states at once: `s3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses/state=*/*.parquet` (hive-partitioned; the files' columns differ by custodian).
- The same columns for every state: the `core_view` asset (https://data.source.coop/mdsumner/banksia/addresses/addresses_core.sql), a DuckDB view; set `dest` to the dataset folder first.
- G-NAF is one national product (Geoscape Australia), not the states': every file has the same columns, G-NAF's own ADDRESS_VIEW. OT is its Other Territories (Jervis Bay, Christmas and Cocos Islands).
- Addresses to statistical areas: `MB_CODE_2026` (`mb_code` in the core view) is the address's ABS 2026 mesh block as G-NAF allocates it, from G-NAF's own tables; join it to the meshblocks dataset's `MB_CODE_2026`, whose row has every larger area's code. `MB_MATCH_CODE` 1-3 is a confident allocation, 4-5 a street or locality level guess.
- Addresses to parcels: the `parcel_link` asset (https://data.source.coop/mdsumner/banksia/addresses/address_parcel.sql); set `addresses` and `cadastre` to the two dataset folders, then `address_parcel('<STATE>')` (a table macro reading only that state's files) or the view `address_parcel_all`.
- Licence: CC BY 4.0 with one restriction: no compiling addresses for sending mail unless each is verified from another source. Pass it on.
- Attribution is required: each item's description names its custodian and licence.
