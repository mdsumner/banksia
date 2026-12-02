# Protected areas

Part of [Australian Open Spatial Data (banksia)](../README.md).

Australia's protected areas, on land and at sea: national parks, nature
reserves, Indigenous Protected Areas, conservation covenants on private land,
state and Commonwealth marine parks. 11,567 protected areas in 19,829 polygons,
from CAPAD 2024, the Collaborative Australian Protected Areas Database
(protected areas as at 30 June 2024). One GeoParquet per state, and for
Commonwealth waters and the external territories, with CAPAD's own columns, in
GDA2020 (EPSG:7844).

Like the addresses, this is one national product, not harvested from each
state's own service: the Department of Climate Change, Energy, the Environment
and Water (DCCEEW) compiles it every two years from the state and territory
conservation agencies, Indigenous Protected Area managers and private
conservation organisations. Every file has the same columns.

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to the Commonwealth of Australia and the agencies that supply it, under
CC BY 4.0 (below).

## What is here

    protected/state=<STATE>/<id>.parquet   one GeoParquet per CAPAD state (hive-partitioned by state)
    protected/protected_core.sql           DuckDB view protected_core: the columns named plainly
    protected/README.md                    this file
    manifest/harvest.csv                   (at the top of the store) one row per state per harvest

| State | File | Protected areas | Polygons | Size |
|---|---|---|---|---|
| TAS | `protected/state=TAS/tas.parquet` | 1,765 | 4,677 | 32 MB |
| QLD | `protected/state=QLD/qld.parquet` | 1,350 | 3,625 | 23 MB |
| VIC | `protected/state=VIC/vic.parquet` | 3,161 | 3,350 | 14 MB |
| SA | `protected/state=SA/sa.parquet` | 2,124 | 2,573 | 11 MB |
| WA | `protected/state=WA/wa.parquet` | 1,933 | 2,455 | 36 MB |
| NSW | `protected/state=NSW/nsw.parquet` | 1,007 | 1,494 | 27 MB |
| COM | `protected/state=COM/com.parquet` | 64 | 1,263 | 6 MB |
| NT | `protected/state=NT/nt.parquet` | 90 | 293 | 1 MB |
| ACT | `protected/state=ACT/act.parquet` | 51 | 76 | 1.5 MB |
| EXT | `protected/state=EXT/ext.parquet` | 20 | 21 | 0.7 MB |
| JBT | `protected/state=JBT/jbt.parquet` | 2 | 2 | 0.2 MB |

The files are CAPAD's `STATE`, which is where a protected area lies, whoever
manages it (Kakadu is NT, Booderee is JBT). Three are not states. COM is the
Commonwealth's marine protected areas, in Commonwealth waters: the Great
Barrier Reef Marine Park (1,049 zones), the 60 Australian Marine Parks, the
Heard Island and McDonald Islands Marine Reserve, the Torres Strait Dugong
Sanctuary and Booderee's waters. EXT is the external territories: Norfolk
Island's national parks and botanic garden, Christmas Island and Pulu Keeling
national parks, and 14 protected areas in the Australian Antarctic Territory.
JBT is Jervis Bay Territory (Booderee). Each state's file holds its own marine
parks, in state waters.

Columns, as CAPAD names them (its [technical specifications](https://www.dcceew.gov.au/environment/land/nrs/science/capad/2024)
define each): `OBJECTID` (the row; unique in the release), `PA_ID` (the
protected area, meant to persist between releases), `PA_PID` (a part or zone
of it), `NAME`, `TYPE` (National Park, Conservation Covenant, Marine Park, ...),
`TYPE_ABBR`, `IUCN` (management category), `NRS_PA` and `NRS_MPA` (in the
national land and marine reserve systems), `GAZ_AREA` and `GIS_AREA`
(hectares), `GAZ_DATE` and `LATEST_GAZ`, `STATE`, `AUTHORITY`, `DATASOURCE`,
`GOVERNANCE`, `COMMENTS`, `ENVIRON` (T, M or B: land, sea, both), `OVERLAP`,
`MGT_PLAN`, `RES_NUMBER`, `ZONE_TYPE` (a marine park zone), `EPBC`,
`LONGITUDE` and `LATITUDE` (a centre), `PA_SYSTEM`, `SHAPE_Length`,
`SHAPE_Area`, then `geometry` and `geometry_bbox`. The core view names them
`object_id`, `pa_id`, `pa_pid`, `name`, `type`, `iucn`, `nrs`, `nrs_mpa`,
`area_ha`, `gazetted`, `authority`, `state`, and spells out `governance`
(government, joint, community, private) and `environment` (terrestrial,
marine, both).

## Overlaps

Protected areas overlap: an Indigenous Protected Area around a national park,
a state marine park inside the Great Barrier Reef Marine Park, a conservation
covenant over a reserve. CAPAD splits each part where it lies over another:
`OVERLAP` 1 is the part that counts, 2 the part beneath a higher-ranked area
(by IUCN category and type; land above sea where they meet). So `PA_PID`
repeats (1,961 parts are split), and a point can be in several rows. For a
place's protected areas, keep every row; for areas without double counting, as
DCCEEW's statistics, keep `OVERLAP` 1.

## Reading it

GeoParquet 1.1, rows sorted by bounding box, with a covering bbox column
(`geometry_bbox`), so a spatial filter reads only the row groups it needs.

The core view. Download `protected/protected_core.sql` first; it reads the
files in place. With DuckDB's spatial extension:

    INSTALL httpfs; LOAD httpfs; INSTALL spatial; LOAD spatial;
    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SET VARIABLE dest = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/protected';
    .read protected_core.sql
    SELECT state, name, type, iucn, governance, overlap
    FROM protected_core
    WHERE ST_Contains(geometry, ST_Point(145.9715, -16.7585));

A point on the reef off Green Island is in two marine parks, the
Commonwealth's Great Barrier Reef Marine Park (COM, overlap 1) and Queensland's
Great Barrier Reef Coast Marine Park beneath it (QLD, overlap 2).

If you have AWS credentials in your environment, add an anonymous secret
first, as the store is public:

    CREATE SECRET (TYPE s3, KEY_ID '', SECRET '', REGION 'us-west-2', URL_STYLE 'path');

GDAL, R and Python read these files the same way as the cadastre's; see
[the cadastre README](../cadastre/README.md#reading-it) for examples.

## Areas

Protected land and sea without double counting, with the view read as above:

    SELECT round(sum(area_ha) FILTER (WHERE nrs IN ('Y', 'I')) / 1e6, 2) AS land_mha,
           round(sum(area_ha) FILTER (WHERE nrs_mpa IN ('Y', 'I')) / 1e6, 2) AS sea_mha
    FROM protected_core WHERE overlap = 1;

437.20 million hectares of sea, DCCEEW's own figure for CAPAD 2024, and
172.94 million hectares of land, 22.5% of Australia: DCCEEW's is 173.53, as
some private protected areas are counted in its statistics but not published
(below). By governance (land): community 85.86 (Indigenous Protected Areas, the
largest), government 66.55, joint 10.52, private 10.01.

## Places in protected areas

Anything with a location finds its protected areas by it. Tasmania's addresses
(banksia's [addresses](../addresses/README.md)) in a national park:

    SELECT p.name, count(*) AS addresses
    FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses/state=TAS/*.parquet') a
    JOIN (SELECT name, geometry FROM protected_core WHERE state = 'TAS' AND type = 'National Park') p
      ON ST_Within(a.geometry, p.geometry)
    GROUP BY ALL ORDER BY addresses DESC LIMIT 5;

(Mount William 23, Mount Field 15, Cradle Mountain-Lake St Clair 9, Freycinet
7, Tasman 3: about 5 seconds over S3; 65 addresses in all.) Parcels and zones
find theirs the same way, by a point inside each.

## What the harvest did and did not do

- Every polygon in the release as CAPAD publishes it, CAPAD's columns and
  types, read from DCCEEW's file geodatabase download (one layer for land and
  sea since 2024; `R/capad_download.R` finds the current release among DCCEEW's
  items on ArcGIS Online, where its Find Environmental Data portal links it).
  18 polygons with curved edges were made straight (GDAL's linear
  approximation). 39 geometries fail `ST_IsValid`: 38 as published (18 in
  Queensland) and one in the NT after the datum shift; they are kept as they
  are.
- CAPAD is published in GDA94. Each state's file was moved to GDA2020 by
  EPSG:8447 (the ICSM conformal + distortion grid): boundaries that follow land
  parcels then match banksia's GDA2020 cadastre to the millimetre (median offset
  0.000 m in NSW, Queensland and Tasmania, against 1.4 m north and 0.5 m east
  before). Beyond the grid, Lord Howe Island (NSW) and Macquarie Island (TAS)
  were moved by EPSG:8048, the 7-parameter conformal transformation; so were the
  COM and EXT files throughout: offshore boundaries defined by coordinates, and
  islands beyond the grid, for which ICSM's choice is the conformal one (Heard
  Island's and the Antarctic areas' coordinates are GDA94 as CAPAD labels them).
  Over the COM file's vertices inside the grid, the two transformations differ
  by 0 mm at the median, 9 cm at the 99th percentile and 0.7 m at most (near
  the Kimberley coast): the most a Commonwealth park's edge can sit from a state
  park's it meets.
- Not every protected area is here. DCCEEW's statistics count private
  agreements whose boundaries are not published: New South Wales's conservation,
  biodiversity stewardship, registered property and Nature Conservation Trust
  agreements, Victoria's conservation covenants and Southern Mallee private
  reserves (about 3,200 areas, 0.6 million hectares).
- CAPAD is a snapshot as at 30 June 2024: areas declared since (10 Indigenous
  Protected Areas by September 2025) are not in it. The next release, as at 30
  June 2026, is in preparation; a refresh takes the current release.

## Maps and catalogue

- Map tiles: `pmtiles/protected/<id>.pmtiles` at the top of the store, one per
  file, with the core view's columns: layer `protected` from zoom 4, coloured
  by governance with marine areas in blue (`stac/protected/styles/default.json`).
- STAC: `stac/protected/collection.json`, one item per file with its columns,
  row count, size and sha256.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=protected

## Licence and attribution

CAPAD is © Commonwealth of Australia (Department of Climate Change, Energy, the
Environment and Water), licensed under the
[Creative Commons Attribution 4.0 International licence (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).
DCCEEW asks that it be cited as "Collaborative Australian Protected Areas
Database (CAPAD) 2024, Commonwealth of Australia 2025", and acknowledged as the
source in any use. The data is supplied to the Commonwealth by the states and
territories, and custodianship rests with those agencies; for a protected
area's current boundary or any gazettal since 30 June 2024, ask the agency that
manages it. This copy is adapted (GeoParquet, GDA2020, renamed in the core
view).

DCCEEW and the supplying agencies do not endorse this collection or any use of
it.
