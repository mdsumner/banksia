# Statistical Areas Level 2 (SA2)

Part of [Australian Open Spatial Data (banksia)](../README.md).

Every SA2 in Australia: 2,570 areas, 2,552 of them mapped, from the Australian
Bureau of Statistics' Australian Statistical Geography Standard (ASGS) Edition
4, the areas of the 2026 Census and of the ABS's other statistics until 2031.
One GeoParquet per state (and the Other Territories), with the ABS's own
columns, in GDA2020 (EPSG:7844).

SA2s are the ABS's main areas for statistics below the state: 3,000 to 25,000
people each (about 10,000 on average), a suburb, or a country town and its
surrounds, named for them; made of whole SA1s. The ABS's regional population
estimates are by SA2.

The ASGS main structure nests: mesh blocks make SA1s, SA1s make SA2s, and so on
up to SA4s and Greater Capital City Statistical Areas, each level made of whole
areas of the level below, every level covering Australia without gaps or
overlaps. banksia has each level as its own dataset, laid out alike: [Mesh
blocks](../meshblocks/README.md), [SA1](../sa1/README.md),
[SA3](../sa3/README.md), [SA4](../sa4/README.md), [GCCSA](../gccsa/README.md).

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to the Commonwealth of Australia (Australian Bureau of Statistics),
under CC BY 4.0 (below).

## What is here

    sa2/state=<STATE>/<state>.parquet          one GeoParquet per state (hive-partitioned by state)
    sa2/sa2_core.sql                           DuckDB view sa2_core: the columns named plainly
    sa2/README.md                              this file
    manifest/harvest.csv                       (at the top of the store) one row per state per harvest

| State | File | Areas | Without geometry | Size |
|---|---|---|---|---|
| NSW | `sa2/state=NSW/nsw.parquet` | 669 | 2 | 16 MB |
| VIC | `sa2/state=VIC/vic.parquet` | 566 | 2 | 7.2 MB |
| QLD | `sa2/state=QLD/qld.parquet` | 562 | 2 | 5.9 MB |
| WA | `sa2/state=WA/wa.parquet` | 279 | 2 | 4.7 MB |
| SA | `sa2/state=SA/sa.parquet` | 181 | 2 | 2.1 MB |
| ACT | `sa2/state=ACT/act.parquet` | 136 | 2 | 0.4 MB |
| TAS | `sa2/state=TAS/tas.parquet` | 101 | 2 | 9.6 MB |
| NT | `sa2/state=NT/nt.parquet` | 70 | 2 | 0.8 MB |
| OT | `sa2/state=OT/ot.parquet` | 6 | 2 | 0.4 MB |

OT is the Other Territories: Jervis Bay, Christmas Island, the Cocos (Keeling)
Islands and Norfolk Island. Each state's file also holds a few areas without
geometry, for people the Census counts but cannot place on a map: No usual
address (<state>) and Migratory - Offshore - Shipping (<state>). They have
codes, used in Census tables, so they are kept; keep `geometry IS NOT NULL` for
a map.

Columns, as the ABS names them: `SA2_CODE_2026` (the SA2, 9 digits: state 1,
SA4 2, SA3 2, SA2 4), `SA2_NAME_2026`, `CHANGE_FLAG_2026` and
`CHANGE_LABEL_2026` (against the 2021 edition: 0 No change, 1 New, 2 Code
change, 3 Name change), then the code and name of each area it lies in (SA3,
SA4, GCCSA), `STATE_CODE_2026` and `STATE_NAME_2026`, `AUS_CODE_2026` and
`AUS_NAME_2026`, `AREA_ALBERS_SQKM` (the ABS's area in square kilometres, in
GDA2020 Australian Albers), then `geometry` and `geometry_bbox`. The core view
names them `state` (from the folder), `sa2_code`, `sa2_name`, `sa3_code`,
`sa3_name`, `sa4_code`, `sa4_name`, `gccsa_code`, `gccsa_name`, `state_code`,
`change` (the change label), `area_sqkm` and `geometry`, without the edition's
year: the next edition's columns will end in _2031.

## Reading it

GeoParquet 1.1, rows sorted by bounding box, with a covering bbox column
(`geometry_bbox`), so a spatial filter reads only the row groups it needs.

The core view. Download `sa2/sa2_core.sql` first; it reads the files in place.
With DuckDB's spatial extension:

    INSTALL httpfs; LOAD httpfs; INSTALL spatial; LOAD spatial;
    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SET VARIABLE sa2 = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/sa2';
    .read sa2_core.sql

The SA2 at a point: Hobart's GPO.

    SELECT sa2_code, sa2_name, sa3_name, round(area_sqkm, 1) AS km2
    FROM sa2_core
    WHERE state = 'TAS' AND ST_Contains(geometry, ST_Point(147.3272, -42.8826));

601051027 Hobart, in Hobart Inner, 6.6 km2.

What changed since the 2021 edition:

    SELECT change, count(*) AS sa2s FROM sa2_core GROUP BY ALL ORDER BY sa2s DESC;

No change 2,288, New 184, Code change 72, Name change 26.

Each view reads its own variable (`sa2` here) and, if that is not set, `dest`.
A view reads its variable when it is queried, not when it is made, so to use
several levels in one session (a point's mesh block, then its SA2's row) set
each level's variable to its folder and read each level's view.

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
  GeoPackage (GDA2020, every level in one file, layer `SA2_2026_AUST_GDA2020`),
  split by `STATE_CODE_2026`. `R/asgs_download.R` finds the file among the links
  of the edition's digital boundary files page.
- Polygons are written as multipolygons. The one area of each level outside every
  state (Outside Australia, code Z..., no geometry) is left out.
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

- Map tiles: `pmtiles/sa2/<state>.pmtiles` at the top of the store, one per file,
  with the core view's columns (the areas with geometry): layer `sa2` from zoom 5
  to 12, outlined, filled lightly by state (`stac/sa2/styles/default.json`).
- STAC: `stac/sa2/collection.json`, one item per file with its columns, row count, size and sha256.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=sa2

## Licence and attribution

The ASGS digital boundaries are © Commonwealth of Australia (Australian Bureau
of Statistics), licensed under the [Creative Commons Attribution 4.0
International licence (CC BY
4.0)](https://creativecommons.org/licenses/by/4.0/). Attribute them to the
Australian Bureau of Statistics, as Australian Statistical Geography Standard
(ASGS) Edition 4, July 2026 - June 2031. This copy is adapted (GeoParquet, one
file per state, renamed in the core view).

The ABS does not endorse this collection or any use of it.
