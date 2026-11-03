.PHONY: backend-identities backend-export backend-export-dry

backend-identities: ## Crea las identidades del backend y de Explorer (env/<ENV>.yaml)
	./scripts/backend/api-identity.sh

backend-export: ## Publica identidades y certificados en Secrets Manager
	./scripts/backend/export.sh

backend-export-dry: ## Valida la exportación sin llamar a AWS (también en local)
	DRY_RUN=1 ./scripts/backend/export.sh
