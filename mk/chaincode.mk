.PHONY: cc-package cc-check cc-precheck cc-deploy cc-status cc-up

cc-package: ## Construye, publica y empaqueta los chaincodes
	./scripts/chaincode-package.sh package

cc-check: ## Comprueba que cada imagen de chaincode carga
	./scripts/chaincode-package.sh check

cc-precheck:
	./scripts/lifecycle.sh precheck

cc-deploy: ## install, approve y commit (versión, política y orgs: config/chaincodes.yaml)
	./scripts/lifecycle.sh all

cc-status: ## Definiciones confirmadas y pods de chaincode
	./scripts/lifecycle.sh status

cc-up:
	$(MAKE) cc-package
	$(MAKE) cc-deploy