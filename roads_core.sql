-- roads_core.sql
-- DuckDB view giving every state's roads the same core columns, over the
-- hive-partitioned GeoParquet written by R/harvest.R. Native fields stay in
-- the per-state files. 'dest' is the roads root (the folder holding state=XX/,
-- locally out/roads) and 'classes' the crosswalk roads_class.csv.
--
--   duckdb -c "SET VARIABLE dest = 'out/roads'; SET VARIABLE classes = 'roads_class.csv';
--              .read roads_core.sql; SELECT state, class, count(*) FROM roads_core GROUP BY ALL;"
--
-- Core columns:
--   state         jurisdiction code
--   segment_id    the key each harvest checked unique, as text (VIC pfi, NSW and
--                 QLD objectid, SA persistentid, WA and ACT OBJECTID, TAS TRANSEG_ID,
--                 NT FID, the row number of NT's KML export)
--   name          road name as the custodian writes it (name, type, suffix joined)
--   class_native  the custodian's own class value, as text
--   class         banksia's common class, from roads_class.csv: motorway,
--                 highway, arterial, sub_arterial, collector, local, access,
--                 track, path, busway, ferry, rail, other; NULL where the
--                 crosswalk has no entry (VIC codes 3 and up, until Vicmap's
--                 TRROADCLASS table is to hand)
--   geometry      GDA2020 (EPSG:7844) multilinestring, WKB
--
-- The crosswalk is banksia's reading of each scheme, not the custodians':
-- WA's NETWORK_TYPE separates only state and local roads, and TAS includes
-- rail, tracks and trails (TRANS_TYPE). NT is only the roads in the NT
-- Government's care and control, and its names (ROAD_LABEL) keep the custodian's
-- leading '*' on some. Field names read from the harvested files on 2026-11-30.

CREATE OR REPLACE VIEW roads_core AS
WITH r AS (
SELECT 'VIC' AS state, CAST(pfi AS VARCHAR) AS segment_id, ezi_road_name_label AS name,
       CAST(class_code AS VARCHAR) AS class_native, geometry
FROM read_parquet(getvariable('dest') || '/state=VIC/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'NSW', CAST(objectid AS VARCHAR), concat_ws(' ', roadnamebase, roadnametype, roadnamesuffix),
       CAST(functionhierarchy AS VARCHAR), geometry
FROM read_parquet(getvariable('dest') || '/state=NSW/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'QLD', CAST(objectid AS VARCHAR), road_name_full, class, geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'SA', CAST(persistentid AS VARCHAR), concat_ws(' ', name, roadtype, typesuffix), class, geometry
FROM read_parquet(getvariable('dest') || '/state=SA/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'WA', CAST(OBJECTID AS VARCHAR), ROAD_NAME, NETWORK_TYPE, geometry
FROM read_parquet(getvariable('dest') || '/state=WA/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'TAS', CAST(TRANSEG_ID AS VARCHAR), PRI_NAME, TRAN_CLASS, geometry
FROM read_parquet(getvariable('dest') || '/state=TAS/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'ACT', CAST(OBJECTID AS VARCHAR), ROAD_NAME, HIERARCHY, geometry
FROM read_parquet(getvariable('dest') || '/state=ACT/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'NT', CAST(FID AS VARCHAR), ROAD_LABEL, CATEGORY, geometry
FROM read_parquet(getvariable('dest') || '/state=NT/*.parquet', hive_partitioning = false)
)
SELECT r.state, r.segment_id, nullif(r.name, '') AS name, r.class_native, c.class, r.geometry
FROM r LEFT JOIN read_csv(getvariable('classes'), all_varchar = true) c
  ON c.state = r.state AND c.native = r.class_native;
