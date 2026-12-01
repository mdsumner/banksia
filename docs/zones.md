# Planning zones: survey of the eight jurisdictions

Surveyed 2026-12-01: for each state and territory, the zone layer of its
planning schemes, whether it is published openly and statewide, and how it
can be read. Counts, fields and CRS were checked by querying each service;
licences were read on the custodian's catalogue page (linked).

| | Source | Route | Zones | Native CRS | Licence | Harvested |
|---|---|---|---|---|---|---|
| VIC | Vicmap Planning, Planning Scheme Zone Polygon: WFS `opendata.maps.vic.gov.au/geoserver/wfs`, `open-data-platform:plan_zone` | wfs, key `pfi` | 51,280 | 7844 | CC BY 4.0 ([data.vic](https://discover.data.vic.gov.au/dataset/vicmap-planning-planning-scheme-zone-polygon)) | yes |
| NSW | EPI Land Zoning: `mapprod3.environment.nsw.gov.au/arcgis/rest/services/Planning/EPI_Primary_Planning_Layers/MapServer/2` | arcgis, key `OBJECTID` (sparse) | 70,644 | 4283 | CC BY 4.0 ([Planning Portal](https://www.planningportal.nsw.gov.au/opendata/dataset/environment-planning-instrument-local-environmental-plan-land-zoning)) | yes |
| ACT | Territory Plan Land Use Zones: `services1.arcgis.com/E5n4f1VY84i0xSjy/arcgis/rest/services/ACTGOV_TP_LAND_USE_ZONE/FeatureServer/1` | arcgis, key `OBJECTID` | 5,931 | 7855 | CC BY 4.0 ([ArcGIS item](https://www.arcgis.com/home/item.html?id=25c5e16b3efd41cfbc4e1a5ba13d17f2); attribution per the ACTmapi terms) | yes |
| TAS | theLIST TASMANIAN_PLANNING_SCHEME_ZONES and INTERIM_PLANNING_SCHEME_ZONING, statewide files in thelist-opendata | file (union VRT), key `LIST_GUID` | 12,773 + 743 | 28355 | CC BY 3.0 AU | yes |
| SA | Planning and Design Code Zones: `www.dptiapps.com.au/dataportal/PDCodeZones_shp.zip` | file, no key (`fid`) | 5,405 | 7844 (ESRI .prj) | CC BY 4.0 ([data.sa.gov.au](https://data.sa.gov.au/data/dataset/planning-and-design-code-zones)); the zip's License.txt says CC BY 3.0 AU | yes |
| QLD | no statewide zoning: each of the 77 councils makes its own scheme | arcgis or file, per council | 367,771 in eight councils | per council | per council (CC BY 4.0 or 3.0 AU) | eight councils (see below) |
| WA | DPLH Local Planning Scheme Zones and Reserves (DPLH-071), Region Scheme Zones and Reserves (DPLH-023), Swan Valley (DPLH-092) on the public SLIP MapServer | arcgis would work | 128,768 / 4,008 / 435 | 7844 | not open: DPLH Data Licensing Agreement, internal or personal use only, no display or redistribution ([catalogue](https://catalogue.data.wa.gov.au/dataset/dplh-data-licensing-agreement)); downloads need a login | no |
| NT | NT Planning Scheme 2020 zones | | | | not published openly: the zone layers are in token-protected folders of `gis-d.nt.gov.au`; the only public zone value is a code on each NT cadastre parcel, which has no open licence | no |

## Per jurisdiction

**VIC.** One layer for every planning scheme. `zone_code` carries the
schedule (GRZ3); `open-data-platform:plan_codelist` (non-spatial, 4,123 rows,
joined on `zone_num`) gives the parent zone and its group, but the zone's
description without its schedule serves as well. No overlaps found at test
points. Weekly.

**NSW.** Every LEP and the SEPPs that zone land (158 instruments). 667
Deferred Matter polygons over 22 instruments; superseded LEPs (Sutherland
Shire 2006, Shellharbour Rural 2004, South Sydney 1998) are still loaded under
some of them, so a point there falls in two zones. The Unincorporated Far West
has none. `SYM_CODE` is ambiguous across instruments (E2 is Commercial Centre
in the Employment Zones reform and Environmental Conservation in older plans):
key on `LAY_CLASS`. The service stores GDA94 and its `outSR=7844` returns the
same coordinates labelled 7844 (checked at OBJECTID 4, 2026-12-01), so the
harvest requests 4283 and applies EPSG:8447; Lord Howe Island (159°E) is
beyond the grid and gets EPSG:8048. A 1000-row page past OBJECTID 882529
fails on the server after 30-36 s (HTTP 200, JSON error 500): a few polygons
are very large (100 rows past 890460 are 15 MB). `Principal_Planning_Layers/MapServer/11`
has the same features but maxRecordCount 1000. Weekly.

**ACT.** One scheme, 24 codes, tiling the territory (the polygons' area sums
to the ACT's). `DES` (Designated) is National Capital Plan land. The item
notes that in rare cases more than one zone applies to a block.

**TAS.** 28 of 29 councils are on the Tasmanian Planning Scheme (a Local
Provisions Schedule each); Kingborough is still on its Interim Planning Scheme
2015, in a separate LIST layer with different fields. GDAL's VRT union with
FieldStrategy Union turns `ZONE_NO` (Int16) into a string, so the VRT declares
its fields, and then must declare its geometry field too.

**SA.** The Planning and Design Code (statewide since 2021), current zones
only, including coastal waters. Subzones (`PDCodeSubZones_shp.zip`, 316) and
overlays are separate; `LandDevelopmentZones_shp.zip` is the superseded
Development Act zoning. PlanSA's fortnightly bundle
(`prod-static.api.plan.sa.gov.au/Data/PDCodeDatasets_P3_YYYYMMDD.zip`, 480 MB)
has the same zones with a date in the name. Location SA's map services refuse
requests that are not from its viewer. 15 invalid geometries; the Coastal
Waters and Offshore Islands polygon has 940,364 vertices.

## Queensland

No compiled local government zoning is published: none of the 2,101 layers
on `spatial-gis.information.qld.gov.au` is local zoning, and neither
data.qld.gov.au nor QSpatial has it. Councils publishing zoning openly (share
of Queensland's population, ABS ERP 30 June 2025; counts and CRS checked):

All eight below were harvested on 2026-12-01, one file per council
(`zones/state=QLD/<council>.parquet`). Each council's CRS was checked
against banksia's GDA2020 cadastre along shared boundaries (median offset of
zone vertices within 3 m of a cadastre vertex, at a window in each city):
Brisbane and Gold Coast 1.39 m north and 0.59 m east before EPSG:8447, as is
Sunshine Coast's Web Mercator (GDA94 coordinates); Moreton Bay's Web Mercator
holds GDA2020 coordinates (0.0 m); Logan, Townsville, Bundaberg and Rockhampton
are GDA2020. After the harvest every council is within 2 cm.

| Council | Share | Endpoint | Licence | Zones | Notes |
|---|---|---|---|---|---|
| Brisbane | 24.3% | `services2.arcgis.com/dEKgZETqwmDAh1rP/arcgis/rest/services/Zoning_opendata/FeatureServer/0` | CC BY 4.0 | 26,266 | EPSG:28356 (GDA94); `ZONE_CODE`, `LVL1_ZONE`, `LVL2_ZONE` |
| Gold Coast | 12.2% | `services-ap1.arcgis.com/lnVW0dLI3fvST2hd/arcgis/rest/services/City_Plan_Version_13_Open_Data/FeatureServer/4` | CC BY 4.0 | 20,530 | GDA94; URL names the plan version; no code field |
| Moreton Bay | 9.4% | `services-ap1.arcgis.com/152ojN3Ts9H3cdtl/arcgis/rest/services/ZM_Zones_Dissolved_WebMercator_OpenData/FeatureServer/0` | CC BY 4.0 | 13,950 | 3857 holding GDA2020 coordinates; data from October 2024, older than the scheme in force |
| Logan | 7.1% | `arcgis.lcc.wspdigital.com/server/rest/services/LoganHub/Logan_Planning_Scheme_v9_2_TLPI_No_1_2024_20250527/MapServer/368` | CC BY 3.0 AU | 6,920 | dated URL on a consultant's host |
| Sunshine Coast | 6.7% | `services-ap1.arcgis.com/YQyt7djuXN7rQyg4/arcgis/rest/services/PlanningScheme_Zoning_SCC/FeatureServer/5` | CC BY 3.0 AU (and the council's terms) | 106,204 | 3857 holding GDA94 coordinates; edited January 2024; split by parcel |
| Townsville | 3.6% | `services6.arcgis.com/3VCE6mezZtwKJeIR/arcgis/rest/services/TCC_City_Planning_Scheme_Zoning_GDA2020/FeatureServer/0` | CC BY 4.0 | 89,395 | EPSG:7855; split by parcel |
| Bundaberg | 1.9% | data.gov.au `brc_zoning.gdb.zip` (layer `BRC_Planning_Scheme_Zones`) | CC BY 4.0 | 56,050 | file; EPSG:7856; split by parcel, one polygon per strata lot |
| Rockhampton | 1.5% | `services-ap1.arcgis.com/hx2J5p82likyGt5G/arcgis/rest/services/Land_Use_Zones/FeatureServer/0` | CC BY 4.0 | 48,456 | EPSG:7856; zone in `Zone_Lable`; split by parcel, one polygon per strata lot; 212 polygons with no zone |

Brisbane, Gold Coast, Moreton Bay, Logan and Townsville together are 56.6% of
Queensland's population; with Sunshine Coast, Bundaberg and Rockhampton,
66.7%. Not open: Ipswich (City Plan 2025 not published), Cairns (none found),
Toowoomba (Other, non-commercial). The councils share the Queensland Planning
Provisions zone names (`LVL1_ZONE`), the natural key for a crosswalk.
Priority Development Areas override local zoning
(`PlanningCadastre/StatePlanning/MapServer/35`). ShapingSEQ's regional land
use categories (`StatePlanning/MapServer/140`, CC BY 3.0 AU) are regional
plan categories, not zoning.
