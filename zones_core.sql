-- zones_core.sql
-- DuckDB view giving every state's planning zones the same core columns, over
-- the hive-partitioned GeoParquet written by R/harvest.R. Native fields stay in
-- the per-state files. Queensland has no statewide zoning: its files are one per
-- council (state=QLD/<council>.parquet), each with that council's fields. 'dest' is the zones root (the folder holding state=XX/,
-- locally out/zones) and 'classes' the crosswalk zones_class.csv.
--
--   duckdb -c "SET VARIABLE dest = 'out/zones'; SET VARIABLE classes = 'zones_class.csv';
--              .read zones_core.sql; SELECT state, zone_group, count(*) FROM zones_core GROUP BY ALL;"
--
-- Core columns:
--   state        jurisdiction code
--   zone_id      the key each harvest checked unique, as text (VIC pfi, NSW and
--                ACT OBJECTID, TAS LIST_GUID, SA fid: the row number in that
--                release of SA's file, which has no key of its own; QLD the
--                council's file and its OBJECTID, brisbane:660014)
--   scheme       the planning scheme or instrument the zone belongs to: VIC the
--                council area whose scheme it is (lga), NSW the instrument
--                (EPI_NAME: an LEP, or a SEPP that zones land), ACT the Territory
--                Plan, TAS the council's Local Provisions Schedule or, where the
--                council is not yet on the Tasmanian Planning Scheme, its interim
--                scheme, SA the Planning and Design Code, QLD the council's
--                planning scheme
--   zone_code    the zone's code as the custodian writes it (VIC with the
--                schedule, GRZ3; NSW SYM_CODE, R2; ACT RZ1; TAS the zone number;
--                SA the abbreviation, E; QLD Brisbane and Townsville only,
--                LDR; the other councils have none)
--   zone_name    the zone's name as the custodian writes it (VIC with the
--                schedule: GENERAL RESIDENTIAL ZONE - SCHEDULE 3; QLD with the
--                precinct where the council gives one: Brisbane "Mixed use
--                (Centre frame)", Gold Coast "Innovation, Bond University
--                precinct", Moreton Bay "Centre, Strathpine centre")
--   zone_native  the name the crosswalk is keyed on: zone_name, without VIC's
--                schedule and TAS's interim-scheme number; for QLD the
--                council's zone without its precinct, and without Sunshine
--                Coast's " Zone"; the councils' names follow the Queensland
--                Planning Provisions zones, each in its own case
--   zone_group   banksia's common group, from zones_class.csv: residential,
--                rural_residential, village, commercial, mixed_use, industrial,
--                rural, conservation, recreation, community, infrastructure,
--                special_purpose, future_urban, waterway, not_zoned
--   geometry     GDA2020 (EPSG:7844) multipolygon, WKB
--
-- The crosswalk is banksia's reading of each scheme's zone purposes, not the
-- custodians'. not_zoned is land a scheme covers but does not zone: VIC
-- Commonwealth land, NSW Deferred Matters and unzoned land, ACT Designated
-- land (the National Capital Plan's), QLD Priority Development Areas (zoned by
-- the State's development schemes) and land a council leaves unzoned. Zones in one scheme tile its area
-- without overlap, but NSW's layer also holds a few superseded instruments
-- under Deferred Matters, so a point there can fall in two zones. Field names
-- read from the harvested files on 2026-12-01. Townsville gives no zone name on
-- some polygons (810 of 89,395 on 2026-12-01), only its code: the name is taken
-- from the polygons that have both (each code has one name). Rockhampton's
-- zone is its Zone_Lable (its Zone field prefixes a level, "L2 - ", and is
-- empty on some polygons that have a label); 212 of its polygons have neither
-- (2026-12-01), so no zone and no group.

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
UNION ALL
SELECT 'QLD', 'brisbane:' || OBJECTID, 'Brisbane City Plan 2014', ZONE_CODE, LVL2_ZONE,
       regexp_replace(LVL2_ZONE, ' \(.*\)$', ''), geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/brisbane.parquet', hive_partitioning = false)
UNION ALL
SELECT 'QLD', 'goldcoast:' || OBJECTID, 'Gold Coast City Plan', NULL, ZONE, LVL1_ZONE, geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/goldcoast.parquet', hive_partitioning = false)
UNION ALL
SELECT 'QLD', 'moretonbay:' || OBJECTID, 'Moreton Bay Regional Council Planning Scheme', NULL,
       LVL1_ZONE || coalesce(', ' || nullif(ZONE_PREC, ''), ''), LVL1_ZONE, geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/moretonbay.parquet', hive_partitioning = false)
UNION ALL
SELECT 'QLD', 'logan:' || OBJECTID, 'Logan Planning Scheme 2015', NULL, Zone, Zone, geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/logan.parquet', hive_partitioning = false)
UNION ALL
SELECT 'QLD', 'sunshinecoast:' || OBJECTID, 'Sunshine Coast Planning Scheme 2014', NULL, LABEL,
       regexp_replace(LABEL, ' Zone$', ''), geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/sunshinecoast.parquet', hive_partitioning = false)
UNION ALL
SELECT 'QLD', 'townsville:' || t.OBJECTID, 'Townsville City Plan', t.TCC_CODE, coalesce(t.LVL2_ZONE, n.name),
       coalesce(t.LVL2_ZONE, n.name), t.geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/townsville.parquet', hive_partitioning = false) t
LEFT JOIN (SELECT TCC_CODE, any_value(LVL2_ZONE) AS name
           FROM read_parquet(getvariable('dest') || '/state=QLD/townsville.parquet', hive_partitioning = false)
           WHERE LVL2_ZONE IS NOT NULL GROUP BY ALL) n ON n.TCC_CODE = t.TCC_CODE
UNION ALL
SELECT 'QLD', 'bundaberg:' || OBJECTID, 'Bundaberg Regional Council Planning Scheme 2015', NULL, ZONE, ZONE, geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/bundaberg.parquet', hive_partitioning = false)
UNION ALL
SELECT 'QLD', 'rockhampton:' || OBJECTID, 'Rockhampton Region Planning Scheme 2015', NULL, Zone_Lable, Zone_Lable, geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/rockhampton.parquet', hive_partitioning = false)
)
SELECT z.state, z.zone_id, z.scheme, z.zone_code, z.zone_name, z.zone_native, c."group" AS zone_group, z.geometry
FROM z LEFT JOIN read_csv(getvariable('classes'), all_varchar = true) c
  ON c.state = z.state AND c.native = z.zone_native;
