# Australian Open Spatial Data (banksia)

Openly licensed spatial data from Australia's state and territory custodians,
harvested from their public services into cloud-native formats you can read
in place with DuckDB, GDAL, R or Python, and national open data built on
theirs: Geoscape's G-NAF (the national address file) and Administrative
Boundaries (localities and local government areas), the Commonwealth's
CAPAD (protected areas), and the Australian Bureau of Statistics' statistical
areas (the ASGS, mesh blocks to Greater Capital City Statistical Areas).
Where the states publish the same kind of data, it is joined into one
national dataset. Datasets are added one at a time as candidates are
identified; each has its own folder and README.

Code that built this: https://github.com/mdsumner/banksia (MIT). The data
belongs to its custodians and keeps their licences; each dataset's README
lists them and the attribution they ask for.

## Datasets

| Folder | Dataset | Coverage | Licence |
|---|---|---|---|
| [`cadastre/`](cadastre/README.md) | Land parcels | VIC, NSW, QLD, ACT, TAS: about 12 million parcels (WA, SA and NT are not openly licensed) | CC BY 4.0; TAS CC BY 3.0 AU |
| [`roads/`](roads/README.md) | Road networks | VIC, NSW, QLD, SA, WA, TAS, ACT, and the NT Government's own roads: about 4.2 million segments | CC BY 4.0; TAS CC BY 3.0 AU; NT CC BY |
| [`addresses/`](addresses/README.md) | Addresses (G-NAF) | Every state and territory: about 16.0 million addresses, linked to land parcels by the parcel identifier G-NAF records, and to the ABS's 2026 mesh blocks by G-NAF's own allocation | Open G-NAF EULA: CC BY 4.0 with a use restriction on mailing |
| [`localities/`](localities/README.md) | Suburbs and localities | Every state and territory: 15,669 localities (Geoscape Administrative Boundaries), each with G-NAF's locality id | CC BY 4.0 (Geoscape Australia, licensed by the Commonwealth) |
| [`lgas/`](lgas/README.md) | Local government areas | Every state and territory but the ACT (no LGAs): 564 LGAs and the unincorporated areas, with the LGA-locality links (Geoscape Administrative Boundaries) | CC BY 4.0 (Geoscape Australia, licensed by the Commonwealth) |
| [`protected/`](protected/README.md) | Protected areas | Every state and territory, Commonwealth waters and the external territories: 11,567 protected areas on land and at sea, from national parks to private covenants and marine parks (CAPAD 2024, compiled by DCCEEW from the state and territory agencies) | CC BY 4.0 (Commonwealth of Australia, DCCEEW) |
| [`meshblocks/`](meshblocks/README.md) | Mesh Blocks (ABS ASGS 2026) | Every state and territory: 374,916 mesh blocks, the smallest statistical areas, each with a land use category and the codes of every larger area it lies in | CC BY 4.0 (Commonwealth of Australia, ABS) |
| [`sa1/`](sa1/README.md) | Statistical Areas Level 1 (ABS ASGS 2026) | Every state and territory: 63,484 SA1s | CC BY 4.0 (Commonwealth of Australia, ABS) |
| [`sa2/`](sa2/README.md) | Statistical Areas Level 2 (ABS ASGS 2026) | Every state and territory: 2,570 SA2s | CC BY 4.0 (Commonwealth of Australia, ABS) |
| [`sa3/`](sa3/README.md) | Statistical Areas Level 3 (ABS ASGS 2026) | Every state and territory: 366 SA3s | CC BY 4.0 (Commonwealth of Australia, ABS) |
| [`sa4/`](sa4/README.md) | Statistical Areas Level 4 (ABS ASGS 2026) | Every state and territory: 107 SA4s | CC BY 4.0 (Commonwealth of Australia, ABS) |
| [`gccsa/`](gccsa/README.md) | Greater Capital City Statistical Areas (ABS ASGS 2026) | Every state and territory: 34 GCCSAs (each capital, and the rest of its state) | CC BY 4.0 (Commonwealth of Australia, ABS) |
| [`zones/`](zones/README.md) | Planning zones | VIC, NSW, ACT, TAS, SA, and eight Queensland councils (QLD has no statewide zoning): about 515,000 zone polygons, each with a common zone group (WA and NT are not openly licensed) | CC BY 4.0; TAS, and the Logan and Sunshine Coast councils, CC BY 3.0 AU |

    <dataset>/README.md      what it is, where it came from, how to read it, licences
    <dataset>/...            the data, laid out as that README describes
    manifest/harvest.csv     one row per harvest of every source: when, from which
                             service, the service's own count, rows written,
                             distinct keys, CRS handling, file size
    pmtiles/<dataset>/<id>.pmtiles
                             map tiles of each state file (the core view's columns),
                             for MapLibre and the Portolan Browser
    stac/catalog.json        a STAC catalogue (Portolan profile): one collection per
                             dataset, one item per state file, with sizes, checksums,
                             columns, thumbnails and map styles;
                             stac/collections.parquet lists every asset in one table

A listing with copy-ready examples for every file: https://mdsumner.github.io/banksia/.
On a map: https://browser.portolan-sdi.org/#/external/data.source.coop/mdsumner/banksia/stac/catalog.json

## Conventions

- Straight from the custodian: each source is read from its public service or
  bulk file by GDAL, with the custodian's own field names and types. What a
  harvest does beyond that is written in the dataset's README.
- A national dataset has one CRS, GDA2020 (EPSG:7844 for vector data). Every
  GDA94 to GDA2020 step uses a named transformation, not a library default.
- Vector data is GeoParquet 1.1 with rows sorted by bounding box and a bbox
  covering column, so spatial filters read only the row groups they need.
- Every harvest is logged against the service's own count in
  `manifest/harvest.csv`.
- There is no object versioning: a refresh overwrites in place, and the log
  dates every file.

## Reading

    https://data.source.coop/mdsumner/banksia/<path>                (HTTPS, CORS open, range requests)
    s3://us-west-2.opendata.source.coop/mdsumner/banksia/<path>     (anonymous S3)

- GDAL: `/vsicurl/https://...`, or `/vsis3/us-west-2.opendata.source.coop/...`
  with `AWS_NO_SIGN_REQUEST=YES`.
- DuckDB over S3: first `SET s3_region = 'us-west-2'; SET s3_url_style = 'path';`.
  The dots in the bucket name break virtual-host style TLS.

Examples for each tool are in each dataset's README.

No custodian endorses this collection or any use of it.
