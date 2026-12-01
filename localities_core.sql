-- localities_core.sql
-- DuckDB view over the localities (suburbs and towns) from Geoscape's
-- Administrative Boundaries, written by R/harvest.R as hive-partitioned
-- GeoParquet. Every state's file has the same fields (Geoscape's), so the view
-- only names them plainly. 'dest' is the localities root (the folder holding
-- state=XX/, locally out/localities).
--
--   duckdb -c "SET VARIABLE dest = 'out/localities'; .read localities_core.sql;
--              SELECT state, count(*) FROM localities_core GROUP BY ALL;"
--
-- Columns:
--   state           state or territory (STATE; OT is the Other Territories:
--                   Jervis Bay, Christmas and Cocos (Keeling) Islands)
--   locality_id     LOC_PID: the locality, the same id as G-NAF's LOCALITY_PID,
--                   so addresses join to their locality without geometry
--   locality_name   LOC_NAME, as Geoscape writes it (Fitzroy North)
--   locality_class  LOC_CLASS: Gazetted Locality, or District (the ACT's districts)
--   polygon_id      LC_PLY_PID: the polygon. A few localities have more than
--                   one polygon (45 of 15,669 on 2026-12-01, up to 29 for WA's
--                   Mardie, with its islands), so locality_id repeats there
--   geometry        GDA2020 (EPSG:7844) multipolygon, WKB
--
-- The gazetted localities tile each state without overlap. The ACT's 19
-- districts (locality_class District) overlap its suburbs, which lie within
-- them: for a place's suburb in the ACT, keep locality_class = 'Gazetted
-- Locality'. Field names read from the November 2026 release.

CREATE OR REPLACE VIEW localities_core AS
SELECT STATE AS state, LOC_PID AS locality_id, LOC_NAME AS locality_name, LOC_CLASS AS locality_class,
       LC_PLY_PID AS polygon_id, geometry
FROM read_parquet(getvariable('dest') || '/state=*/*.parquet', hive_partitioning = false);
