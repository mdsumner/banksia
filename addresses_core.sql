-- addresses_core.sql
-- DuckDB view giving G-NAF addresses a few core columns and a one-line label,
-- over the hive-partitioned GeoParquet written by R/harvest.R (route gnaf).
-- Every state's file already has the same columns, G-NAF's own ADDRESS_VIEW
-- and the address's 2026 mesh block; this view only adds the label. It reads
-- the variable 'addresses' or, if that is not set, 'dest': the addresses root
-- (the folder holding state=XX/, locally out/addresses). Set 'addresses' to
-- use it beside other datasets' views (address_parcel.sql reads it too).
--
--   duckdb -c "SET VARIABLE dest = 'out/addresses'; .read addresses_core.sql;
--              SELECT state, count(*) FROM addresses_core GROUP BY ALL;"
--
-- Core columns:
--   state            jurisdiction code, from the folder (G-NAF's STATE_ABBREVIATION;
--                    OT is its Other Territories: Jervis Bay, Christmas Island,
--                    Cocos (Keeling) Islands)
--   address_id       ADDRESS_DETAIL_PID, G-NAF's persistent address identifier
--   address          one line: flat, level, number (or lot), street, locality,
--                    state, postcode, e.g. 'UNIT 34, 15 HOOLIHAN STREET, DENMAN
--                    PROSPECT ACT 2611'. banksia's composition of G-NAF's parts,
--                    not a G-NAF field; the building name is left out
--   locality         LOCALITY_NAME
--   postcode         POSTCODE
--   legal_parcel_id  LEGAL_PARCEL_ID, the parcel as the state's land registry
--                    writes it (see address_parcel.sql to match it to cadastre)
--   alias_principal  P principal, A alias (an alias repeats an address another way)
--   mb_code          MB_CODE_2026, the address's ABS 2026 mesh block (ASGS Edition 4),
--                    as G-NAF allocates it: join to mb_code in the meshblocks
--                    dataset's view (meshblocks_core.sql) for its SA1 to GCCSA
--   mb_match_code    MB_MATCH_CODE, how G-NAF allocated it: 1 parcel level, 2 gap
--                    geocoded, 3 street locality in one mesh block, 4 street
--                    locality over several, 5 locality over several (4 and 5 are
--                    low confidence)
--   geometry         the default geocode, GDA2020 (EPSG:7844) point, WKB

CREATE OR REPLACE VIEW addresses_core AS
WITH a AS (
  SELECT *,
         concat_ws(' ', FLAT_TYPE, concat(FLAT_NUMBER_PREFIX, FLAT_NUMBER, FLAT_NUMBER_SUFFIX)) AS flat,
         concat_ws(' ', LEVEL_TYPE, concat(LEVEL_NUMBER_PREFIX, LEVEL_NUMBER, LEVEL_NUMBER_SUFFIX)) AS level,
         CASE WHEN NUMBER_FIRST IS NOT NULL OR NUMBER_FIRST_PREFIX IS NOT NULL
              THEN concat(NUMBER_FIRST_PREFIX, NUMBER_FIRST, NUMBER_FIRST_SUFFIX,
                          CASE WHEN NUMBER_LAST IS NOT NULL THEN '-' || concat(NUMBER_LAST_PREFIX, NUMBER_LAST, NUMBER_LAST_SUFFIX) END)
              WHEN LOT_NUMBER IS NOT NULL THEN 'LOT ' || concat(LOT_NUMBER_PREFIX, LOT_NUMBER, LOT_NUMBER_SUFFIX) END AS number
  FROM read_parquet(coalesce(getvariable('addresses'), getvariable('dest')) || '/state=*/*.parquet', hive_partitioning = true)
)
SELECT state,
       ADDRESS_DETAIL_PID AS address_id,
       concat_ws(', ', nullif(flat, ''), nullif(level, ''),
                 concat_ws(' ', number, STREET_NAME, STREET_TYPE_CODE, STREET_SUFFIX_TYPE),
                 concat_ws(' ', LOCALITY_NAME, STATE_ABBREVIATION, POSTCODE)) AS address,
       LOCALITY_NAME AS locality,
       POSTCODE AS postcode,
       LEGAL_PARCEL_ID AS legal_parcel_id,
       ALIAS_PRINCIPAL AS alias_principal,
       MB_CODE_2026 AS mb_code,
       MB_MATCH_CODE AS mb_match_code,
       geometry
FROM a;
