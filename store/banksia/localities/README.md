# Suburbs and localities

Part of [Australian Open Spatial Data (banksia)](../README.md).

Every gazetted locality (suburb or town) in Australia: 15,669 localities in
15,787 polygons, from the Localities theme of Geoscape Australia's
Administrative Boundaries, November 2026 release (GDA2020 edition). One
GeoParquet per state, with Geoscape's own columns, in GDA2020 (EPSG:7844).

Each locality's id is G-NAF's: `LOC_PID` here is `LOCALITY_PID` in banksia's
[addresses](../addresses/README.md), so an address finds its locality by a
plain join, no geometry needed.

Like the addresses, this is one national product, compiled by Geoscape from
the states' gazetted boundaries, not harvested from each state's own service.
Every state's file has the same columns. Local government areas, from the
same release, are banksia's [lgas](../lgas/README.md).

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to Geoscape Australia and is licensed by the Commonwealth of Australia
under CC BY 4.0 (below).

## What is here

    localities/state=<STATE>/<id>.parquet   one GeoParquet per state (hive-partitioned by state)
    localities/localities_core.sql          DuckDB view localities_core: the columns named plainly
    localities/README.md                    this file
    manifest/harvest.csv                    (at the top of the store) one row per state per harvest

| State | File | Localities | Polygons | Size |
|---|---|---|---|---|
| NSW | `localities/state=NSW/nsw.parquet` | 4,607 | 4,611 | 57 MB |
| QLD | `localities/state=QLD/qld.parquet` | 3,252 | 3,308 | 14 MB |
| VIC | `localities/state=VIC/vic.parquet` | 2,973 | 2,973 | 20 MB |
| SA | `localities/state=SA/sa.parquet` | 1,895 | 1,899 | 14 MB |
| WA | `localities/state=WA/wa.parquet` | 1,713 | 1,753 | 22 MB |
| TAS | `localities/state=TAS/tas.parquet` | 777 | 783 | 27 MB |
| NT | `localities/state=NT/nt.parquet` | 307 | 314 | 1 MB |
| ACT | `localities/state=ACT/act.parquet` | 140 | 140 | 0.3 MB |
| OT | `localities/state=OT/ot.parquet` | 5 | 6 | 0.4 MB |

OT is the Other Territories: Jervis Bay Territory, Christmas Island and the
Cocos (Keeling) Islands.

Columns, as Geoscape names them: `LC_PLY_PID` (the polygon; unique in every
file), `LOC_PID` (the locality), `DT_CREATE` (date), `LOC_NAME`, `LOC_CLASS`
(Gazetted Locality, or District for the ACT's districts), `STATE`, then
`geometry` and `geometry_bbox`. The core view names them `polygon_id`,
`locality_id`, `locality_name`, `locality_class` and `state`.

## Reading it

GeoParquet 1.1, rows sorted by bounding box, with a covering bbox column
(`geometry_bbox`), so a spatial filter reads only the row groups it needs.

DuckDB, one locality:

    INSTALL httpfs; LOAD httpfs;
    SELECT LOC_PID, LOC_NAME, LOC_CLASS
    FROM read_parquet('https://data.source.coop/mdsumner/banksia/localities/state=VIC/vic.parquet')
    WHERE LOC_NAME = 'Fitzroy North';

The core view. Download `localities/localities_core.sql` first; it reads the
files in place:

    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SET VARIABLE dest = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/localities';
    .read localities_core.sql
    SELECT state, count(DISTINCT locality_id) FROM localities_core GROUP BY ALL ORDER BY ALL;

If you have AWS credentials in your environment, add an anonymous secret
first, as the store is public:

    CREATE SECRET (TYPE s3, KEY_ID '', SECRET '', REGION 'us-west-2', URL_STYLE 'path');

GDAL, R and Python read these files the same way as the cadastre's; see
[the cadastre README](../cadastre/README.md#reading-it) for examples.

## Addresses and parcels to localities

Addresses join to their locality by id. With the core view read as above,
Victoria's addresses per locality:

    SELECT l.locality_name, count(*) AS addresses
    FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses/state=VIC/*.parquet') a
    JOIN (SELECT DISTINCT locality_id, locality_name FROM localities_core WHERE state = 'VIC') l
      ON l.locality_id = a.LOCALITY_PID
    GROUP BY ALL ORDER BY addresses DESC LIMIT 5;

(Melbourne 138,724, Southbank 53,808, Docklands 33,763, Tarneit 32,733,
Reservoir 30,347.) Of G-NAF's 15,977,619 addresses all but 59 carry a
`LOCALITY_PID` that is here (the 59, in SA and the NT, have older numeric
ids); in Victoria, 99.97% of addresses fall inside the polygon of the locality
G-NAF gives them.

Anything else finds its locality by location. Land parcels (banksia's
[cadastre](../cadastre/README.md)) by a point inside each, for the ACT, with
DuckDB's spatial extension (`INSTALL spatial; LOAD spatial;`):

    WITH p AS (SELECT CAST(BLOCK_KEY AS VARCHAR) AS parcel_id, ST_PointOnSurface(geometry) AS pt
               FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/cadastre/state=ACT/*.parquet'))
    SELECT p.parcel_id, l.locality_name
    FROM p JOIN (SELECT * FROM localities_core
                 WHERE state = 'ACT' AND locality_class = 'Gazetted Locality') l
      ON ST_Within(p.pt, l.geometry);

138,708 of the ACT's 139,923 parcels are in a suburb; the rest are in its
rural districts, which have none.

## What the harvest did and did not do

- Every locality in the release as Geoscape publishes it, one row per polygon,
  Geoscape's columns and types. A locality with islands is several polygons
  (45 localities; WA's Mardie has 29), so `LOC_PID` repeats there.
- The gazetted localities tile each state without overlap. The ACT's 19
  districts (`LOC_CLASS` District) are localities too, and its suburbs lie
  within them: for a suburb, keep `LOC_CLASS = 'Gazetted Locality'`.
- Read from the release's GDA2020 shapefiles (`R/ab_download.R` copies the
  Localities folder out of the release zip on data.gov.au), already in
  GDA2020: no transformation. Every geometry passes `ST_IsValid`.
- The release also holds wards, electoral, ABS and state boundaries and town
  points; they are not here (yet). Postcodes are not in it: they are on each
  address in G-NAF (`POSTCODE`).
- Released quarterly with G-NAF; a refresh takes the current release.

## Maps and catalogue

- Map tiles: `pmtiles/localities/<id>.pmtiles` at the top of the store, one per
  state, with the core view's columns: layer `localities` from zoom 7, drawn
  in the STAC collection's style (`stac/localities/styles/default.json`).
- STAC: `stac/localities/collection.json`, one item per state file with its
  columns, row count, size and sha256.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=localities

## Licence and attribution

Administrative Boundaries © [Geoscape Australia](https://geoscape.com.au/legal/data-copyright-and-disclaimer/)
licensed by the Commonwealth of Australia under the
[Creative Commons Attribution 4.0 International licence (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).

For this adapted copy (GeoParquet, renamed in the core view), the attribution
Geoscape gives for adapted material: "Incorporates or developed using
Administrative Boundaries © Geoscape Australia licensed by the Commonwealth of
Australia under Creative Commons Attribution 4.0 International licence (CC BY
4.0)." The release's terms also ask that it be used only in ways consistent
with the Australian Privacy Principles (Privacy Act 1988).

Geoscape does not endorse this collection or any use of it.
