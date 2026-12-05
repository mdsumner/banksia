# Addresses

Part of [Australian Open Spatial Data (banksia)](../README.md).

Every address in G-NAF, the Geocoded National Address File: about 16.0
million addresses in every state and territory, from Geoscape Australia's
November 2026 release (GDA2020 edition). One GeoParquet per state, with
G-NAF's own columns (its `ADDRESS_VIEW`), each address at its default geocode
as a point in GDA2020 (EPSG:7844), and the ABS 2026 mesh block G-NAF puts it
in. Linked to the land parcels of banksia's cadastre by the parcel identifier
G-NAF records, computed in place by a DuckDB view rather than stored, and
through its mesh block to every level of banksia's [ABS statistical
areas](../meshblocks/README.md).

Unlike banksia's other datasets, this is one national product, compiled by
Geoscape from the states' and others' data, not harvested from each state's
own service. Every state's file has the same columns.

Code that built this: https://github.com/mdsumner/banksia (MIT). G-NAF
belongs to Geoscape Australia and is licensed by the Commonwealth of Australia
under the Open G-NAF End User Licence Agreement: CC BY 4.0 with one use
restriction (below).

## What is here

    addresses/state=<STATE>/<id>.parquet   one GeoParquet per state (hive-partitioned by state)
    addresses/addresses_core.sql           DuckDB view addresses_core: a few core columns and a one-line address
    addresses/address_parcel.sql           DuckDB macro and view linking each address to its land parcels
    addresses/README.md                    this file
    manifest/harvest.csv                   (at the top of the store) one row per state per harvest

| State | File | Addresses | With a parcel identifier | Size |
|---|---|---|---|---|
| NSW | `addresses/state=NSW/nsw.parquet` | 4,951,388 | 94.8% | 237 MB |
| VIC | `addresses/state=VIC/vic.parquet` | 4,201,193 | 97.8% | 214 MB |
| QLD | `addresses/state=QLD/qld.parquet` | 3,328,715 | 95.5% | 171 MB |
| WA | `addresses/state=WA/wa.parquet` | 1,602,598 | 95.2% | 78 MB |
| SA | `addresses/state=SA/sa.parquet` | 1,167,379 | 95.8% | 68 MB |
| TAS | `addresses/state=TAS/tas.parquet` | 356,277 | 95.1% | 20 MB |
| ACT | `addresses/state=ACT/act.parquet` | 252,143 | 98.2% | 10 MB |
| NT | `addresses/state=NT/nt.parquet` | 114,069 | 95.2% | 5 MB |
| OT | `addresses/state=OT/ot.parquet` | 3,857 | 89.3% | 0.2 MB |

OT is G-NAF's Other Territories: Jervis Bay Territory, Christmas Island and the
Cocos (Keeling) Islands.

Columns, as G-NAF's `address_view.sql` names them: `ADDRESS_DETAIL_PID` (G-NAF's
persistent identifier; unique in every file), `STREET_LOCALITY_PID`,
`LOCALITY_PID`, `BUILDING_NAME`, the lot, flat, level and street number parts,
`STREET_NAME`, `STREET_CLASS_CODE`, `STREET_CLASS_TYPE`, `STREET_TYPE_CODE`,
`STREET_SUFFIX_CODE`, `STREET_SUFFIX_TYPE`, `LOCALITY_NAME`,
`STATE_ABBREVIATION`, `POSTCODE`, `LATITUDE`, `LONGITUDE`, `GEOCODE_TYPE`,
`CONFIDENCE`, `ALIAS_PRINCIPAL`, `PRIMARY_SECONDARY`, `LEGAL_PARCEL_ID`,
`DATE_CREATED`, then `MB_CODE_2026` and `MB_MATCH_CODE` (the address's mesh
block, [below](#addresses-to-statistical-areas)), then `geometry` (the default
geocode) and `geometry_bbox`. Types are G-NAF's own
(`create_tables_ansi.sql`): text, integers, dates, and doubles for the
coordinates.

## Reading it

Everything reads in place. In DuckDB, the core view gives every address a
one-line label. Download `addresses/addresses_core.sql` first:

    SET VARIABLE dest = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses';
    .read addresses_core.sql
    SELECT state, count(*) FROM addresses_core GROUP BY ALL;
    SELECT address, legal_parcel_id FROM addresses_core WHERE state = 'ACT' LIMIT 5;
    -- 4 FUNDER STREET, BRUCE ACT 2617    BELC/BRUC/107/3

The S3 path needs DuckDB's httpfs and, if you have AWS credentials in your
environment, an anonymous secret, as the store is public:

    CREATE SECRET (TYPE s3, KEY_ID '', SECRET '', REGION 'us-west-2', URL_STYLE 'path');

A window, read by its bounding box (only the row groups needed):

    SELECT ADDRESS_DETAIL_PID, STREET_NAME, LOCALITY_NAME, geometry
    FROM read_parquet('https://data.source.coop/mdsumner/banksia/addresses/state=NSW/nsw.parquet')
    WHERE geometry_bbox.xmin > 151.15 AND geometry_bbox.xmax < 151.26
      AND geometry_bbox.ymin > -33.91 AND geometry_bbox.ymax < -33.82;

GDAL:

    gdal vector filter --bbox 149.12,-35.29,149.14,-35.27 \
      /vsicurl/https://data.source.coop/mdsumner/banksia/addresses/state=ACT/act.parquet civic.gpkg

R:

    library(gdalraster)
    v <- new(GDALVector, "/vsicurl/https://data.source.coop/mdsumner/banksia/addresses/state=ACT/act.parquet")
    v$setSpatialFilterRect(c(149.12, -35.29, 149.14, -35.27))
    d <- v$fetch(-1)

## Addresses to parcels

G-NAF records, for most addresses, the parcel the address is on as the state's
land registry writes it (`LEGAL_PARCEL_ID`). Each state writes it differently,
and each rewrites to the identifiers in banksia's cadastre by one rule.
`address_parcel.sql` holds the rules as DuckDB views and a macro, read in place, so the
link is always between the current files and nothing has to be kept in step:

    SET VARIABLE addresses = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses';
    SET VARIABLE cadastre  = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/cadastre';
    .read address_parcel.sql
    SELECT match, count(*) FROM address_parcel('ACT') GROUP BY ALL;

`address_parcel('<state>')` is a table macro that reads only that state's two
files (about 5 seconds for the ACT over S3); the view `address_parcel_all` is
every state at once.

| State | G-NAF writes | The cadastre's field |
|---|---|---|
| VIC | `355\PS804340` | `parcel_spi`, as is |
| QLD | `83/RP12508` | `lot` / `plan` |
| NSW | `43/803853`, `9/1/8526`, `100/SP103120` | `lotidstring` without `DP` and the empty section (`43//DP803853`) |
| ACT | `BELC/MACQ/1/24` (and sometimes a unit) | district / division / section / block, short names |
| TAS | `188844/2` | title `VOLUME` / `FOLIO` |

Each has a row for each address and parcel linked (`state`, `address_id`,
`parcel_id`), with `match`:

- `parcel`: the identifier names the parcel. An identifier can name several
  parcels, a parcel in several parts (QLD, TAS).
- `scheme`: the address is a unit of a strata or community scheme whose units
  are not in the cadastre as parcels (NSW strata plans: G-NAF writes
  `<lot>/SP<n>`; QLD schemes: G-NAF writes lot `9999`). It is linked to the
  scheme's land: NSW's strata plan footprint (`//SP<n>`), QLD's base parcel
  (`is_base`, usually lot 0). One parcel.

Of the addresses with an identifier, measured with G-NAF November 2026 and
the cadastre of 2026-11-30:

| State | Linked | By parcel | By scheme |
|---|---|---|---|
| VIC | 99.6% | 99.6% | |
| ACT | 99.3% | 99.3% | |
| QLD | 99.2% | 96.7% | 2.5% |
| TAS | 98.7% | 98.7% | |
| NSW | 97.7% | 71.8% | 25.9% |

SA, WA, NT and OT have addresses and identifiers, but no cadastre here (it is
not openly licensed).

Addresses with no identifier, or one that matches nothing, can be linked by
location, to the parcel the address falls in. For the ACT, 5,712 of its 6,295
unlinked addresses fall in a parcel (6,906 pairs: where blocks overlap, an
address falls in more than one):

    INSTALL spatial; LOAD spatial;
    WITH a AS (SELECT ADDRESS_DETAIL_PID AS address_id, geometry
               FROM read_parquet(getvariable('addresses') || '/state=ACT/*.parquet')),
         p AS (SELECT CAST(BLOCK_KEY AS VARCHAR) AS parcel_id, geometry
               FROM read_parquet(getvariable('cadastre') || '/state=ACT/*.parquet')),
         unlinked AS (SELECT * FROM a ANTI JOIN address_parcel('ACT') USING (address_id))
    SELECT u.address_id, p.parcel_id FROM unlinked u JOIN p ON ST_Within(u.geometry, p.geometry);

For a large state, filter both sides to a window by `geometry_bbox` first.

## Addresses to statistical areas

G-NAF puts every address in a mesh block of the ABS's Australian Statistical
Geography Standard, Edition 4 (2026): the smallest area the ABS defines. The
files carry it: `MB_CODE_2026` (`mb_code` in the core view), with
`MB_MATCH_CODE` (`mb_match_code`) saying how G-NAF allocated it. Join it to
banksia's [mesh blocks](../meshblocks/README.md), whose rows hold the code and
name of every larger area, and an address has its SA1, SA2, SA3, SA4 and
Greater Capital City Statistical Area with no geometry read. Download
`meshblocks/meshblocks_core.sql` as well:

    SET VARIABLE addresses  = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses';
    SET VARIABLE meshblocks = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/meshblocks';
    .read addresses_core.sql
    .read meshblocks_core.sql
    SELECT a.address, m.mb_category, m.sa1_code, m.sa2_name, m.sa3_name, m.gccsa_name
    FROM addresses_core a JOIN meshblocks_core m USING (mb_code)
    WHERE a.state = 'TAS' AND m.state = 'TAS'
      AND a.address = '9 ELIZABETH STREET, HOBART TAS 7000';
    -- Commercial  60105102720  Hobart  Hobart Inner  Greater Hobart

Every address, by capital city and the rest of each state (principal
addresses only: an alias is another way of writing one; about 13 s over S3):

    SELECT m.gccsa_name, count(*) AS addresses
    FROM addresses_core a JOIN meshblocks_core m USING (mb_code)
    WHERE a.alias_principal = 'P'
    GROUP BY ALL ORDER BY addresses DESC;

Greater Melbourne 2,902,693, Greater Sydney 2,819,921, Rest of NSW 1,841,151,
Rest of Qld 1,690,399, Greater Brisbane 1,417,259, Greater Perth 1,169,725 ...
Other Territories 3,817. For one state, filter both sides (`a.state = 'ACT'
AND m.state = 'ACT'`) and each reads only that state's file: the ACT's SA2s
with the most addresses are Belconnen 7,254, Phillip 7,234 and Braddon 6,881
(about 4 s). An address is a place G-NAF records, each unit of a building
counted: not a dwelling or a household.

How G-NAF allocated the mesh block, and how often the address's point (its
default geocode) lies in that mesh block, measured over all 15,977,619
addresses against banksia's mesh blocks:

| `MB_MATCH_CODE` | G-NAF's meaning | Addresses | Point in that mesh block |
|---|---|---|---|
| 1 | parcel level, within one mesh block | 15,587,987 (97.6%) | 99.96% |
| 2 | gap geocoded (placed between known numbers), within one mesh block | 106,636 (0.7%) | 99.99% |
| 3 | the street's point, within one mesh block | 63,017 (0.4%) | 99.85% |
| 4 | the street's point, over several mesh blocks: low confidence | 212,373 (1.3%) | 99.00% |
| 5 | the locality's point, over several mesh blocks: very low confidence | 7,606 (0.05%) | 99.65% |

At codes 4 and 5 the point is itself only the street's or the locality's, so
agreeing with it says little: G-NAF chose one of the several mesh blocks the
address could be in. Keep `MB_MATCH_CODE` 1 to 3 where that matters; in every
state at least 98.1% of addresses are (OT 94.2%). Where the point falls in
another mesh block (6,147 addresses) it is at the edge: of those at parcel
level, half are within about 7 m of G-NAF's mesh block. 1,645 points fall in
no mesh block. Every code is a mesh block with geometry in banksia's file for
the address's own state.

G-NAF also links addresses to the 2021 mesh blocks (the 2021 Census's); those
are not here.

## What the harvest did and did not do

- G-NAF's own `address_view.sql`, run as it ships with each release, on that
  state's tables, read with the types G-NAF's own `create_tables_ansi.sql`
  gives them (the harvest checks each file's columns against it). The view
  keeps addresses with `CONFIDENCE` > -1: those at least one current source
  confirms. That leaves out about 1.06 million addresses no current source
  confirms (17.0 million rows in `ADDRESS_DETAIL`, 16.0 million here). Each
  state's count is checked against its `ADDRESS_DETAIL` rows with
  `CONFIDENCE` > -1 (`manifest/harvest.csv`).
- Principal and alias addresses both, as G-NAF's view gives them
  (`ALIAS_PRINCIPAL` P or A; an alias is the same place written another way).
- One point per address, the default geocode (`GEOCODE_TYPE` says what kind:
  a property centroid, a building, a frontage). G-NAF's other geocodes
  (`ADDRESS_SITE_GEOCODE`) and its other tables (street and locality aliases,
  locality points, the 2016 and 2021 mesh blocks) are not here.
- Two columns beyond G-NAF's view: each address's 2026 mesh block
  (`MB_CODE_2026`) and how G-NAF allocated it (`MB_MATCH_CODE`), from G-NAF's
  `ADDRESS_MESH_BLOCK_2026` and `MB_2026` tables (their current rows). G-NAF's
  `create_tables_ansi.sql` does not yet define these two tables, so the
  harvest reads them with their files' column names, as text and dates. Every
  address has one, and only one: each state's rows and distinct
  `ADDRESS_DETAIL_PID` stay equal (`manifest/harvest.csv`).
- The GDA2020 edition, so no transformation: `LONGITUDE` and `LATITUDE` are
  the point.
- The address label in `addresses_core` is banksia's composition of G-NAF's
  parts, not a G-NAF field.
- G-NAF is released quarterly (February, May, August, November).
  `R/gnaf_download.R` finds the current release through data.gov.au and the
  monthly refresh harvests it.

## Maps and catalogue

- Map tiles: `pmtiles/addresses/<id>.pmtiles` at the top of the store, one per
  state file, from zoom 14 (layer `addresses`: `state`, `address_id`,
  `address`, `legal_parcel_id`). The STAC collection's style
  (`stac/addresses/styles/default.json`) draws every state's tiles at once.
- STAC: `stac/addresses/collection.json`, one item per state file with its
  columns, row count, size and sha256; the parcel link as an asset.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=addresses

## Licence and attribution

Incorporates or developed using G-NAF © [Geoscape
Australia](https://geoscape.com.au/legal/data-copyright-and-disclaimer/)
licensed by the Commonwealth of Australia under the [Open Geo-coded National
Address File (G-NAF) End User Licence
Agreement](https://data.gov.au/data/dataset/geocoded-national-address-file-g-naf/resource/09f74802-08b1-4214-a6ea-3591b2753d30).

The licence is CC BY 4.0 with one restriction, which passes to anyone using
these files: G-NAF must not be used to generate an address or a compilation of
addresses for the sending of mail unless each address to be used has been
verified as able to receive mail by reference to a source other than G-NAF
(see the [fact
sheet](https://data.gov.au/data/dataset/geocoded-national-address-file-g-naf/resource/9a8f6baa-f790-49a0-84b1-3cb39a6a1b88)).

The parcel identifiers link to banksia's cadastre, which keeps its custodians'
licences: see [`cadastre/README.md`](../cadastre/README.md).

No one named here endorses this collection or any use of it.
