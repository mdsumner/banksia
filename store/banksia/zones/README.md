# Planning zones

Part of [Australian Open Spatial Data (banksia)](../README.md).

The planning scheme zones of every state and territory that publishes them
openly and statewide: Victoria, New South Wales, the ACT, Tasmania and South
Australia. Queensland has no statewide zoning, as each council makes its own
scheme, so its zones are those of the eight councils that publish theirs
openly: Brisbane, Gold Coast, Moreton Bay, Logan, Sunshine Coast, Townsville,
Bundaberg and Rockhampton, home to about two-thirds of Queenslanders. About
515,000 zone polygons in all. Each is harvested from its custodian's public
service or bulk file into GeoParquet in GDA2020 (EPSG:7844), one file per
state (per council in Queensland), with the custodian's own fields. A core view
(DuckDB) gives every file the same columns and a common zone group
(residential, commercial, industrial, rural, conservation and so on).

A zone says what a scheme allows on a piece of land. Zones answer "what zone is
this place in" by location: an address point within a zone, or a land parcel's
interior point (examples below).

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to the custodians and keeps their licences (below).

Not here: the rest of Queensland's 77 councils. Of the larger ones, Ipswich
publishes only its superseded 2006 scheme and Toowoomba's licence is
non-commercial; for Cairns, Redland and Mackay no zoning data was found, and
Fraser Coast's is a file from 2014. The smaller councils have not been
surveyed. Also not here: Western Australia, whose zones are published under a
licence that allows internal use only; and the Northern Territory, whose zones
are not published openly.

## What is here

    zones/state=<STATE>/<id>.parquet   one GeoParquet per state, per council in QLD (hive-partitioned by state)
    zones/zones_core.sql               DuckDB view zones_core: the same columns for every state
    zones/zones_class.csv              the zone group crosswalk the view uses
    zones/README.md                    this file
    manifest/harvest.csv               (at the top of the store) one row per harvest

| State | File | Zones | Size | Source |
|---|---|---|---|---|
| NSW | `zones/state=NSW/nsw.parquet` | 70,644 | 210 MB | Planning Portal, Environmental Planning Instrument Land Zoning |
| VIC | `zones/state=VIC/vic.parquet` | 51,280 | 46 MB | Vicmap Planning, Planning Scheme Zone Polygon (`open-data-platform:plan_zone`) |
| TAS | `zones/state=TAS/tas.parquet` | 13,516 | 78 MB | Tasmanian Planning Scheme zones and interim planning scheme zoning, via the statewide files in [thelist-opendata](https://source.coop/mdsumner/thelist-opendata) |
| ACT | `zones/state=ACT/act.parquet` | 5,931 | 5 MB | ACTmapi, Territory Plan Land Use Zones |
| SA | `zones/state=SA/sa.parquet` | 5,405 | 32 MB | Planning and Design Code Zones |
| QLD | `zones/state=QLD/sunshinecoast.parquet` | 106,204 | 14 MB | Sunshine Coast Council, Planning Scheme 2014 zoning |
| QLD | `zones/state=QLD/townsville.parquet` | 89,395 | 10 MB | Townsville City Council, City Planning Scheme zoning |
| QLD | `zones/state=QLD/bundaberg.parquet` | 56,050 | 7 MB | Bundaberg Regional Council, Planning Scheme 2015 zones (file geodatabase on data.gov.au) |
| QLD | `zones/state=QLD/rockhampton.parquet` | 48,456 | 5 MB | Rockhampton Regional Council, Land Use Zones |
| QLD | `zones/state=QLD/brisbane.parquet` | 26,266 | 14 MB | Brisbane City Council, City Plan 2014 zoning |
| QLD | `zones/state=QLD/goldcoast.parquet` | 20,530 | 13 MB | City of Gold Coast, City Plan version 13 zones |
| QLD | `zones/state=QLD/moretonbay.parquet` | 13,950 | 11 MB | City of Moreton Bay, planning scheme zones |
| QLD | `zones/state=QLD/logan.parquet` | 6,920 | 5 MB | Logan City Council, Planning Scheme 2015 zone map |

514,547 zones (146,776 in the five states, 367,771 in the eight Queensland
councils), harvested 2026-12-01. Each file has the service's own count at the
start of its harvest, with no repeated zone keys.

## The core view and the zone groups

`zones_core.sql` gives every file the columns `state`, `zone_id`, `scheme`
(the planning scheme or instrument), `zone_code`, `zone_name` (both as the
custodian writes them), `zone_native` (the name the crosswalk is keyed on),
`zone_group` and `geometry`. The file documents each column per state.

`zone_group` is banksia's reading of each zone's purpose, one of 15 groups,
from `zones_class.csv` (323 rows: every zone name in the files). It is
not a custodian's classification: where a scheme's zone could sit in two
groups, the crosswalk picks one, and the native code and name are always
beside it.

| Group | Zones | For example |
|---|---|---|
| `residential` | 255,177 | VIC General Residential, NSW R2 Low Density Residential, ACT RZ1 Suburban, SA Neighbourhood, QLD Low density residential |
| `rural_residential` | 33,714 | Rural living, large lots: VIC Rural Living, NSW R5 Large Lot Residential, NSW and TAS Environmental Living, QLD Rural residential |
| `village` | 3,743 | Small settlements: VIC Township, NSW RU5 Village, TAS Village, SA and QLD Township |
| `commercial` | 17,410 | Centres, business and commercial zones: VIC Commercial 1 and 2, NSW E1 Local Centre, ACT CZ1 Core, QLD Principal to Neighbourhood centre |
| `mixed_use` | 3,808 | VIC Mixed Use, NSW MU1, ACT CZ5, SA Urban Corridor, QLD Mixed use |
| `industrial` | 13,059 | Industry and employment: VIC Industrial 1-3, NSW E3 Productivity Support and E4 General Industrial, SA Employment, QLD Low to High impact industry |
| `rural` | 65,918 | Farming and primary production: VIC Farming and Green Wedge, NSW RU1 and RU2, TAS Agriculture and Rural, QLD Rural and Limited development (constrained land) |
| `conservation` | 32,568 | NSW C1 National Parks and Nature Reserves, C2 and C3, VIC Public Conservation and Resource, TAS Environmental Management, QLD Environmental management and conservation |
| `recreation` | 48,297 | Parks and open space: VIC Public Park and Recreation, NSW RE1 and RE2, ACT PRZ1, QLD Open space and Sport and recreation |
| `community` | 11,219 | Schools, hospitals, cemeteries, council land: VIC Public Use 2-7, ACT CF, TAS Community Purpose, QLD Community facilities |
| `infrastructure` | 13,992 | Roads, rail, utilities, ports: VIC Transport and Public Use 1, NSW SP2, ACT TSZ1 |
| `special_purpose` | 4,409 | Zones for a particular site or use: VIC Special Use and Comprehensive Development, NSW SP1 and SP3, TAS Particular Purpose, QLD Special purpose and Tourism |
| `future_urban` | 6,917 | Land set aside for later urban development: VIC Urban Growth, TAS Future Urban, SA Deferred Urban and Master Planned, QLD Emerging community |
| `waterway` | 2,281 | NSW W1-W4, VIC Urban Floodway, ACT River Corridor, SA Coastal Waters |
| `not_zoned` | 1,823 | Land a scheme covers but does not zone: VIC Commonwealth land, NSW Deferred Matters and unzoned land, ACT Designated (National Capital Plan) land, QLD Priority Development Areas (the State's) and unzoned land |

The counts are zone polygons, not areas or parcels: Sunshine Coast,
Townsville, Bundaberg and Rockhampton split their zones by parcel, so most of
the residential polygons are theirs. 212 Rockhampton polygons have no zone and
no group.

## Reading it

GeoParquet 1.1, rows sorted by bounding box, with a covering bbox column
(`geometry_bbox`), so a spatial filter reads only the row groups it needs.

DuckDB, zones in a small box in central Melbourne:

    INSTALL httpfs; LOAD httpfs;
    SELECT zone_code, zone_description, lga
    FROM read_parquet('https://data.source.coop/mdsumner/banksia/zones/state=VIC/vic.parquet')
    WHERE geometry_bbox.xmin > 144.95 AND geometry_bbox.xmax < 144.98
      AND geometry_bbox.ymin > -37.82 AND geometry_bbox.ymax < -37.80;

The core view. Download `zones/zones_core.sql` first; it reads the files and
the crosswalk in place:

    SET s3_region = 'us-west-2'; SET s3_url_style = 'path';
    SET VARIABLE dest = 's3://us-west-2.opendata.source.coop/mdsumner/banksia/zones';
    SET VARIABLE classes = 'https://data.source.coop/mdsumner/banksia/zones/zones_class.csv';
    .read zones_core.sql
    SELECT state, zone_group, count(*) FROM zones_core GROUP BY ALL ORDER BY ALL;

If you have AWS credentials in your environment, add an anonymous secret
first, as the store is public:

    CREATE SECRET (TYPE s3, KEY_ID '', SECRET '', REGION 'us-west-2', URL_STYLE 'path');

GDAL, R and Python read these files the same way as the cadastre's; see
[the cadastre README](../cadastre/README.md#reading-it) for examples.

## Places to zones

A zone is found by location. With the core view read as above, and DuckDB's
spatial extension:

    INSTALL spatial; LOAD spatial;

Addresses (banksia's [addresses](../addresses/README.md), G-NAF) to the zone
each falls in, for the ACT (252,143 addresses; every one is in a zone, six in
two where the Territory Plan applies two zones to a block; about 15 seconds
over S3):

    WITH a AS (SELECT ADDRESS_DETAIL_PID AS address_id, geometry
               FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses/state=ACT/*.parquet')),
         z AS (SELECT * FROM zones_core WHERE state = 'ACT')
    SELECT a.address_id, z.zone_code, z.zone_name, z.zone_group
    FROM a JOIN z ON ST_Within(a.geometry, z.geometry);

Land parcels (banksia's [cadastre](../cadastre/README.md)) by a point inside
each parcel, since a parcel's edge and a zone's edge rarely coincide exactly
(NSW says its zoning is not aligned to the cadastre). For the ACT, 139,916 of
139,923 parcels have their interior point in a zone:

    WITH p AS (SELECT CAST(BLOCK_KEY AS VARCHAR) AS parcel_id, ST_PointOnSurface(geometry) AS pt
               FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/cadastre/state=ACT/*.parquet')),
         z AS (SELECT * FROM zones_core WHERE state = 'ACT')
    SELECT p.parcel_id, z.zone_code, z.zone_group
    FROM p JOIN z ON ST_Within(p.pt, z.geometry);

Queensland addresses to the zone of their council, where one is here
(3,328,715 addresses; 2,090,413, or 63%, fall in one of the eight councils'
zones; about 25 seconds over S3). Take distinct zones per address: Brisbane
maps both the zone and the Priority Development Area over it, and councils
that split zones by parcel repeat a zone for each lot of a strata building:

    WITH a AS (SELECT ADDRESS_DETAIL_PID AS address_id, geometry
               FROM read_parquet('s3://us-west-2.opendata.source.coop/mdsumner/banksia/addresses/state=QLD/*.parquet')),
         z AS (SELECT * FROM zones_core WHERE state = 'QLD')
    SELECT DISTINCT a.address_id, z.scheme, z.zone_name, z.zone_group
    FROM a JOIN z ON ST_Within(a.geometry, z.geometry);

A parcel split between zones gets the zone of its interior point; for every
zone a parcel touches, join on `ST_Intersects(parcel geometry, zone geometry)`
and weigh by the area of the intersection.

Write it as a JOIN (not LEFT JOIN), so DuckDB uses its spatial join; find the
places with no zone afterwards with an ANTI JOIN. A whole state at once is
slow where a zone is one very large polygon: SA's Coastal Waters and Offshore
Islands zone has 940,000 vertices and its bounding box covers the state, so
every address is tested against it. Leave it out (`zone_code <> 'CWOI'`) and
SA's 1.17 million addresses take about 90 seconds on a 32-core machine (all
but 234 fall in a zone); or work in a window, filtering both sides by `geometry_bbox`.

## What the harvest did and did not do

- Every zone as the custodian publishes it, including the zones that are not
  really zones (`not_zoned`), with the custodian's own fields.
- VIC: one layer for every planning scheme (the council areas, the alpine
  resorts, French Island and the Port of Melbourne). `zone_code` carries the
  zone's schedule (GRZ3 is the General Residential Zone, schedule 3); the
  crosswalk is keyed on the zone without its schedule.
- NSW: one layer for every Local Environmental Plan and the State
  Environmental Planning Policies that zone land. Deferred Matter polygons are
  land whose zoning was deferred when the current LEP was made; a few
  superseded LEPs are still in the layer under them, so a point there can fall
  in two zones. The Unincorporated Far West has no zoning. `SYM_CODE` alone is
  ambiguous across instruments (E2 is Commercial Centre now and Environmental
  Conservation in older plans): the crosswalk is keyed on the zone's name
  (`LAY_CLASS`).
- NSW coordinates: the service stores GDA94, and asked for GDA2020 it returns
  the same coordinates relabelled (checked 2026-12-01). The harvest asks for
  GDA94 and moves it to GDA2020 by EPSG:8447 (the ICSM conformal + distortion
  grid), named explicitly, except Lord Howe Island, beyond the grid, by
  EPSG:8048 (the national 7-parameter transformation, the only one there).
  Checked against PROJ's `cct` at sample vertices, to 1e-9 degrees.
- NSW pages: a few polygons are very large (100 rows of one page came to
  15 MB), and the service fails a page that is too heavy; the harvest asks
  again for a smaller page.
- ACT: Designated land (`DES`) is under the National Capital Plan, not a
  Territory Plan zone. MGA zone 55 to geographic is projection only.
- TAS: two LIST layers read as one, with `source_layer` naming each row's:
  the Tasmanian Planning Scheme (one Local Provisions Schedule per council, 28
  of 29 councils) and the interim planning schemes still in force (on
  2026-12-01, Kingborough's only). Their fields differ (`LPS`, `ZONE_NO` for
  the first, `PLANSCHEME`, `ZONECODE` for the second, null where a layer has
  none). GDA94 to GDA2020 by the ICSM grid (EPSG:8447).
- SA: the zones of the Planning and Design Code, current only; subzones and
  overlays are not here. The file has no key of its own, so `fid` is its row
  number in that release (not stable from one release to the next). Its
  `.prj` is an ESRI GDA2020 definition, so EPSG:7844 is assigned.
- QLD: no statewide zoning, so one file per council, each with the council's
  own fields. The councils' zones follow the Queensland Planning Provisions,
  written in each council's own case; the crosswalk is keyed on each council's
  zone without its precinct (`zones_core.sql` says which field). Brisbane and
  Townsville give a zone code; the others give none. Townsville's polygons
  without a zone name (810) take it from their code. Rockhampton's 212
  polygons with no zone value have no group.
- QLD coordinates, each checked against banksia's GDA2020 cadastre along the
  boundaries zones and parcels share: Brisbane and Gold Coast store GDA94
  (MGA zone 56), so the harvest asks for GDA94 geographic and moves it by
  EPSG:8447. Moreton Bay and Sunshine Coast serve Web Mercator. Moreton Bay's
  coordinates are GDA2020 ones (no offset from the cadastre), so they are only
  unprojected. Sunshine Coast's are GDA94 ones (1.39 m south and 0.61 m west
  of the cadastre, the GDA94 to GDA2020 shift there), so they are unprojected
  and moved by the ICSM grid. Logan, Townsville, Bundaberg and Rockhampton are
  GDA2020 (MGA zones 55 and 56). Afterwards every council meets the cadastre
  to within 2 cm (median, 2026-12-01).
- QLD currency: Moreton Bay's layer was last edited in October 2024 and
  Sunshine Coast's in January 2024, so later amendments of their schemes are
  not in them. Gold Coast's and Logan's services are named for the plan's
  version, so a new version of either plan will need a new URL.
- QLD overlaps: Brisbane maps both the zone and the Priority Development Area
  over it, so a point there falls in two (the State's development scheme
  applies). Councils that split zones by parcel (Bundaberg, Rockhampton, and a
  few in Townsville and Logan) repeat a zone for each lot of a strata
  building: up to 139 identical polygons at one point.
- Geometry is as published: 405 zones fail `ST_IsValid` (NSW 131, Gold Coast
  124, VIC 91, TAS 31, SA 15, and 13 in other Queensland councils); use
  `ST_MakeValid` where that matters. Some are very large (Tasmania's largest
  has a million vertices).
- No overlays (heritage, flooding, bushfire and the like), height or density
  controls, or the text of the schemes.

## Maps and catalogue

- Map tiles: `pmtiles/zones/<id>.pmtiles` at the top of the store, one per
  state (Queensland's, `qld.pmtiles`, from all eight councils' files), with the
  core view's columns: layer `zones` from zoom 8,
  coloured by `zone_group` in the STAC collection's style
  (`stac/zones/styles/default.json`), which draws every state's tiles at once.
- STAC: `stac/zones/collection.json`, one item per file with its columns,
  row count, size and sha256.
- Listing with examples for every file: https://mdsumner.github.io/banksia/?d=zones

## Licences and attribution

- VIC: Vicmap Planning © State of Victoria (Department of Transport and
  Planning), CC BY 4.0
- NSW: © State of New South Wales (Department of Planning, Housing and
  Infrastructure), CC BY 4.0
- ACT: "Territory Plan Land Use Zones" from ACTmapi © Australian Capital
  Territory, CC BY 4.0. Changed: moved from MGA zone 55 to geographic GDA2020
  and written as GeoParquet.
- TAS: "Tasmanian Planning Scheme Zones" and "Interim Planning Scheme Zoning"
  from theLIST © State of Tasmania, CC BY 3.0 AU
- SA: © Government of South Australia (Department for Housing and Urban
  Development), CC BY 4.0 (data.sa.gov.au; the licence file inside the
  download says CC BY 3.0 AU)
- QLD, each from the council's open data (licence as stated on its catalogue
  entry):
  - Brisbane: City Plan 2014 zoning © Brisbane City Council, CC BY 4.0
  - Gold Coast: City Plan zones © City of Gold Coast, CC BY 4.0
  - Moreton Bay: planning scheme zones © City of Moreton Bay, CC BY 4.0
  - Logan: Logan Planning Scheme 2015 zones © Logan City Council, CC BY 3.0 AU
  - Sunshine Coast: Planning Scheme 2014 zoning © Sunshine Coast Council,
    CC BY 3.0 AU (the service's copyright text also refers to the council's
    terms and conditions)
  - Townsville: City Planning Scheme zoning © Townsville City Council, CC BY 4.0
  - Bundaberg: Planning Scheme 2015 zones © Bundaberg Regional Council,
    CC BY 4.0 (data.gov.au)
  - Rockhampton: Land Use Zones © Rockhampton Regional Council, CC BY 4.0

  Changed: moved to geographic GDA2020 (Brisbane, Gold Coast and Sunshine
  Coast from GDA94) and written as GeoParquet.

The crosswalk to zone groups is banksia's, not the custodians'. No custodian
endorses this collection or any use of it.
