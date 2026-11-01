.PHONY: prereqs kind-create registry-up traefik-up cert-manager-up cluster-up cluster-down cluster-reset cluster-status cluster-stats

prereqs: ## Verifica herramientas necesarias
	@for t in docker kubectl helm jq yq envsubst peer osnadmin configtxgen fabric-ca-client $(if $(filter local,$(ENV)),kind); do \
	  command -v $$t >/dev/null 2>&1 && echo "OK      $$t" || { echo "FALTA   $$t"; exit 1; }; \
	done
	@bash --version | head -1; yq --version

kind-create:
	$(call require_env,local)
	@if kind get clusters | grep -qx "$(CLUSTER_NAME)"; then echo "El cluster $(CLUSTER_NAME) ya existe"; \
	else kind create cluster --name $(CLUSTER_NAME) --config infra-local/kind-config.yaml; fi
	@for node in $$(kind get nodes --name $(CLUSTER_NAME)); do \
	  docker exec $$node mkdir -p "/etc/containerd/certs.d/localhost:$(REG_PORT)"; \
	  docker exec $$node sh -c 'printf "server = \"http://localhost:$(REG_PORT)\"\n\n[host.\"http://$(REG_NAME):$(REG_PORT)\"]\n  capabilities = [\"pull\", \"resolve\", \"push\"]\n" > /etc/containerd/certs.d/localhost:$(REG_PORT)/hosts.toml'; \
	  docker exec $$node sysctl net.ipv4.conf.all.route_localnet=1; \
	done

registry-up:
	$(call require_env,local)
	@if [ "$$(docker inspect -f '{{.State.Running}}' $(REG_NAME) 2>/dev/null)" != "true" ]; then \
	  docker rm -f $(REG_NAME) >/dev/null 2>&1 || true; \
	  docker run -d --restart always --name $(REG_NAME) -p 127.0.0.1:$(REG_PORT):5000 registry:2; \
	fi
	@docker network connect kind $(REG_NAME) 2>/dev/null || true
	@$(KC) apply -f - <<< '{"apiVersion":"v1","kind":"ConfigMap","metadata":{"name":"local-registry-hosting","namespace":"kube-public"},"data":{"localRegistryHosting.v1":"host: \"localhost:$(REG_PORT)\"\n"}}'

traefik-up:
	$(call require_env,local)
	helm repo add traefik https://traefik.github.io/charts >/dev/null 2>&1 || true
	helm repo update >/dev/null
	helm upgrade --install traefik traefik/traefik --kube-context $(KUBE_CONTEXT) \
	  -n traefik --create-namespace --version $(TRAEFIK_CHART_VERSION) \
	  -f infra-local/traefik-values.yaml --wait --timeout 5m

cert-manager-up:
	$(call require_env,local)
	$(KC) apply -f https://github.com/cert-manager/cert-manager/releases/download/$(CERT_MANAGER_VERSION)/cert-manager.yaml
	@sleep 2
	@for d in cert-manager cert-manager-cainjector cert-manager-webhook; do \
	  $(KC) -n cert-manager rollout status deploy/$$d --timeout=3m; done

cluster-up: kind-create registry-up traefik-up cert-manager-up ## [local] Crea kind, registro, Traefik y cert-manager
	@echo "Cluster $(CLUSTER_NAME) listo"

cluster-down: ## [local] Elimina el cluster kind (conserva el registro)
	$(call require_env,local)
	-kind delete cluster --name $(CLUSTER_NAME)

cluster-reset: cluster-down cluster-up ## [local] Borra y recrea el cluster

cluster-status: ## [local] Estado del cluster y componentes base
	$(call require_env,local)
	@kind get clusters; $(KC) get nodes
	@$(KC) get pods -n traefik; $(KC) get pods -n cert-manager

cluster-stats: ## [local] Consumo de memoria de Docker
	$(call require_env,local)
	@docker stats --no-stream | head -3