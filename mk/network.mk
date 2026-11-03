STAGES := core cas orderers peers

.PHONY: generate render-check ns secrets ca-secrets ca-up identities orderers-up orderers-restart \
        channel-genesis channel-orderers channel-status channel-reset \
        peers-up peers-join peers-status peers-restart network-up net-down

generate: ## Genera manifiestos y overlays del entorno
	./scripts/generate/manifests.sh
	./scripts/generate/overlays.sh

render-check: generate ## Valida que kustomize renderiza cada etapa
	@for s in $(STAGES); do \
	  kubectl kustomize $(BUILD)/manifests/overlay/$$s > /dev/null && echo "OK  $$s" || { echo "ERROR  $$s"; exit 1; }; done

ns:
	@$(KC) get ns $(NS) >/dev/null 2>&1 || { \
	  [ "$(ENV)" = "local" ] || { echo "Falta el namespace $(NS) (lo crea Terraform)"; exit 1; }; \
	  $(KC) create ns $(NS); }

secrets: ns
	@$(KC) -n $(NS) get secret couchdb-credentials >/dev/null 2>&1 || \
	  $(KC) -n $(NS) create secret generic couchdb-credentials \
	    --from-literal=username=admin --from-literal=password=$$(openssl rand -hex 16)

ca-secrets: ns
	./scripts/network/ca-secrets.sh

$(addprefix stage-,$(STAGES)): stage-%: ns secrets
	$(KC) apply -k $(BUILD)/manifests/overlay/$*
stage-cas: ca-secrets

ca-up: ## CAs: espera los issuers, despliega y espera el rollout
	$(KC) -n $(NS) wait --for=condition=Ready issuer --all --timeout=90s
	$(MAKE) stage-cas
	./scripts/network/rollout.sh status cas

identities: ## Enrola identidades (bootstrap, nodos, admins) y crea el MSP de canal
	./scripts/network/identities.sh all

orderers-up: ## Despliega los orderers
	$(MAKE) stage-orderers
	$(KC) -n $(NS) wait --for=condition=Ready certificate --all --timeout=180s
	./scripts/network/rollout.sh status orderers

orderers-restart: ## Reinicio secuencial de orderers (mantiene el quórum Raft)
	./scripts/network/rollout.sh restart orderers 15

channel-genesis: ## Genera configtx y el bloque génesis
	./scripts/generate/configtx.sh
	./scripts/network/channel.sh genesis

channel-orderers: ## Une los orderers al canal
	./scripts/network/channel.sh join
	./scripts/network/channel.sh status

channel-status: ## Estado del canal y líder Raft
	./scripts/network/channel.sh status

channel-reset: ## Saca el canal de los orderers (solo desarrollo)
	./scripts/network/channel.sh remove

peers-up: ## Despliega los peers
	$(MAKE) stage-peers
	$(KC) -n $(NS) wait --for=condition=Ready certificate --all --timeout=180s
	./scripts/network/rollout.sh status peers

peers-join: ## Une los peers al canal
	./scripts/network/peers.sh join

peers-status: ## Altura, líder gossip y CouchDB de los peers
	./scripts/network/peers.sh status
	./scripts/network/peers.sh couch

peers-restart: ## Reinicia los peers (p. ej. tras renovar certificados)
	./scripts/network/rollout.sh restart peers 0

network-up: ## Red Fabric completa sobre un cluster ya preparado
	$(MAKE) generate
	$(MAKE) render-check
	$(MAKE) stage-core
	$(MAKE) ca-up
	$(MAKE) identities
	$(MAKE) orderers-up
	$(MAKE) channel-genesis
	$(MAKE) channel-orderers
	$(MAKE) peers-up
	$(MAKE) peers-join

net-down: ## [local] Elimina el namespace y el estado generado (se pierde el ledger)
	$(call require_env,local)
	-$(KC) delete ns $(NS) --wait=true
	rm -rf $(BUILD)