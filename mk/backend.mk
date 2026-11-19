.PHONY: backend-identities backend-export backend-export-files backend-export-dry

backend-identities: ## Crea las identidades del backend y de Explorer (env/<ENV>.yaml)
	./scripts/backend/api-identity.sh

backend-export: ## Publica identidades y certificados en Secrets Manager
	./scripts/backend/export.sh

backend-export-files: ## Escribe los JSON del backend en OUT_DIR (desarrollo local)
	@[ -n "$(OUT_DIR)" ] || { echo "Uso: make backend-export-files OUT_DIR=/ruta/.fabric"; exit 1; }
	OUT_DIR="$(OUT_DIR)" ./scripts/backend/export.sh

backend-export-dry: ## Valida la exportación sin escribir en ningún sitio
	DRY_RUN=1 ./scripts/backend/export.sh