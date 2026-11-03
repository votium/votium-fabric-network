.PHONY: eks-preflight eks-mirror eks-mirror-dry eks-state-pull eks-state-push up-eks

eks-preflight: ## [eks] Comprueba lo que debe dejar Terraform
	$(call require_env,eks)
	./scripts/eks/preflight.sh

eks-mirror: ## [eks] Copia las imágenes de Fabric a ECR
	$(call require_env,eks)
	./scripts/eks/mirror-images.sh

eks-mirror-dry: ## [eks] Muestra qué se copiaría (no usa AWS)
	$(call require_env,eks)
	DRY_RUN=1 ./scripts/eks/mirror-images.sh

eks-state-pull: ## [eks] Restaura build/eks desde S3
	$(call require_env,eks)
	./scripts/eks/state.sh pull

eks-state-push: ## [eks] Guarda build/eks en S3 (claves de admin: no se pueden regenerar)
	$(call require_env,eks)
	./scripts/eks/state.sh push

up-eks:
	$(MAKE) eks-preflight
	$(MAKE) eks-mirror
	$(MAKE) eks-state-pull
	$(MAKE) network-up
	$(MAKE) eks-state-push
	$(MAKE) cc-up
	$(MAKE) backend-identities
	$(MAKE) backend-export
	$(MAKE) eks-state-push
