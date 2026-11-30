.PHONY: harvest publish verify checksums catalog thumbnails pmtiles stac check publish-stac derived
## the store: Source Cooperative's S3 endpoint, bucket = account, prefix = product.
## Credentials from an aws profile (PROFILE, default banksia) whose endpoint_url
## is https://data.source.coop; Source Cooperative keys last about an hour.
## PROFILE= (empty) uses the AWS_* environment instead, with ENDPOINT (as in CI).
PROFILE ?= banksia
ENDPOINT ?= https://data.source.coop
BUCKET ?= s3://mdsumner/banksia
PUBLIC ?= https://data.source.coop/mdsumner/banksia
AWS = aws $(if $(PROFILE),--profile $(PROFILE),--endpoint-url $(ENDPOINT)) s3
PORTOLAN ?= portolan

harvest: ; Rscript R/harvest.R

## every dataset under out/ (and the tiles in out/pmtiles/), the core views (and the roads
## class crosswalk), the harvest log and the store READMEs (store/banksia/README.md at the
## root, <dataset>/README.md beside each); sync resends only what changed, and is safe to
## rerun after a transient error (HTTP 520 on UploadPart happens)
publish:
	$(AWS) sync --only-show-errors --exclude '*.tmp.mbtiles' out/ $(BUCKET)/
	$(AWS) cp --only-show-errors core_schema.sql $(BUCKET)/cadastre/core_schema.sql
	$(AWS) cp --only-show-errors roads_core.sql $(BUCKET)/roads/roads_core.sql
	$(AWS) cp --only-show-errors roads_class.csv $(BUCKET)/roads/roads_class.csv
	$(AWS) cp --only-show-errors manifest/harvest.csv $(BUCKET)/manifest/harvest.csv
	cd store/banksia && for f in $$(find . -name README.md); do \
	  $(AWS) cp --only-show-errors $$f $(BUCKET)/$${f#./}; done

## from the public side: sizes, range reads, CORS, magic bytes (Parquet, PMTiles, PNG)
verify: ; PUBLIC=$(PUBLIC) Rscript R/verify_store.R

## derived from what is in the store, each redoing only what changed (thelist-opendata's steps 5-7):
## checksums -> catalog (site/catalog.json) -> thumbnails, tiles -> STAC
checksums:  ; Rscript R/checksums.R
catalog:    ; Rscript R/catalog.R
thumbnails: ; Rscript R/thumbnails.R
pmtiles:    ; Rscript R/pmtiles.R
## tiles are linked into the catalogue only once live in the store: publish them first
stac: ; Rscript R/stac.R && $(PORTOLAN) stac-geoparquet --catalog site/stac && Rscript R/stac_index.R
check: ; cd site/stac && $(PORTOLAN) check --metadata --data-scope local .
## the catalogue into the store (stac/), beside the data; Pages gets its copy when site/ is merged.
## Objects of a collection no longer in the catalogue are left, unlinked.
publish-stac: ; $(AWS) sync --only-show-errors site/stac/ $(BUCKET)/stac/

## all of it, after a harvest and publish: tiles go up before the catalogue that links them
derived: checksums catalog thumbnails pmtiles
	$(MAKE) publish checksums
	$(MAKE) stac check publish-stac verify
