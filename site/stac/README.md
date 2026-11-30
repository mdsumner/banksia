# Australian Open Spatial Data (banksia): STAC catalogue

A [STAC](https://stacspec.org) 1.1 catalogue, conforming to the
[Portolan](https://cloudnativegeo.org/blog/2026/09/introducing-portolan/) profile,
of the national datasets in banksia on Source Cooperative
(https://source.coop/mdsumner/banksia).

    catalog.json                                  this catalogue
    collections.parquet                           every asset of every collection and item, one row each
    <dataset>/collection.json                     one collection per dataset (cadastre, roads)
    <dataset>/<dataset>-<state>/<...>.json        one item per state file

Each state file is an item, with its own columns: banksia keeps each
custodian's field names and types, so the files of one dataset differ. The
collection carries the DuckDB core view that gives every state the same
columns (and, for roads, the class crosswalk it uses).

It lives in the store at
https://data.source.coop/mdsumner/banksia/stac/catalog.json: use that one. The
listing site carries a copy for its own pages, but GitHub Pages gzips
.parquet files on the way to a browser and then reports the compressed length,
so browser Parquet readers (the Portolan Browser's among them) read the wrong
bytes for the footer there.

Asset hrefs are absolute HTTPS URLs into the store, so every file can be read in
place (HTTP range requests, CORS open). Each data asset carries its size,
sha2-256 checksum, CRS (EPSG:7844 throughout), row count and columns. Every
state file also has PMTiles map tiles (a `visual` asset), and each collection a
map style (`style`) that draws all its states.

`collections.parquet` (GeoParquet, the geometry is each row's lon/lat bbox) is
the whole catalogue in one read. For example, with DuckDB:

```sql
INSTALL spatial; LOAD spatial; INSTALL httpfs; LOAD httpfs;
SELECT collection, item, href, row_count
FROM 'https://data.source.coop/mdsumner/banksia/stac/collections.parquet'
WHERE list_contains(roles, 'data');
```

- Browse it on a map: https://browser.portolan-sdi.org/#/external/data.source.coop/mdsumner/banksia/stac/catalog.json
- Listing with copy-ready examples for DuckDB, GDAL, R, Python and QGIS:
  https://mdsumner.github.io/banksia/

The data belongs to its custodians and keeps their licences (CC BY 4.0; TAS
CC BY 3.0 AU; NT Creative Commons Attribution with no version stated): each
item names its custodian and licence. No custodian endorses this collection.
Built by https://github.com/mdsumner/banksia (`R/stac.R`).
