-- lgas_core.sql
-- DuckDB view over the local government areas (councils) from Geoscape's
-- Administrative Boundaries, written by R/harvest.R as hive-partitioned
-- GeoParquet. Every state's file has the same fields (Geoscape's), so the view
-- only names them plainly. 'dest' is the LGAs root (the folder holding
-- state=XX/, locally out/lgas).
--
--   duckdb -c "SET VARIABLE dest = 'out/lgas'; .read lgas_core.sql;
--              SELECT state, count(DISTINCT lga_id) FROM lgas_core GROUP BY ALL;"
--
-- Columns:
--   state           state or territory (STATE; the ACT has no LGAs; OT is
--                   Christmas Island and the Cocos (Keeling) Islands)
--   lga_id          LGA_PID: the LGA
--   lga_name        LGA_NAME, the full name (Brisbane City, Shire of Cocos
--                   (Keeling) Islands)
--   lga_short_name  ABB_NAME, the short name (Brisbane)
--   polygon_id      LG_PLY_PID: the polygon. An LGA with islands is several
--                   polygons (East Arnhem Region 364), so lga_id repeats
--   geometry        GDA2020 (EPSG:7844) multipolygon, WKB
--
-- Unincorporated areas are LGAs here, named so (NSW Unincorporated - Far West
-- Area, SA Pastoral Unincorporated Area, VIC's alpine resorts, NT
-- Un-Incorporated areas). The links between LGAs and localities (a locality
-- can be in more than one LGA) are lga_locality.csv beside the files:
-- STATE, LG_LOC_PID, DT_CREATE, LGA_PID, LOC_PID. Field names read from the
-- November 2026 release.

CREATE OR REPLACE VIEW lgas_core AS
SELECT STATE AS state, LGA_PID AS lga_id, LGA_NAME AS lga_name, ABB_NAME AS lga_short_name,
       LG_PLY_PID AS polygon_id, geometry
FROM read_parquet(getvariable('dest') || '/state=*/*.parquet', hive_partitioning = false);
