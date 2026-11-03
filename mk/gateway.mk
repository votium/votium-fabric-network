.PHONY: gw-identity gw-install gw-test gw-test-auditor

gw-identity: ## Crea las identidades del cliente (backend.orgs de env/<ENV>.yaml)
	./scripts/backend/api-identity.sh

gw-install: ## Instala las dependencias del cliente Gateway
	cd gateway-client && npm install @hyperledger/fabric-gateway @grpc/grpc-js

gw-test: ## Cliente Gateway como Org1
	cd gateway-client && ORG=org1 BUILD_DIR=$(CURDIR)/$(BUILD) node src/test.js

gw-test-auditor: ## Cliente Gateway como Org5 (solo lectura)
	cd gateway-client && ORG=org5 BUILD_DIR=$(CURDIR)/$(BUILD) node src/test.js