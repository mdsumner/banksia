# Local government areas

Part of [Australian Open Spatial Data (banksia)](../README.md).

Every local government area (council) in Australia, and the unincorporated
areas: 564 LGAs in 2,210 polygons, from the Local Government Areas theme of
Geoscape Australia's Administrative Boundaries, November 2026 release (GDA2020
edition). One GeoParquet per state, with Geoscape's own columns, in GDA2020
(EPSG:7844). With them, the links between LGAs and localities: which LGAs
each locality is in.

Like the addresses, this is one national product, compiled by Geoscape from
the states' boundaries, not harvested from each state's own service. Every
state's file has the same columns. Localities (suburbs and towns), from the
same release, are banksia's [localities](../localities/README.md).

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to Geoscape Australia and is licensed by the Commonwealth of Australia
under CC BY 4.0 (below).

## What is here

    lgas/state=<STATE>/<id>.parquet   one GeoParquet per state (hive-partitioned by state)
    lgas/lgas_core.sql                DuckDB view lgas_core: the columns named plainly
    lgas/lga_locality.csv             the LGA-locality links, every state in one table
    lgas/README.md                    this file
    manifest/harvest.csv              (at the top of the store) one row per state per harvest

| State | File | LGAs | Polygons | Size |
|---|---|---|---|---|
| WA | `lgas/state=WA/wa.parquet` | 137 | 201 | 4 MB |
| NSW | `lgas/state=NSW/nsw.parquet` | 132 | 198 | 21 MB |
| VIC | `lgas/state=VIC/vic.parquet` | 87 | 92 | 8 MB |
| QLD | `lgas/state=QLD/qld.parquet` | 78 | 210 | 4 MB |
| SA | `lgas/state=SA/sa.parquet` | 74 | 173 | 12 MB |
| TAS | `lgas/state=TAS/tas.parquet` | 29 | 533 | 25 MB |
| NT | `lgas/state=NT/nt.parquet` | 25 | 800 | 2 MB |
| OT | `lgas/state=OT/ot.parquet` | 2 | 3 | 0.2 MB |

The ACT has no LGAs: its government is also its council. OT here is
Christmas Island and the Cocos (Keeling) Islands, each a shire; Jervis Bay
Territory has none. Unincorporated areas are LGAs here, named so: NSW's
Unincorporated Far West, Lord Howe Island, Sydney Harbour and Botany Bay
areas, SA's Pastoral Unincorporated Area and Torrens Island, Victoria's
alpine resorts and islands, and the NT's Un-Incorporated areas. An LGA with
islands is many polygons (East Arnhem Region 364).

Columns, as Geoscape names them: `LG_PLY_PID` (the polygon; unique in every
file), `LGA_PID` (the LGA), `DT_CREATE` (date), `LGA_NAME` (Brisbane City),
`ABB_NAME` (Brisbane), `STATE`, then `geometry` and `geometry_bbox`. The core
view names them `polygon_id`, `lga_id`, `lga_name`, `lga_short_name` and
`state`.

`lga_locality.csv`: `STATE`, `LG_LOC_PID` (the link), `DT_CREATE`, `LGA_PID`,
`LOC_PID`, one row per LGA and locality that meet: 16,770 links for 15,520
localities, of which 1,163 are in more than one LGA. `LOC_PID` is the
locality's id in banksia's localities and G-NAF's `LOCALITY_PID`.

## Reading it

GeoParquet 1.1, rows sorted by bounding box, with a covering bbox column
(`geometry_bbox`), so a spatial filter reads only the row groups it needs.

The core view. Download `lgas/lgas_core.sql` first; it reads the files in
place:

    INSTALL httpfs; LOAD httpfs;
    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SET VARIABLE dest = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/lgas';
    .read lgas_core.sql
    SELECT state, count(DISTINCT lga_id) FROM lgas_core GROUP BY ALL ORDER BY ALL;

If you have AWS credentials in your environment, add an anonymous secret
first, as the store is public:

    CREATE SECRET (TYPE s3, KEY_ID '', SECRET '', REGION 'us-west-2', URL_STYLE 'path');

GDAL, R and Python read these files the same way as the cadastre's; see
[the cadastre README](../cadastre/README.md#reading-it) for examples.

## Places to LGAs

G-NAF does not record an address's LGA, so it is found by location. Victoria's
addresses (banksia's [addresses](../addresses/README.md)), with DuckDB's
spatial extension (`INSTALL spatial; LOAD spatial;`):

    WITH a AS (SELECT ADDRESS_DETAIL_PID AS address_id, geometry
               FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses/state=VIC/*.parquet')),
         g AS (SELECT LGA_PID, LGA_NAME, geometry
               FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/lgas/state=VIC/*.parquet'))
    SELECT a.address_id, g.LGA_PID, g.LGA_NAME
    FROM a JOIN g ON ST_Within(a.geometry, g.geometry);

4,201,183 of Victoria's 4,201,193 addresses are in an LGA (about 30 seconds
over S3). Over every state,
all addresses are in one but the ACT's (no LGAs), Jervis Bay's (none) and 271
others on the coast or offshore. Parcels and zones find theirs the same way,
by a point inside each.

The links give a locality's LGAs without geometry. Queensland localities in
more than one LGA:

    WITH k AS (SELECT * FROM read_csv('https://data.source.coop/mdsumner/banksia/lgas/lga_locality.csv')),
         loc AS (SELECT DISTINCT LOC_PID, LOC_NAME FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/localities/state=*/*.parquet', hive_partitioning = false)),
         lga AS (SELECT DISTINCT LGA_PID, LGA_NAME FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/lgas/state=*/*.parquet', hive_partitioning = false))
    SELECT k.STATE, k.LOC_PID, loc.LOC_NAME, string_agg(lga.LGA_NAME, '; ' ORDER BY lga.LGA_NAME) AS lgas
    FROM k JOIN loc USING (LOC_PID) JOIN lga USING (LGA_PID)
    WHERE k.STATE = 'QLD'
    GROUP BY k.STATE, k.LOC_PID, loc.LOC_NAME HAVING count(*) > 1
    ORDER BY loc.LOC_NAME;

Group by `LOC_PID`, not the name: a state can have two localities of one name
in different LGAs.

## What the harvest did and did not do

- Every LGA in the release as Geoscape publishes it, one row per polygon,
  Geoscape's columns and types.
- Read from the release's GDA2020 shapefiles (`R/ab_download.R` copies the
  Local Government Areas folder out of the release zip on data.gov.au),
  already in GDA2020: no transformation. Every geometry passes `ST_IsValid`.
  The links are the release's per-state `<st>_lga_locality.dbf` tables in one
  CSV, with the state from each file's name.
- Wards (an LGA's divisions), electoral, ABS and state boundaries and town
  points are also in the release; they are not here (yet).
- Released quarterly with G-NAF; a refresh takes the current release.

## Maps and catalogue

- Map tiles: `pmtiles/lgas/<id>.pmtiles` at the top of the store, one per state,
  with the core view's columns: layer `lgas` from zoom 4, drawn in the STAC
  collection's style (`stac/lgas/styles/default.json`).
- STAC: `stac/lgas/collection.json`, one item per state file with its columns,
  row count, size and sha256; the links are its `lga_locality` asset.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=lgas

## Licence and attribution

Administrative Boundaries © [Geoscape Australia](https://geoscape.com.au/legal/data-copyright-and-disclaimer/)
licensed by the Commonwealth of Australia under the
[Creative Commons Attribution 4.0 International licence (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).

For this adapted copy (GeoParquet, renamed in the core view, the link tables
joined), the attribution Geoscape gives for adapted material: "Incorporates or
developed using Administrative Boundaries © Geoscape Australia licensed by the
Commonwealth of Australia under Creative Commons Attribution 4.0 International
licence (CC BY 4.0)." The release's terms also ask that it be used only in
ways consistent with the Australian Privacy Principles (Privacy Act 1988).

Geoscape does not endorse this collection or any use of it.
