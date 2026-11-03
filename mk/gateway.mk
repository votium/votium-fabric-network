.PHONY: gw-identity gw-install gw-test gw-test-auditor

gw-identity: ## Crea las identidades <org>-api del cliente
	./scripts/backend/api-identity.sh org1 org5

gw-install:
	cd gateway-client && npm install @hyperledger/fabric-gateway @grpc/grpc-js

gw-test: ## Cliente Gateway como Org1
	cd gateway-client && ORG=org1 BUILD_DIR=$(CURDIR)/build/$(ENV) node src/test.js

gw-test-auditor: ## Cliente Gateway como Org5 (solo lectura)
	cd gateway-client && ORG=org5 BUILD_DIR=$(CURDIR)/build/$(ENV) node src/test.js