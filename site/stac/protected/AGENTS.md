# Agents: Protected areas (`protected`)
General guidance for this catalogue: [AGENTS.md](../AGENTS.md).
- One item per file (`links` with rel `item`): a state's, or a Queensland council's for zones; each item's `data` asset is one GeoParquet with the custodian's own fields.
- Each data asset gives `file:size`, `file:checksum` (sha2-256 multihash), `proj:code` (EPSG:7844), `proj:bbox`,
  `table:row_count` and `table:columns`: plan a query without opening the file.
- Filter on the `geometry_bbox` column to read only the row groups you need; never download a whole state to answer a local question.
- All states at once: `s3://us-west-2.opendata.source.coop/mdsumner/banksia/protected/state=*/*.parquet` (hive-partitioned; the files' columns differ by custodian).
- The same columns for every state: the `core_view` asset (https://data.source.coop/mdsumner/banksia/protected/protected_core.sql), a DuckDB view; set `dest` to the dataset folder first.
- One national product (CAPAD, the Commonwealth's compilation of the state and territory agencies' protected areas, every two years), not harvested from each state: every file has the same columns. Files are by CAPAD's STATE: the states and territories, COM (Commonwealth marine parks), EXT (external territories, Antarctic areas among them) and JBT (Jervis Bay).
- Protected areas overlap and rows are parts: a point can be in several rows. For areas without double counting use OVERLAP = '1' (`overlap = 1`), with NRS_PA IN ('Y', 'I') for land or NRS_MPA IN ('Y', 'I') for sea. PA_ID is the protected area; PA_PID repeats where a part is split by overlap; OBJECTID is the row.
- Not every private agreement is here: NSW's conservation, biodiversity stewardship, registered property and NCT agreements and Victoria's covenants are counted in DCCEEW's statistics but their boundaries are not published.
- Attribution is required: each item's description names its custodian and licence.
