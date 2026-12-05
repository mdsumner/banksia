-- meshblocks_core.sql
-- DuckDB view over the mesh blocks, the ASGS's smallest areas (in towns about 30 to
-- 60 dwellings each; each one main land use): the ABS's Australian Statistical
-- Geography Standard (ASGS), Edition 4 (2026), written by R/harvest.R as hive-
-- partitioned GeoParquet, one file per state. Every file has the ABS's fields, so
-- the view only names them plainly, without the edition's year. 'dest' is the
-- meshblocks root (the folder holding state=XX/, locally out/meshblocks).
--
--   duckdb -c "SET VARIABLE dest = 'out/meshblocks'; .read meshblocks_core.sql;
--              SELECT state, count(*) FROM meshblocks_core GROUP BY ALL;"
--
-- With more than one level in a session (a mesh block's SA2, say), set each level's
-- own variable instead, as meshblocks here: a view reads the variable when it is
-- queried, so one 'dest' cannot serve two.
--
-- Columns:
--   state        the state or territory, from the file's folder (OT is the Other
--                Territories: Jervis Bay, Christmas, Cocos (Keeling) and Norfolk
--                Islands)
--   mb_code      MB_CODE_2026: the mesh block, 11 digits (the first is the state's
--                code)
--   mb_category  MB_CATEGORY_2026: its main land use (Residential, Commercial,
--                Industrial, Parkland, Education, Hospital/Medical, Transport,
--                Primary Production, Water, Other); for the areas without geometry
--                NOUSUALRESIDENCE, SHIPPING, MIGRATORY, OFFSHORE, ANTARCTICA
--   sa1_code     SA1_CODE_2026: the SA1 it is in
--   sa2_code     SA2_CODE_2026: the SA2 it is in
--   sa2_name     SA2_NAME_2026
--   sa3_code     SA3_CODE_2026: the SA3 it is in
--   sa3_name     SA3_NAME_2026
--   sa4_code     SA4_CODE_2026: the SA4 it is in
--   sa4_name     SA4_NAME_2026
--   gccsa_code   GCCSA_CODE_2026: the GCCSA it is in
--   gccsa_name   GCCSA_NAME_2026
--   state_code   STATE_CODE_2026: the ABS's code for the state (1 NSW, 2 VIC, 3
--                QLD, 4 SA, 5 WA, 6 TAS, 7 NT, 8 ACT, 9 OT)
--   change       CHANGE_LABEL_2026: against the 2021 edition, No change, New, Code
--                change or Name change
--   area_sqkm    AREA_ALBERS_SQKM: the ABS's area in square kilometres (GDA2020
--                Australian Albers); null for the areas without geometry
--   geometry     GDA2020 (EPSG:7844) multipolygon, WKB; null for the areas without
--                geometry
--
-- The areas of each level cover Australia without gaps or overlaps, and nest: each
-- is made of whole areas of the level below, down to mesh blocks. Each state also
-- has areas without geometry, for people the Census counts but cannot place, named
-- No usual address (<state>) and Migratory - Offshore - Shipping (<state>) (mesh
-- blocks: by category, NOUSUALRESIDENCE, SHIPPING, MIGRATORY, OFFSHORE and one
-- ANTARCTICA); keep geometry IS NOT NULL for a map. Field names read from the
-- Edition 4 GeoPackage; the next edition's (2031) will end in _2031.

CREATE OR REPLACE VIEW meshblocks_core AS
SELECT state, MB_CODE_2026 AS mb_code, MB_CATEGORY_2026 AS mb_category, SA1_CODE_2026 AS sa1_code,
       SA2_CODE_2026 AS sa2_code, SA2_NAME_2026 AS sa2_name, SA3_CODE_2026 AS sa3_code,
       SA3_NAME_2026 AS sa3_name, SA4_CODE_2026 AS sa4_code, SA4_NAME_2026 AS sa4_name,
       GCCSA_CODE_2026 AS gccsa_code, GCCSA_NAME_2026 AS gccsa_name, STATE_CODE_2026 AS state_code,
       CHANGE_LABEL_2026 AS change, AREA_ALBERS_SQKM AS area_sqkm, geometry
FROM read_parquet(coalesce(getvariable('meshblocks'), getvariable('dest')) || '/state=*/*.parquet', hive_partitioning = true);
