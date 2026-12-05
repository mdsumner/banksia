# Agents: Greater Capital City Statistical Areas (`gccsa`)
General guidance for this catalogue: [AGENTS.md](../AGENTS.md).
- One item per file (`links` with rel `item`): a state's, or a Queensland council's for zones; each item's `data` asset is one GeoParquet with the custodian's own fields.
- Each data asset gives `file:size`, `file:checksum` (sha2-256 multihash), `proj:code` (EPSG:7844), `proj:bbox`,
  `table:row_count` and `table:columns`: plan a query without opening the file.
- Filter on the `geometry_bbox` column to read only the row groups you need; never download a whole state to answer a local question.
- All states at once: `s3://us-west-2.opendata.source.coop/mdsumner/banksia/gccsa/state=*/*.parquet` (hive-partitioned; the files' columns differ by custodian).
- The same columns for every state: the `core_view` asset (https://data.source.coop/mdsumner/banksia/gccsa/gccsa_core.sql), a DuckDB view; set `dest` to the dataset folder first.
- One national product (the ABS's Australian Statistical Geography Standard, Edition 4, 2026: fixed until 2031 but for the ABS's corrections), not the states': every file has the same columns, the ABS's. The levels nest: mesh blocks, SA1, SA2, SA3, SA4, GCCSA (datasets meshblocks, sa1, sa2, sa3, sa4, gccsa), each made of whole areas of the level below; every row carries the codes and names of the levels above it, so aggregate by code, no geometry needed.
- Each state's file also holds areas without geometry (No usual address, Migratory - Offshore - Shipping): codes the Census tables use. Keep `geometry IS NOT NULL` for a map; keep them for a join to Census tables. OT is the Other Territories (Jervis Bay, Christmas, Cocos (Keeling) and Norfolk Islands).
- The core view reads its own variable (`gccsa`) before `dest`: to use several levels in one session (a point's mesh block, then its SA2's row), set each level's variable to its dataset folder. To place a point, test it against the mesh blocks: their row has every level's code. Addresses need no test: the addresses dataset carries each address's 2026 mesh block code (G-NAF's).
- Attribution is required: each item's description names its custodian and licence.
