-- core_schema.sql
-- DuckDB view giving every harvested state the same core columns, over the
-- hive-partitioned GeoParquet written by R/harvest.R. Native fields stay in the
-- per-state files; this is the national lookup layer. 'dest' is the cadastre
-- root, the folder holding state=XX/ (locally out/cadastre).
--
--   duckdb -c "SET VARIABLE dest = 'out/cadastre'; .read core_schema.sql; SELECT state, count(*) FROM cadastre_core GROUP BY ALL;"
--
-- Core columns:
--   state      jurisdiction code
--   parcel_id  custodian's stable parcel key, as text
--   lot, plan  lot number and plan label as the custodian writes them
--   lotplan    custodian's combined lot/plan string where one exists
--   area_m2    custodian's stated or derived area in square metres, NULL if none
--   geometry   GDA2020 (EPSG:7844) multipolygon, WKB
--
-- Field names for VIC, QLD, NSW, ACT, SA and NT were read from the live
-- services on 2026-10-07; TAS from thelist-opendata's statewide file on
-- 2026-11-30.
-- Any branch whose state has not been harvested yet must be commented out.

-- LOAD spatial; only if you want ST_ functions on geometry; the view itself does not need it

CREATE OR REPLACE VIEW cadastre_core AS
SELECT 'VIC' AS state, CAST(parcel_pfi AS VARCHAR) AS parcel_id,
       parcel_lot_number AS lot, parcel_plan_number AS plan, parcel_spi AS lotplan,
       CAST(NULL AS DOUBLE) AS area_m2, geometry
FROM read_parquet(getvariable('dest') || '/state=VIC/*.parquet')
UNION ALL
-- QLD: uniqueid is the feature key; lotplan is not unique (strata lots repeat
-- it, and a multipart lot is one feature per part: 3.08M lotplans in 3.76M
-- rows on 2026-11-30). statedareaunit is spelled out ('Square Meter',
-- 'Hectare'); one road row has the unit '109402' and gets NULL
SELECT 'QLD', CAST(uniqueid AS VARCHAR), lot, plan, lotplan,
       CASE lower(statedareaunit) WHEN 'square meter' THEN statedarea WHEN 'm' THEN statedarea
                                  WHEN 'hectare' THEN statedarea * 10000 WHEN 'ha' THEN statedarea * 10000 END,
       geometry
FROM read_parquet(getvariable('dest') || '/state=QLD/*.parquet')
UNION ALL
-- NSW: planlotareaunits is 'Meters' where there is an area (731k of 3.36M
-- lots on 2026-11-30), otherwise NULL
SELECT 'NSW', CAST(cadid AS VARCHAR), CAST(lotnumber AS VARCHAR), planlabel, lotidstring,
       CASE lower(planlotareaunits) WHEN 'meters' THEN planlotarea WHEN 'm' THEN planlotarea
                                    WHEN 'hectares' THEN planlotarea * 10000 WHEN 'ha' THEN planlotarea * 10000 END,
       geometry
FROM read_parquet(getvariable('dest') || '/state=NSW/*.parquet')
UNION ALL
SELECT 'ACT', CAST(BLOCK_KEY AS VARCHAR), CAST(BLOCK_NUMBER AS VARCHAR), CAST(DEPOSITED_PLAN_NO AS VARCHAR),
       BLOCK_SECTION, TRY_CAST(BLOCK_DERIVED_AREA AS DOUBLE), geometry
FROM read_parquet(getvariable('dest') || '/state=ACT/*.parquet')
UNION ALL
-- TAS: thelist-opendata's statewide parcels, one row per LIST_GUID with the
-- pieces LIST clips at LGA boundaries rejoined (lga names the source LGAs).
-- CID is the cadastral parcel id (PID is the property id); Tasmania
-- identifies parcels by title volume/folio rather than lot/plan; MEAS_AREA is
-- the surveyed area and COMP_AREA the computed one, 0 meaning absent
SELECT 'TAS', CAST(CID AS VARCHAR), NULL, VOLUME, VOLUME || '/' || CAST(FOLIO AS VARCHAR),
       COALESCE(NULLIF(MEAS_AREA, 0), NULLIF(COMP_AREA, 0)), geometry
FROM read_parquet(getvariable('dest') || '/state=TAS/*.parquet')
-- WA, SA and NT are not harvested (not openly licensed); see docs/sources.md
;
