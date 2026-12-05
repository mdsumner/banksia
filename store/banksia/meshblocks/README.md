# Mesh Blocks

Part of [Australian Open Spatial Data (banksia)](../README.md).

Every mesh block in Australia: 374,916 areas, 374,803 of them mapped, from the
Australian Bureau of Statistics' Australian Statistical Geography Standard
(ASGS) Edition 4, the areas of the 2026 Census and of the ABS's other
statistics until 2031. One GeoParquet per state (and the Other Territories),
with the ABS's own columns, in GDA2020 (EPSG:7844).

Mesh blocks are the smallest areas of the ASGS: in towns and cities each holds
about 30 to 60 dwellings, and each is given one main land use, its category
(Residential, Commercial, Industrial, Parkland, Education, Hospital/Medical,
Transport, Primary Production, Water, Other). Every other level is built from
whole mesh blocks, so each mesh block carries the codes and names of all the
areas it lies in: a point's mesh block answers which SA1, SA2, SA3, SA4 and
GCCSA it is in, at once.

The ASGS main structure nests: mesh blocks make SA1s, SA1s make SA2s, and so on
up to SA4s and Greater Capital City Statistical Areas, each level made of whole
areas of the level below, every level covering Australia without gaps or
overlaps. banksia has each level as its own dataset, laid out alike:
[SA1](../sa1/README.md), [SA2](../sa2/README.md), [SA3](../sa3/README.md),
[SA4](../sa4/README.md), [GCCSA](../gccsa/README.md).

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to the Commonwealth of Australia (Australian Bureau of Statistics),
under CC BY 4.0 (below).

## What is here

    meshblocks/state=<STATE>/<state>.parquet   one GeoParquet per state (hive-partitioned by state)
    meshblocks/meshblocks_core.sql             DuckDB view meshblocks_core: the columns named plainly
    meshblocks/README.md                       this file
    manifest/harvest.csv                       (at the top of the store) one row per state per harvest

| State | File | Areas | Without geometry | Size |
|---|---|---|---|---|
| NSW | `meshblocks/state=NSW/nsw.parquet` | 114,287 | 9 | 72 MB |
| VIC | `meshblocks/state=VIC/vic.parquet` | 91,340 | 8 | 34 MB |
| QLD | `meshblocks/state=QLD/qld.parquet` | 73,144 | 25 | 27 MB |
| WA | `meshblocks/state=WA/wa.parquet` | 44,085 | 24 | 18 MB |
| SA | `meshblocks/state=SA/sa.parquet` | 28,685 | 15 | 8.2 MB |
| TAS | `meshblocks/state=TAS/tas.parquet` | 13,059 | 18 | 21 MB |
| ACT | `meshblocks/state=ACT/act.parquet` | 6,817 | 2 | 2.5 MB |
| NT | `meshblocks/state=NT/nt.parquet` | 3,363 | 8 | 1.9 MB |
| OT | `meshblocks/state=OT/ot.parquet` | 136 | 4 | 0.5 MB |

OT is the Other Territories: Jervis Bay, Christmas Island, the Cocos (Keeling)
Islands and Norfolk Island. Each state's file also holds a few areas without
geometry, for people the Census counts but cannot place on a map: No usual
address (<state>) and Migratory - Offshore - Shipping (<state>), which for mesh
blocks are by category: NOUSUALRESIDENCE, SHIPPING, MIGRATORY, OFFSHORE, and
one ANTARCTICA (in Tasmania's file). They have codes, used in Census tables, so
they are kept; keep `geometry IS NOT NULL` for a map.

Columns, as the ABS names them: `MB_CODE_2026` (the mesh block, 11 digits; the
first is the state's code), `MB_CATEGORY_2026` (its main land use),
`CHANGE_FLAG_2026` and `CHANGE_LABEL_2026` (against the 2021 edition: 0 No
change, 1 New), `SA1_CODE_2026`, then the code and name of each area it lies in
(SA2, SA3, SA4, GCCSA), `STATE_CODE_2026` and `STATE_NAME_2026`,
`AUS_CODE_2026` and `AUS_NAME_2026`, `AREA_ALBERS_SQKM` (the ABS's area in
square kilometres, in GDA2020 Australian Albers), then `geometry` and
`geometry_bbox`. The core view names them `state` (from the folder), `mb_code`,
`mb_category`, `sa1_code`, `sa2_code`, `sa2_name`, `sa3_code`, `sa3_name`,
`sa4_code`, `sa4_name`, `gccsa_code`, `gccsa_name`, `state_code`, `change` (the
change label), `area_sqkm` and `geometry`, without the edition's year: the next
edition's columns will end in _2031.

## Reading it

GeoParquet 1.1, rows sorted by bounding box, with a covering bbox column
(`geometry_bbox`), so a spatial filter reads only the row groups it needs.

The core view. Download `meshblocks/meshblocks_core.sql` first; it reads the
files in place. With DuckDB's spatial extension:

    INSTALL httpfs; LOAD httpfs; INSTALL spatial; LOAD spatial;
    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SET VARIABLE meshblocks = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/meshblocks';
    .read meshblocks_core.sql

Every level at a point: Melbourne's GPO.

    SELECT mb_code, mb_category, sa1_code, sa2_name, sa3_name, sa4_name, gccsa_name
    FROM meshblocks_core
    WHERE state = 'VIC' AND ST_Contains(geometry, ST_Point(144.9631, -37.8136));

A Commercial mesh block (20664330000) in SA1 20604150306, the SA2 Melbourne CBD
- East, SA3 Melbourne City, SA4 Melbourne - Inner, Greater Melbourne (about 6 s
over S3).

Australia by land use, from the ABS's areas alone (no geometry read):

    SELECT mb_category, count(*) AS mesh_blocks, round(sum(area_sqkm)) AS km2
    FROM meshblocks_core WHERE geometry IS NOT NULL
    GROUP BY ALL ORDER BY km2 DESC;

Primary Production 5,905,352 km2 in 19,323 mesh blocks; Other 1,055,421;
Parkland 646,073; Water 41,978; Residential 33,572 km2 in 248,975 mesh blocks:
two thirds of the mesh blocks, under half a percent of the land.

Tasmania's addresses (banksia's [addresses](../addresses/README.md), G-NAF) by
the land use of their mesh block. Each address carries the 2026 mesh block
G-NAF allocates it (`MB_CODE_2026`), so this is a join by code, no geometry
read (principal addresses only: an alias is another way of writing one):

    SELECT m.mb_category, count(*) AS addresses
    FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses/state=TAS/*.parquet') a
    JOIN meshblocks_core m ON m.mb_code = a.MB_CODE_2026
    WHERE m.state = 'TAS' AND a.ALIAS_PRINCIPAL = 'P'
    GROUP BY ALL ORDER BY addresses DESC;

Residential 281,361, Primary Production 23,661, Other 20,701, Commercial
11,210, Parkland 4,707, Industrial 4,381 ... (about 2 s over S3). Across
Australia, G-NAF's mesh block is the one the address's point falls in for
99.95% of addresses; the addresses README has the detail, and the match code
that says how confident each allocation is. For points of your own, test
them against the mesh blocks (`ST_Within`).

Each view reads its own variable (`meshblocks` here) and, if that is not set,
`dest`. A view reads its variable when it is queried, not when it is made, so
to use several levels in one session (a point's mesh block, then its SA2's row)
set each level's variable to its folder and read each level's view.

If you have AWS credentials in your environment, add an anonymous secret first,
as the store is public:

    CREATE SECRET (TYPE s3, KEY_ID '', SECRET '', REGION 'us-west-2', URL_STYLE 'path');

GDAL, R and Python read these files the same way as the cadastre's; see [the
cadastre README](../cadastre/README.md#reading-it) for examples. Census counts
are not here: the ABS publishes them separately (DataPacks, TableBuilder),
keyed by these codes.

## What the harvest did and did not do

- Every area of the level as the ABS publishes it, with the ABS's columns and
  types, read from its Main Structure and Greater Capital City Statistical Areas
  GeoPackage (GDA2020, every level in one file, layer `MB_2026_AUST_GDA2020`),
  split by `STATE_CODE_2026`. `R/asgs_download.R` finds the file among the links
  of the edition's digital boundary files page.
- Polygons are written as multipolygons (mesh blocks are single polygons in the
  GeoPackage). The one area of each level outside every state (Outside Australia,
  code Z..., no geometry) is left out.
- The ABS publishes Edition 4 in GDA2020, and the coordinates are kept as they
  are: no transformation. Mesh block edges, and so every level's, follow the
  states' road centrelines and parcel boundaries: in 1.3 km windows at the
  centres of Hobart, Melbourne, Sydney and Brisbane, the median mesh block vertex
  lies 2 to 4 cm from a road centreline in banksia's [roads](../roads/README.md),
  and 94 to 97% of vertices lie within 1 m of a road centreline or a parcel
  boundary in banksia's [cadastre](../cadastre/README.md) (Canberra 70%,
  Launceston 77%, Ballarat 95%).
- An ASGS edition is fixed for five years (Edition 4: July 2026 to June 2031; the
  Main Structure and GCCSAs were released on 22 July 2026), and the ABS corrects
  it in place now and then; a refresh takes the current file. The ABS's other
  structures are not here: the Indigenous Structure; its copies of non-ABS areas
  (local government areas, suburbs and localities, postal areas, electoral
  divisions, destination zones: banksia's [localities](../localities/README.md)
  and [LGAs](../lgas/README.md) come from Geoscape's Administrative Boundaries);
  and the structures still to be released (Remoteness Areas, Significant Urban
  Areas, Urban Centres and Localities).

## Maps and catalogue

- Map tiles: `pmtiles/meshblocks/<state>.pmtiles` at the top of the store, one
  per file, with the core view's columns (the areas with geometry): layer
  `meshblocks` from zoom 10 to 14, coloured by category
  (`stac/meshblocks/styles/default.json`).
- STAC: `stac/meshblocks/collection.json`, one item per file with its columns, row count, size and sha256.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=meshblocks

## Licence and attribution

The ASGS digital boundaries are © Commonwealth of Australia (Australian Bureau
of Statistics), licensed under the [Creative Commons Attribution 4.0
International licence (CC BY
4.0)](https://creativecommons.org/licenses/by/4.0/). Attribute them to the
Australian Bureau of Statistics, as Australian Statistical Geography Standard
(ASGS) Edition 4, July 2026 - June 2031. This copy is adapted (GeoParquet, one
file per state, renamed in the core view).

The ABS does not endorse this collection or any use of it.
