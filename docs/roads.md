# Australian roads: source inventory

Surveyed 2026-11-30 by live REST/WFS requests and the state CKAN catalogues.
The candidate second dataset for banksia, after the cadastre. Unlike the
cadastre, roads are openly licensed in seven of the eight jurisdictions.

## Summary

| State | Source | Segments | Stored in | Route | Licence |
|---|---|---|---|---|---|
| VIC | Vicmap Transport `open-data-platform:tr_road` (DTP GeoServer WFS) | 1,275,318 | 7844 | WFS, keyset | CC BY 4.0 |
| NSW | NSW Transport Theme, RoadSegment (`NSW_Transport_Theme_multiCRS/FeatureServer/5`) | 1,375,931 | 4283, served 7844 | ArcGIS, 2000/page | CC BY 4.0 |
| QLD | Roads and tracks (`Transportation/RoadsAndTracks/MapServer/10`) | 565,668 | 4283, map 3857 | ArcGIS, 2000/page | CC BY 4.0 |
| SA | DIT Roads, weekly zip (`dptiapps.com.au/dataportal/Roads_shp.zip`, 154 MB) | 447,060 | ships GDA94 and GDA2020 copies | zip, read in place | CC BY 4.0 |
| WA | Main Roads Road Network (`OpenData/RoadAssets_DataPortal/MapServer/17`) | 190,136 | 7844 | ArcGIS, 2000/page | CC BY 4.0 |
| TAS | LIST transport segments, thelist-opendata statewide (rejoined, one row per `TRANSEG_ID`) | 284,831 | 28355 | GeoParquet, read in place | CC BY 3.0 AU |
| ACT | `ACTGOV_ROAD_CENTRELINES` (ArcGIS Online) | 46,456 | 7855 | ArcGIS, 1000/page | CC BY 4.0 (ACT, to confirm on the item) |
| NT | `ROAD_CENTRELINES/FeatureServer/0` (gis-d.nt.gov.au) | 47,432 | 4283 | ArcGIS, 2000/page | none stated; only "NT Government Controlled Roads" is on data.nt.gov.au (CC BY) |
| NT (harvested) | NT Government Controlled Roads, KMZ (data.nt.gov.au) | 5,641 | labelled 4326, holds 4283 | manual download, `kml` route | Creative Commons Attribution, no version |

About 4.2 million segments in all.

## Harvested 2026-11-30

All seven open sources harvested, 4,185,400 segments, then NT's
government-controlled roads (5,641), 4,191,041 in all. Every file has the
service's own count with no repeated keys. SA 447,060, TAS 284,831, QLD
565,668, WA 190,136, ACT 46,456 and NSW 1,375,931 took under 10 minutes
each; VIC 1,275,318 took 22. Published and verified from the public side
the same day.

Decisions (2026-11-30): NT takes the CC BY "NT Government Controlled Roads"
subset; WA takes the Main Roads network.

NT's file
(`https://nt.gov.au/__data/assets/file/0006/164958/nt-government-controlled-road-maps.zip`)
sits behind a Cloudflare browser check, so it cannot be fetched by script. It
is downloaded by hand into `raw/` (not committed), and its refresh will be
manual too. The catalogue entry was last modified in 2021 and the resource
added in 2018; the KMZ inside is dated 2015-04-15. What it holds:
- One layer, `RND_RDS`, 5,641 placemarks, an ArcGIS "Layer to KML" export.
- The fields are not KML fields but an HTML table in each description:
  FID, ROAD_NAME, ROAD_TYPE, CATEGORY, EXCLUDED, RIMS_ID, DIRECTION,
  LANES_LEFT, LANES_RGHT, SRFCE_TYPE, DIVIDED, STATUS, NAT_RTE_NM, ST_RTE_NM,
  ROAD_LABEL. Every description holds the same 15, in the same order, with
  no HTML entities and no null markers. The `kml` route in `R/harvest.R`
  reads them out with DuckDB.
- Types: NT's road service declares every one of these fields as a string,
  route numbers and lane counts included, so they stay text (empty is
  NULL). `FID` (0-5640, matching each Placemark id) is the export's row
  number and the key, as an integer. `RIMS_ID` has 529 values: a road, not a
  segment.
- CRS: the KML says WGS 84, as KML must, but its vertices equal the GDA94
  coordinates NT's road service stores to 1 mm (Trower Road, Darwin). It was
  exported with no datum change, so it is read as 4283 and moved by EPSG:8447
  (`ct = urn:ogc:def:coordinateOperation:EPSG::8447`, which GDAL applies
  as the grid, checked against `cct`). The null transformation planned
  earlier would have left it about 1.8 m out.
- 2,287 `ROAD_LABEL` values start with `*`; NT does not say what it marks.

The core view `roads_core.sql` joins `roads_class.csv`, a crosswalk from each
state's class field to one scale (motorway, highway, arterial, sub_arterial,
collector, local, access, track, path, busway, ferry, rail, other):
- VIC: only codes 0-2 are mapped (Freeway, Highway, Arterial). Vicmap's
  TRROADCLASS reference table is a DataShare order (emailed link), and the
  local-government PDFs describing it answer 403 to scripts.
- NSW: `functionhierarchy` names come from the MapServer layer's coded
  domains (the multiCRS FeatureServer has none).
- SA: 1,372 segments have no class.

## GDA94 to GDA2020

The NSW and QLD services store GDA94 and return GDA2020 when asked
(outSR=7844). As for the NSW parcels, banksia takes the server's coordinates
after checking them:
- NSW RoadSegment: the server's 7844 equals the ICSM conformal + distortion
  grid (EPSG:8447) to 0.0 mm. The conformal-only grid is up to 86 mm off.
- QLD roads: across 50 random segments (141.6 to 153.4 E) the server equals
  both grids to 0.0 mm. The grid has no distortion component in QLD, so this
  is EPSG:8447 too.

Each source still needs its own handling:
- NT stores 4283. Asked for outSR=7844, its road service returns the GDA94
  coordinates unchanged (checked at Trower Road): it does not transform. A
  harvest of it would ask for 4283 and apply EPSG:8447 itself.
- SA ships its own GDA2020 copy. The GeoJSON (taken, for its full field
  names) carries no CRS; its coordinates equal the GDA2020 shapefile's and
  differ from the GDA94 one by 1.6 m, so 7844 is assigned.
- TAS is moved by the explicit EPSG:8447 pipeline, as for its parcels.

## Notes per source

- **VIC** `tr_road` has the full road name set (road_name ... road_name_7),
  class, direction, seal, status, load limits, `ufi`/`pfi` keys.
  `vmlite_tr_road` (9,384) is a generalised small-scale version.
  `tr_road_infrastructure` and `tr_road_register` are separate.
- **NSW** RoadSegment fields: topoid, classsubtype, functionhierarchy,
  roadnamebase/type/suffix, surface, lanecount, roadontype, urbanity, dates.
  Rail, ferry routes and fire trails are separate layers in the same service.
- **QLD** fields: road_name_full, class, sub_class, surface_type,
  travel_direction, road_owner, road_id, segment_id, lane_count, route
  numbers, left/right locality and LGA, address ranges. Bridges and tunnels
  are layers 21-23.
- **SA** shapefile field names are truncated to 10 characters, so the
  GeoJSON zip (180 MB, full names) is read in place instead.
  `Road_Domains.csv` has the code lookups. Updated weekly (27 Nov
  2026).
- **WA** Main Roads' network is segmented by SLK (road, carriageway, start/end
  SLK), with road name, network type, local government and nodes. It covers
  state and local roads as Main Roads holds them. Landgate's more detailed
  road centrelines are not openly licensed.
- **TAS** is thelist-opendata's statewide transport segments: the LGA-clipped
  pieces rejoined (lines merged in their own direction). It includes tracks,
  trails and other transport types (`TRANS_TYPE`), not only roads.
- **ACT** `ACTGOV_ROAD_CENTRELINES` has ROAD_ID, ROAD_NAME, HIERARCHY and
  lifecycle stages. `ACTGOV_Road_Network_2025_view` (8,900) is an asset
  layer with NAASRA class and ownership.
- **NT** has rich fields (category, surface, lanes, route numbers), but the
  licence is not stated on the service and there is no open catalogue entry
  for it.

## Open questions

- Feature scope differs between states. Some include tracks, trails,
  proposed and retired roads, and the class schemes all differ. A shared
  core schema (name, class, surface, status, one-way, route number) needs a
  per-state class crosswalk.
- NT: the full road centrelines (47,432) need a licence statement from NT
  before banksia can take them. The government-controlled roads are a 2015
  file.
- VIC classes 3 and up: TRROADCLASS is a DataShare order (parked).
