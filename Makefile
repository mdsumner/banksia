.PHONY: harvest publish verify
## the store: Source Cooperative's S3 endpoint, bucket = account, prefix = product.
## Credentials from an aws profile (PROFILE, default banksia) whose endpoint_url
## is https://data.source.coop; Source Cooperative keys last about an hour.
PROFILE ?= banksia
BUCKET ?= s3://mdsumner/banksia
PUBLIC ?= https://data.source.coop/mdsumner/banksia
AWS = aws --profile $(PROFILE) s3

harvest: ; Rscript R/harvest.R

## every dataset under out/, the core views (and the roads class crosswalk), the harvest log and the store
## READMEs (store/banksia/README.md at the root, <dataset>/README.md beside each);
## sync resends only what changed, and is safe to rerun after a transient error
publish:
	$(AWS) sync --only-show-errors out/ $(BUCKET)/
	$(AWS) cp --only-show-errors core_schema.sql $(BUCKET)/cadastre/core_schema.sql
	$(AWS) cp --only-show-errors roads_core.sql $(BUCKET)/roads/roads_core.sql
	$(AWS) cp --only-show-errors roads_class.csv $(BUCKET)/roads/roads_class.csv
	$(AWS) cp --only-show-errors manifest/harvest.csv $(BUCKET)/manifest/harvest.csv
	cd store/banksia && for f in $$(find . -name README.md); do \
	  $(AWS) cp --only-show-errors $$f $(BUCKET)/$${f#./}; done

## from the public side: sizes, range reads, CORS, Parquet magic bytes
verify: ; PUBLIC=$(PUBLIC) Rscript R/verify_store.R
