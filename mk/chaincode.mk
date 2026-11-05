# mk/chaincode.mk
.PHONY: cc-resolve cc-package cc-precheck cc-deploy cc-status cc-up

cc-resolve: ## Muestra repo, tag y digest de cada chaincode (no empaqueta)
	./scripts/chaincode/package.sh resolve

cc-package: ## Resuelve la imagen de cada chaincode y genera su paquete
	./scripts/chaincode/package.sh package

cc-precheck: ## Comprobaciones previas al ciclo de vida
	./scripts/chaincode/lifecycle.sh precheck

cc-deploy: ## install, approve y commit (política, versión y orgs: config/chaincodes.yaml)
	./scripts/chaincode/lifecycle.sh all

cc-status: ## Definiciones confirmadas y pods de chaincode
	./scripts/chaincode/lifecycle.sh status

cc-up: ## Empaquetar y desplegar
	$(MAKE) cc-package
	$(MAKE) cc-deploy