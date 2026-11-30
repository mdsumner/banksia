# Roads

Part of [Australian Open Spatial Data (banksia)](../README.md).

The road networks that Australia's states and territories publish openly:
Victoria, New South Wales, Queensland, South Australia, Western Australia,
Tasmania and the ACT, and the Northern Territory Government's own roads,
about 4.2 million segments. Each is harvested from its
custodian's public service or bulk file into GeoParquet in GDA2020
(EPSG:7844), one file per state, with the custodian's own fields. A core view
(DuckDB) gives every state the same columns and a common road class.

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to the custodians and keeps their licences (below). The Northern
Territory's full road centrelines carry no stated licence, so NT is only the
roads in the NT Government's care and control, which are openly licensed.

## What is here

    roads/state=<STATE>/<id>.parquet   one GeoParquet per state (hive-partitioned by state)
    roads/roads_core.sql               DuckDB view roads_core: the same columns for every state
    roads/roads_class.csv              the class crosswalk the view uses
    roads/README.md                    this file
    manifest/harvest.csv               (at the top of the store) one row per harvest

| State | File | Segments | Source |
|---|---|---|---|
| NSW | `roads/state=NSW/nsw.parquet` | 1,375,931 | NSW Spatial Services, Transport Theme, RoadSegment |
| VIC | `roads/state=VIC/vic.parquet` | 1,275,318 | Vicmap Transport road centrelines (`open-data-platform:tr_road`) |
| QLD | `roads/state=QLD/qld.parquet` | 565,668 | Queensland roads and tracks |
| SA | `roads/state=SA/sa.parquet` | 447,060 | Department for Infrastructure and Transport, Roads (the GDA2020 copy) |
| TAS | `roads/state=TAS/tas.parquet` | 284,831 | LIST transport segments, via the statewide file in [thelist-opendata](https://source.coop/mdsumner/thelist-opendata) |
| WA | `roads/state=WA/wa.parquet` | 190,136 | Main Roads Western Australia, Road Network |
| ACT | `roads/state=ACT/act.parquet` | 46,456 | ACTmapi road centrelines |
| NT | `roads/state=NT/nt.parquet` | 5,641 | NT Government Controlled Roads (KMZ, 2015) |

4,191,041 segments, harvested 2026-11-30. Each file has the service's own
count at the start of its harvest, with no repeated segment keys.

## Reading it

GeoParquet 1.1, rows sorted by bounding box, with a covering bbox column
(`geometry_bbox`), so a spatial filter reads only the row groups it needs.

DuckDB, roads in a small box in central Adelaide:

    INSTALL httpfs; LOAD httpfs;
    SELECT name, roadtype, class
    FROM read_parquet('https://data.source.coop/mdsumner/banksia/roads/state=SA/sa.parquet')
    WHERE geometry_bbox.xmin > 138.59 AND geometry_bbox.xmax < 138.61
      AND geometry_bbox.ymin > -34.93 AND geometry_bbox.ymax < -34.92;

The core view, with columns `state`, `segment_id`, `name`, `class_native`,
`class` and `geometry`. Download `roads/roads_core.sql` first; it reads the
files and the crosswalk in place:

    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SET VARIABLE dest = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/roads';
    SET VARIABLE classes = 'https://data.source.coop/mdsumner/banksia/roads/roads_class.csv';
    .read roads_core.sql
    SELECT state, class, count(*) FROM roads_core GROUP BY ALL ORDER BY ALL;

GDAL, R and Python read these files the same way as the cadastre's; see
[the cadastre README](../cadastre/README.md#reading-it) for examples.

## What the harvest did and did not do

- Fields are the custodian's, with the names and types the service declares.
- Every file is GDA2020 geographic (EPSG:7844):
  - VIC and WA are served in GDA2020.
  - NSW and QLD store GDA94. Their services convert to GDA2020, and at
    sampled points (QLD across the whole state) that conversion matches the
    ICSM conformal + distortion grid (EPSG:8447) to the millimetre.
  - SA is the custodian's own GDA2020 copy. Its GeoJSON carries no CRS, so
    7844 was assigned, after checking its coordinates equal the custodian's
    GDA2020 shapefile (and differ from the GDA94 one by 1.6 m).
  - TAS is moved from GDA94 / MGA zone 55 by EPSG:8447, named explicitly.
  - The ACT is projected from MGA zone 55 (GDA2020), with no datum change.
  - NT's KMZ says WGS 84 but holds GDA94: its vertices equal the coordinates
    NT stores (in its road service) to 1 mm. It is moved by EPSG:8447, named
    explicitly. Read as WGS 84 it would be about 1.8 m out (at Darwin).
- Geometries are MultiLineString, with any curves linearised.
- Content is what each custodian publishes, and it differs:
  - NSW and QLD include vehicular tracks and paths.
  - TAS includes rail, ferry routes, walking and bike tracks (`TRANS_TYPE`).
  - VIC includes roads a little way over its borders.
  - WA is the network Main Roads holds, state and local roads segmented by
    SLK.
  - NT is the NT Government's roads only (5,641 segments), from a KMZ dated
    April 2015, which is still the file the NT catalogue lists. Its fields
    were in an HTML table in each placemark's description: they are read out
    as text (the custodian's service types them all as text), with empty
    values NULL, and `FID`, the export's row number, as the key. Some
    `ROAD_LABEL` values start with `*`; NT does not say what it marks.
- `class` in the core view is banksia's crosswalk (`roads_class.csv`), not a
  custodian's. `class_native` keeps the custodian's own value:
  - VIC is classed only for codes 0-2 (freeway, highway, arterial) until
    Vicmap's road class table (TRROADCLASS) is to hand.
  - WA's network type separates only state roads (`highway`) from local roads
    (`local`).
- Paging was by key (object id, or `pfi` for VIC), never by offset. SA, TAS
  and NT were read from files in one pass.

## Maps and catalogue

- Map tiles: `pmtiles/roads/state=<STATE>/<id>.pmtiles` at the top of the store,
  one per state file, with the core view's columns: layers `roads_major` (motorway, highway, arterial) from zoom 5 and `roads` (every segment) from zoom 10.
  The STAC collection's style (`stac/roads/styles/default.json`) draws every
  state's tiles at once.
- STAC: `stac/roads/collection.json`, one item per state file with its columns,
  row count, size and sha256.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=roads

## Licences and attribution

- VIC: © State of Victoria (Department of Transport and Planning), CC BY 4.0
- NSW: © State of New South Wales (Spatial Services, a business unit of the
  Department of Customer Service NSW), CC BY 4.0
- QLD: © State of Queensland, CC BY 4.0
- SA: © Government of South Australia (Department for Infrastructure and
  Transport), CC BY 4.0
- WA: © Main Roads Western Australia, CC BY 4.0
- TAS: "LIST Transport Segments" from theLIST © State of Tasmania, CC BY 3.0 AU
- ACT: © Australian Capital Territory, CC BY 4.0
- NT: © Northern Territory Government (Department of Logistics and
  Infrastructure), "NT Government Controlled Roads", Creative Commons
  Attribution (the catalogue states no version)

No custodian endorses this collection or any use of it.
