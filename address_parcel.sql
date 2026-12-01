-- address_parcel.sql
-- DuckDB views linking G-NAF addresses (banksia's addresses) to cadastral
-- parcels (banksia's cadastre) by G-NAF's LEGAL_PARCEL_ID: the parcel as the
-- state's land registry writes it. A link is computed, not stored: read the
-- two datasets in place and join. 'addresses' and 'cadastre' are the roots of
-- the two datasets (the folders holding state=XX/).
--
--   SET VARIABLE addresses = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses';
--   SET VARIABLE cadastre  = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/cadastre';
--   .read address_parcel.sql
--   SELECT match, count(*) FROM address_parcel('ACT') GROUP BY ALL;
--
-- address_parcel(<state>) reads only that state's two files; address_parcel_all
-- is every state (all five cadastres' key columns and the addresses').
--
-- parcel_gnaf_key: each parcel's identifier rewritten as G-NAF writes it
--   state, parcel_id   as in cadastre_core (core_schema.sql)
--   parcel_key         VIC  parcel_spi, as is ('355\PS804340')
--                      QLD  lot/plan ('83/RP12508')
--                      NSW  lotidstring without DP and the empty section
--                           ('43//DP803853' -> '43/803853', '9/1/DP8526' -> '9/1/8526');
--                           strata plans keep SP, as G-NAF does
--                      ACT  district/division/section/block, short names upper case
--                           ('BELC/MACQ/1/24')
--                      TAS  title volume/folio ('188844/2')
--   scheme_key         on the parcel that is a strata or community scheme's land,
--                      that scheme's plan: NSW the strata plan's footprint
--                      ('//SP47690'; strata lots are not in the cadastre), QLD the
--                      plan's base parcel (is_base 'Yes', usually lot 0)
--
-- address_parcel(<state>), a table macro, and address_parcel_all, a view: one
-- row per address and parcel linked
--   state, address_id  address_id is ADDRESS_DETAIL_PID (addresses_core.sql)
--   parcel_id          the parcel (cadastre_core's parcel_id)
--   match              'parcel': LEGAL_PARCEL_ID names the parcel (ACT: its first
--                      four parts; G-NAF may add a unit). An identifier can name
--                      several parcels (a QLD or TAS parcel in several parts).
--                      'scheme': no parcel matched, and the address is a unit of an
--                      NSW strata plan (G-NAF '<lot>/SP<n>') or of a QLD scheme (G-NAF
--                      gives the unit lot 9999): linked to the scheme's footprint,
--                      one parcel
--
-- Addresses without a LEGAL_PARCEL_ID (2-5% per state), or whose identifier
-- matches nothing, have no row: link those by location (the README has a
-- point-in-parcel example). SA, WA, NT and OT have addresses but no cadastre
-- here. Measured with G-NAF November 2026 and the cadastre of 2026-11-30, of
-- addresses with an identifier: ACT 99.3% linked, VIC 99.6, TAS 98.7,
-- QLD 99.2 (96.7 by parcel), NSW 97.7 (71.8 by parcel).

CREATE OR REPLACE VIEW parcel_gnaf_key AS
SELECT 'VIC' AS state, CAST(parcel_pfi AS VARCHAR) AS parcel_id, parcel_spi AS parcel_key, NULL::VARCHAR AS scheme_key
FROM read_parquet(getvariable('cadastre') || '/state=VIC/*.parquet')
UNION ALL
SELECT 'QLD', CAST(uniqueid AS VARCHAR), lot || '/' || plan, CASE WHEN is_base = 'Yes' THEN plan END
FROM read_parquet(getvariable('cadastre') || '/state=QLD/*.parquet')
UNION ALL
SELECT 'NSW', CAST(cadid AS VARCHAR), replace(regexp_replace(lotidstring, '/DP', '/'), '//', '/'),
       CASE WHEN planlabel LIKE 'SP%' THEN planlabel END
FROM read_parquet(getvariable('cadastre') || '/state=NSW/*.parquet')
UNION ALL
SELECT 'ACT', CAST(BLOCK_KEY AS VARCHAR),
       upper(DISTRICT_SHORT) || '/' || upper(DIVISION_SHORT) || '/' || CAST(SECTION_NUMBER AS VARCHAR) || '/' || CAST(BLOCK_NUMBER AS VARCHAR),
       NULL
FROM read_parquet(getvariable('cadastre') || '/state=ACT/*.parquet')
UNION ALL
SELECT 'TAS', CAST(CID AS VARCHAR), VOLUME || '/' || CAST(FOLIO AS VARCHAR), NULL
FROM read_parquet(getvariable('cadastre') || '/state=TAS/*.parquet');

CREATE OR REPLACE MACRO address_parcel(st) AS TABLE
WITH a AS (
  SELECT state, ADDRESS_DETAIL_PID AS address_id,
         CASE state WHEN 'ACT' THEN array_to_string(string_split(LEGAL_PARCEL_ID, '/')[1:4], '/')
                    ELSE LEGAL_PARCEL_ID END AS parcel_key,
         CASE WHEN state = 'NSW' AND split_part(LEGAL_PARCEL_ID, '/', -1) LIKE 'SP%' THEN split_part(LEGAL_PARCEL_ID, '/', -1)
              WHEN state = 'QLD' AND split_part(LEGAL_PARCEL_ID, '/', 1) = '9999' THEN split_part(LEGAL_PARCEL_ID, '/', -1)
         END AS scheme_key
  FROM read_parquet(getvariable('addresses') || '/state=*/*.parquet', hive_partitioning = true)
  WHERE state = st AND LEGAL_PARCEL_ID IS NOT NULL
),
p AS (SELECT * FROM parcel_gnaf_key WHERE state = st),
by_parcel AS (
  SELECT a.state, a.address_id, p.parcel_id, 'parcel' AS match
  FROM a JOIN p ON a.parcel_key = p.parcel_key
)
SELECT * FROM by_parcel
UNION ALL
SELECT a.state, a.address_id, p.parcel_id, 'scheme'
FROM (SELECT * FROM a WHERE scheme_key IS NOT NULL) a
     ANTI JOIN by_parcel b ON a.address_id = b.address_id
     JOIN p ON a.scheme_key = p.scheme_key;

CREATE OR REPLACE VIEW address_parcel_all AS
SELECT * FROM address_parcel('VIC') UNION ALL SELECT * FROM address_parcel('QLD') UNION ALL
SELECT * FROM address_parcel('NSW') UNION ALL SELECT * FROM address_parcel('ACT') UNION ALL
SELECT * FROM address_parcel('TAS');
