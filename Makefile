.PHONY: harvest gnaf ab capad asgs publish verify checksums catalog thumbnails pmtiles stac check publish-stac derived dispatch
## the store: Source Cooperative's S3 endpoint, bucket = account, prefix = product.
## Credentials from an aws profile (PROFILE, default banksia) whose endpoint_url
## is https://data.source.coop. Keys from the Source Cooperative CLI last 12 hours:
## `source-coop creds --format aws-credentials --profile banksia` prints a current one
## (minted if the last has expired) as a profile for ~/.aws/credentials.
## PROFILE= (empty) uses the AWS_* environment instead, with ENDPOINT (as in CI).
PROFILE ?= banksia
ENDPOINT ?= https://data.source.coop
BUCKET ?= s3://mdsumner/banksia
PUBLIC ?= https://data.source.coop/mdsumner/banksia
AWS = aws $(if $(PROFILE),--profile $(PROFILE),--endpoint-url $(ENDPOINT)) s3
PORTOLAN ?= portolan

harvest: ; Rscript R/harvest.R
## the current G-NAF release into raw/gnaf/ (the addresses' source; quarterly), before harvesting addresses
gnaf: ; Rscript R/gnaf_download.R
## localities and LGAs from the current Administrative Boundaries release into raw/ab/ (quarterly), before harvesting them
ab: ; Rscript R/ab_download.R
## the current CAPAD release (protected areas; every two years) into raw/capad/, before harvesting them
capad: ; Rscript R/capad_download.R
## the ABS's statistical areas (ASGS Edition 4: every level in one GeoPackage) into raw/asgs/, before harvesting mesh blocks to GCCSAs
asgs: ; Rscript R/asgs_download.R

## every dataset under out/ (and the tiles in out/pmtiles/), the core views (one per statistical area level; and the road
## class and zone group crosswalks, the address-parcel link, the LGA-locality links), the harvest log and the store READMEs (store/banksia/README.md at the
## root, <dataset>/README.md beside each); sync resends only what changed, and is safe to
## rerun after a transient error (HTTP 520 on UploadPart happens)
publish:
	$(AWS) sync --only-show-errors --exclude '*.tmp.mbtiles' --exclude '*.parquet.tmp' out/ $(BUCKET)/
	$(AWS) cp --only-show-errors core_schema.sql $(BUCKET)/cadastre/core_schema.sql
	$(AWS) cp --only-show-errors roads_core.sql $(BUCKET)/roads/roads_core.sql
	$(AWS) cp --only-show-errors roads_class.csv $(BUCKET)/roads/roads_class.csv
	$(AWS) cp --only-show-errors addresses_core.sql $(BUCKET)/addresses/addresses_core.sql
	$(AWS) cp --only-show-errors address_parcel.sql $(BUCKET)/addresses/address_parcel.sql
	$(AWS) cp --only-show-errors zones_core.sql $(BUCKET)/zones/zones_core.sql
	$(AWS) cp --only-show-errors zones_class.csv $(BUCKET)/zones/zones_class.csv
	$(AWS) cp --only-show-errors localities_core.sql $(BUCKET)/localities/localities_core.sql
	$(AWS) cp --only-show-errors lgas_core.sql $(BUCKET)/lgas/lgas_core.sql
	$(AWS) cp --only-show-errors protected_core.sql $(BUCKET)/protected/protected_core.sql
	for d in meshblocks sa1 sa2 sa3 sa4 gccsa; do \
	  $(AWS) cp --only-show-errors $${d}_core.sql $(BUCKET)/$$d/$${d}_core.sql || exit 1; done
	[ ! -f raw/ab/lga_locality.csv ] || $(AWS) cp --only-show-errors raw/ab/lga_locality.csv $(BUCKET)/lgas/lga_locality.csv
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

## start the refresh workflow (.github/workflows/refresh.yml) with a fresh 12-hour key:
## the Source Cooperative CLI mints it from its cached login (`source-coop login` once),
## and it goes into the repository's secrets, its expiry into a variable. ONLY= restricts
## the harvest by a regex on <dataset>/<id>, e.g. make dispatch ONLY='^roads/act$'
dispatch:
	@c=$$(source-coop creds --format credential-process) && \
	for k in AccessKeyId:SOURCE_COOP_ACCESS_KEY_ID SecretAccessKey:SOURCE_COOP_SECRET_ACCESS_KEY \
	         SessionToken:SOURCE_COOP_SESSION_TOKEN; do \
	  printf '%s' "$$c" | jq -j ".$${k%%:*}" | gh secret set $${k#*:} || exit 1; done && \
	e=$$(printf '%s' "$$c" | jq -r .Expiration) && gh variable set SOURCE_COOP_KEY_EXPIRES --body "$$e" && \
	echo "secrets set; the key expires $$e" && \
	gh workflow run refresh.yml -f only='$(ONLY)' && echo "started: gh run watch, or gh run list --workflow refresh.yml"
