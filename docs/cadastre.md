# Australian cadastre: source inventory

Surveyed 2026-10-07. Feature counts and service settings were checked by live
REST/WFS requests unless marked [page] (read on a web or metadata page) or
[inferred]. Counts are from a summarising fetch tool, so treat them as close
rather than exact.

## Summary

| State | Parcels | Licence | Best route | Bulk file? |
|---|---|---|---|---|
| TAS | ~434k (29 LGA zips) | CC BY [inferred, version not checked] | LIST open data zips (thelist-opendata) | yes, direct |
| VIC | ~4.30M | CC BY 4.0 | GeoServer WFS, no login, 5000/page | DataShare order form, emailed link |
| QLD | ~3.75M (QSCF) | CC BY 4.0 | QSpatial whole-of-state GDB zip, weekly | yes (catalogue, possibly emailed) |
| NSW | ~3.35M lots | CC BY 4.0 | ArcGIS FeatureServer, paged | portal FGDB export, likely needs login |
| ACT | ~140k current (153k incl. retired) | CC BY 4.0 | ArcGIS Online FeatureServer / Hub export (incl. parquet) | yes, Hub export |
| WA | ~1.5M (geometry only) | Landgate custom (Personal Use), not CC | public MapServer, 10000/page | free SLIP account |
| SA | ~1.14M | not open data (restricted) | public LocationSA MapServer, 2000/page | paid only (Land Services SA) |
| NT | ~83k | none stated; metadata says "not open" | public FeatureServer, 2000/page | paid only |

National: Geoscape Cadastre is commercial. GA's "National Base Land Parcels"
(from Geoscape) is restricted to Commonwealth users. There is no free national
aggregation.

## Rechecked 2026-11-30

Live counts: VIC 4,314,247 (WFS numberMatched), QLD 3,755,360, NSW 3,358,006,
ACT 139,923, NT 83,157 (not harvested). TAS 433,845 from thelist-opendata's
statewide parcels.

What the services store, from each layer's `sourceSpatialReference`, and so
what banksia asks for:

| State | Stored in | Asked for | GDA94 to GDA2020 by |
|---|---|---|---|
| VIC | EPSG:7844 | 7844 (WFS native) | none needed |
| QLD | EPSG:7844 (the map is 3857) | outSR=7844, the stored coordinates | none needed |
| NSW | EPSG:4283 (GDA94) | outSR=7844 | the server; equals the ICSM conformal + distortion grid (EPSG:8447) to 0.0 mm at the sampled points, the conformal-only grid is 37 mm off |
| ACT | EPSG:7855 | 7855, projected to 7844 by PROJ | none needed |
| TAS | EPSG:28355 (GDA94 / MGA55) | the file | banksia, explicitly by EPSG:8447 |

Asked for GDA94 to GDA2020 with no operation named, PROJ picks the
7-parameter Helmert (EPSG:8048, stated accuracy 0.01 m) over the grids
(0.05 m), so the operation has to be given (`ct` in sources.csv). Tasmania's
parcels are all inside the grid (no Macquarie Island parcels in LIST_PARCELS).
In Hobart the Helmert and the grid differ by 7 mm.

Paging. GDAL's ESRIJSON driver pages with `resultOffset`. On NSW a 100-row
page at offset 2,000,000 took 24 s, and the same page by keyset
(`objectid > 2000000 ORDER BY objectid`) 0.36 s; offset 0 took 0.23 s. So
deep offsets cost about 100 times as much, and the whole layer by offset
(about 33,600 pages) would take days. banksia keyset-pages every ArcGIS
source on its object id, which also rules out the duplicates and gaps that
offset paging can give when the layer changes during a harvest. QLD pages of
4000 are about 4.6 MB.

Tasmania now comes from
`https://data.source.coop/mdsumner/thelist-opendata/geoparquet/list_parcels/statewide/list_parcels_statewide.parquet`
(137 MB, 20 Nov 2026): the 29 LGA zips with the 276 parcels that LIST clips at
LGA boundaries rejoined, one row per LIST_GUID (and per CID), with an `lga`
column. The per-LGA route counted those parcels once per piece (434,126 rows).

## Tasmania

- Source: https://listdata.thelist.tas.gov.au/opendata/data/ product LIST_PARCELS,
  one zip per LGA (29), gdb/shp/tab, EPSG:28355, 19 fields.
- Pipeline exists: hypertidy/thelist-opendata (crawl, parse, peek, convert).

## Victoria (DTP, Vicmap Property)

- WFS: https://opendata.maps.vic.gov.au/geoserver/wfs
  - typeName `open-data-platform:v_parcel_mp`, ~4.30M, MultiPolygon, EPSG:7844
  - `open-data-platform:v_property_mp`, ~4.19M property polygons
  - formats json, SHAPE-ZIP, csv, GML; CountDefault 5000, page with startIndex
- ArcGIS Online: https://services-ap1.arcgis.com/P744lA0wf4LlBZ84/ArcGIS/rest/services/Vicmap_Parcel/FeatureServer/0
  ~4.297M, maxRecordCount 2000, EPSG:3857; tables 1-13 are code lookups
- Bulk: DataShare order (SHP/GDB/TAB...), guest checkout with email, link
  expires in 15 days [page]
  https://datashare.maps.vic.gov.au/search?md=5528c2ea-cdb1-56ca-aa3f-fff9d8277b99
- Licence CC BY 4.0, State of Victoria (DTP). Weekly [page].
- Fields: parcel_pfi, parcel_spi (lot\plan), parcel_lot_number,
  parcel_plan_number, parcel_lga_code, parcel_status, parcel_crown_status,
  parcel_road, ... No stated-area field.
- Awkward: easements separate; proposed parcels included (filter parcel_status).

## Queensland (DNRMMRRD; DCDB moving to QSCF)

- QSCF MapServer: https://spatial-gis.information.qld.gov.au/arcgis/rest/services/PlanningCadastre/QSCF_LandParcelPropertyFramework/MapServer
  - 115 Cadastral parcels ~3,745,348; 120 Lot parcels ~2,158,739
  - 130 easements, 135 strata, 140 volumetric, 145 road, 150 water
  - maxRecordCount 4000, pagination, EPSG:3857 (use outSR)
  - fields lot, plan, lotplan, tenure, statedarea, statedareaunit, parcel_state,
    is_base, strata_typ, lga, locality, uniqueid, last_edited_date
- Legacy DCDB: .../PlanningCadastre/LandParcelPropertyFramework/MapServer/4 ~3,473,750
- Bulk [page]: "QSCF whole-of-state (BETA)" GDB zip ~4 GB, GDA2020/GDA94;
  "Cadastral data weekly - whole of State" (DCDB) GDB zip, Sundays.
  Catalogue: http://qldspatial.information.qld.gov.au/catalogue/
- Licence CC BY 4.0. Services nightly, bulk weekly.
- Awkward: two products with different schemas during the DCDB to QSCF migration.

## New South Wales (DCS Spatial Services)

- GDA2020: https://portal.spatial.nsw.gov.au/server/rest/services/NSW_Land_Parcel_Property_Theme_multiCRS/FeatureServer/8
  (Lot) ~3,353,382; maxRecordCount 100 (about 33.5k requests); geojson/pbf
- Retiring GDA94/3857: .../NSW_Land_Parcel_Property_Theme/FeatureServer/8,
  maxRecordCount 2000, deep paging confirmed
- Bulk: portal "Export Data" to FGDB, probably needs an account [inferred]. No WFS.
- Licence CC BY 4.0 [page]. Daily.
- Fields: cadid, lotidstring (lot/section/plan), lotnumber, sectionnumber,
  planlabel, plannumber, planlotarea (often null), hasstratum, ...
- Awkward: easements (9), roads (5/6), rail (7), water (2/3) separate from Lot.

## ACT (ACTmapi)

- https://services1.arcgis.com/E5n4f1VY84i0xSjy/arcgis/rest/services/ACTGOV_BLOCKS/FeatureServer/0
  ~152,985 incl. retired; current-only view ACTGOV_BLOCK_5_view ~139,927
- maxRecordCount 1000; exports incl. GeoPackage, FGDB, parquet; EPSG:7855
- Licence CC BY 4.0 (ACT). dataACT copy looks stale.
- Fields: BLOCK_KEY, BLOCK_SECTION, DIVISION_NAME, DISTRICT_NAME,
  CURRENT_LIFECYCLE_STAGE, BLOCK_DERIVED_AREA (string), DEPOSITED_PLAN_NO, ...

## Western Australia (Landgate)

- LGATE-001 Cadastre (No Attributes): public MapServer
  https://public-services.slip.wa.gov.au/public/rest/services/SLIP_Public_Services/Property_and_Planning/MapServer/2
  fields only objectid, view_scale; several generalisations in one layer, so
  filter view_scale in ('4K','All') for ~1.52M full-resolution polygons
  [inferred]; maxRecordCount 10000; EPSG:7844
- Bulk LGATE-001: data-downloads.slip.wa.gov.au/LGATE-001/... behind free SLIP login
- Licence: Landgate Personal Use Licence (custom, not CC BY). Yearly.
- LGATE-217 Cadastre (Polygon), attributed: subscription / fees.

## South Australia (Office of the Surveyor-General)

- Public MapServer, no token:
  https://lsa4.geohub.sa.gov.au/server/rest/services/LSA/LocationSAViewerV34/MapServer/124
  ~1,143,009; maxRecordCount 2000; EPSG:3857; version in URL changes (V33, V34)
- Fields: parcel_id, plan_t, plan, parcel_t, parcel, title_t, volume, folio, ...
- Licence: not open data; metadata contradictory (CC BY 3.0 vs AusGOAL
  Restricted). Commercial supply via Land Services SA from $250.

## Northern Territory

- Public FeatureServer, no login:
  https://gis-d.nt.gov.au/arcgis/rest/services/NT_CADASTRE/FeatureServer/0
  ~83,081; maxRecordCount 2000; EPSG:4283
- Rich fields incl. PFI, PARCEL, SURVEY_PLAN_NUMBER, PARCEL_AREA_M2,
  TOWN_PLANNING_ZONE, UCV_AMOUNT
- Licence: none stated on the service; NTLIS metadata says "Other (Not Open)".
