-- protected_core.sql
-- DuckDB view over the protected areas of CAPAD (the Collaborative Australian
-- Protected Areas Database, DCCEEW), written by R/harvest.R as hive-partitioned
-- GeoParquet. Every state's file has the same fields (CAPAD's), so the view
-- names them plainly and spells out two codes. 'dest' is the protected areas
-- root (the folder holding state=XX/, locally out/protected).
--
--   duckdb -c "SET VARIABLE dest = 'out/protected'; .read protected_core.sql;
--              SELECT state, environment, count(*) FROM protected_core GROUP BY ALL;"
--
-- Columns:
--   state        STATE, CAPAD's code: a state or territory, or COM (Commonwealth
--                marine parks, in Commonwealth waters), EXT (external
--                territories: Norfolk, Christmas and Cocos (Keeling) Islands, and
--                Australian Antarctic Territory areas), JBT (Jervis Bay Territory)
--   object_id    OBJECTID: the row, unique in this release (not between releases)
--   pa_id        PA_ID: the protected area, meant to persist between releases
--   pa_pid       PA_PID: a part or zone of it (a marine park's zones, a reserve's
--                parcels); repeats where a part is split by overlap (below)
--   name         NAME (Unnamed HA1207 where a reserve has no name)
--   type         TYPE: National Park, Conservation Covenant, Marine Park, ...
--   iucn         IUCN management category: Ia, Ib, II-VI, or NR (not reported),
--                NA (not applicable), NAS (not assigned)
--   governance   GOVERNANCE spelled out: government, joint, community
--                (Indigenous Protected Areas among them), private
--   environment  ENVIRON spelled out: terrestrial, marine, both
--   overlap      OVERLAP as an integer: 1, or 2 where the part lies beneath a
--                higher-ranked protected area (by IUCN category and type; land
--                above sea where they meet)
--   nrs          NRS_PA: in the National Reserve System (Y, or I interim)
--   nrs_mpa      NRS_MPA: in the National Representative System of Marine
--                Protected Areas (Y, I interim and Sea Country IPAs, N, ND)
--   area_ha      GIS_AREA: this row's area in hectares (CAPAD's, in Albers)
--   gazetted     GAZ_DATE: when the protected area was first declared (a timestamp,
--                midnight UTC on the day)
--   authority    AUTHORITY: the managing agency's code (NPWS, DCCEEW, ...)
--   geometry     GDA2020 (EPSG:7844) multipolygon, WKB
--
-- Protected areas overlap: a point can be in several (a national park inside an
-- Indigenous Protected Area, a state marine park inside a Commonwealth one).
-- For areas without double counting, as DCCEEW's statistics: overlap = 1, and
-- nrs IN ('Y', 'I') for land or nrs_mpa IN ('Y', 'I') for sea. Field names read
-- from the CAPAD 2024 geodatabase.

CREATE OR REPLACE VIEW protected_core AS
SELECT STATE AS state, OBJECTID AS object_id, PA_ID AS pa_id, PA_PID AS pa_pid, NAME AS name, TYPE AS type,
       IUCN AS iucn,
       CASE GOVERNANCE WHEN 'G' THEN 'government' WHEN 'J' THEN 'joint' WHEN 'C' THEN 'community'
                       WHEN 'P' THEN 'private' END AS governance,
       CASE ENVIRON WHEN 'T' THEN 'terrestrial' WHEN 'M' THEN 'marine' WHEN 'B' THEN 'both' END AS environment,
       TRY_CAST(OVERLAP AS INTEGER) AS overlap, NRS_PA AS nrs, NRS_MPA AS nrs_mpa, GIS_AREA AS area_ha,
       GAZ_DATE AS gazetted, AUTHORITY AS authority, geometry
FROM read_parquet(getvariable('dest') || '/state=*/*.parquet', hive_partitioning = false);
