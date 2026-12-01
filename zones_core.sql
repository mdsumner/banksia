-- zones_core.sql
-- DuckDB view giving every state's planning zones the same core columns, over
-- the hive-partitioned GeoParquet written by R/harvest.R. Native fields stay in
-- the per-state files. 'dest' is the zones root (the folder holding state=XX/,
-- locally out/zones) and 'classes' the crosswalk zones_class.csv.
--
--   duckdb -c "SET VARIABLE dest = 'out/zones'; SET VARIABLE classes = 'zones_class.csv';
--              .read zones_core.sql; SELECT state, zone_group, count(*) FROM zones_core GROUP BY ALL;"
--
-- Core columns:
--   state        jurisdiction code
--   zone_id      the key each harvest checked unique, as text (VIC pfi, NSW and
--                ACT OBJECTID, TAS LIST_GUID, SA fid: the row number in that
--                release of SA's file, which has no key of its own)
--   scheme       the planning scheme or instrument the zone belongs to: VIC the
--                council area whose scheme it is (lga), NSW the instrument
--                (EPI_NAME: an LEP, or a SEPP that zones land), ACT the Territory
--                Plan, TAS the council's Local Provisions Schedule or, where the
--                council is not yet on the Tasmanian Planning Scheme, its interim
--                scheme, SA the Planning and Design Code
--   zone_code    the zone's code as the custodian writes it (VIC with the
--                schedule, GRZ3; NSW SYM_CODE, R2; ACT RZ1; TAS the zone number;
--                SA the abbreviation, E)
--   zone_name    the zone's name as the custodian writes it (VIC with the
--                schedule: GENERAL RESIDENTIAL ZONE - SCHEDULE 3)
--   zone_native  the name the crosswalk is keyed on: zone_name, without VIC's
--                schedule and TAS's interim-scheme number
--   zone_group   banksia's common group, from zones_class.csv: residential,
--                rural_residential, village, commercial, mixed_use, industrial,
--                rural, conservation, recreation, community, infrastructure,
--                special_purpose, future_urban, waterway, not_zoned
--   geometry     GDA2020 (EPSG:7844) multipolygon, WKB
--
-- The crosswalk is banksia's reading of each scheme's zone purposes, not the
-- custodians'. not_zoned is land a scheme covers but does not zone: VIC
-- Commonwealth land, NSW Deferred Matters and unzoned land, ACT Designated
-- land (the National Capital Plan's). Zones in one scheme tile its area
-- without overlap, but NSW's layer also holds a few superseded instruments
-- under Deferred Matters, so a point there can fall in two zones. Field names
-- read from the harvested files on 2026-12-01.

CREATE OR REPLACE VIEW zones_core AS
WITH z AS (
SELECT 'VIC' AS state, CAST(pfi AS VARCHAR) AS zone_id, lga AS scheme, zone_code, zone_description AS zone_name,
       regexp_replace(zone_description, ' - SCHEDULE ?[0-9]+$', '') AS zone_native, geometry
FROM read_parquet(getvariable('dest') || '/state=VIC/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'NSW', CAST(OBJECTID AS VARCHAR), EPI_NAME, SYM_CODE, LAY_CLASS, LAY_CLASS, geometry
FROM read_parquet(getvariable('dest') || '/state=NSW/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'ACT', CAST(OBJECTID AS VARCHAR), 'Territory Plan', LAND_USE_ZONE_CODE_ID, LAND_USE_POLICY_DESC, LAND_USE_POLICY_DESC, geometry
FROM read_parquet(getvariable('dest') || '/state=ACT/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'TAS', LIST_GUID, coalesce(LPS, PLANSCHEME), CAST(coalesce(ZONE_NO, ZONECODE) AS VARCHAR), ZONE,
       regexp_replace(ZONE, '^[0-9.]+ ', ''), geometry
FROM read_parquet(getvariable('dest') || '/state=TAS/*.parquet', hive_partitioning = false)
UNION ALL
SELECT 'SA', CAST(fid AS VARCHAR), 'Planning and Design Code', value, name, name, geometry
FROM read_parquet(getvariable('dest') || '/state=SA/*.parquet', hive_partitioning = false)
)
SELECT z.state, z.zone_id, z.scheme, z.zone_code, z.zone_name, z.zone_native, c."group" AS zone_group, z.geometry
FROM z LEFT JOIN read_csv(getvariable('classes'), all_varchar = true) c
  ON c.state = z.state AND c.native = z.zone_native;
