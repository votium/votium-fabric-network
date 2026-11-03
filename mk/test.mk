.PHONY: test test-chaincode test-mtls-peers test-mtls-orderers test-raft

test-chaincode: ## Casos de políticas de endorsement
	./scripts/test/chaincode.sh

test-mtls-peers: ## mTLS en peers
	./scripts/test/mtls-peers.sh

test-mtls-orderers: ## mTLS en orderers
	./scripts/test/mtls-orderers.sh

test-raft: ## Tolerancia a fallos Raft (apaga orderers, tarda unos 5 min)
	./scripts/test/raft.sh

test: ## Regresión completa (sin raft)
	$(MAKE) channel-status
	$(MAKE) peers-status
	$(MAKE) cc-status
	$(MAKE) test-chaincode
	$(MAKE) test-mtls-peers
	$(MAKE) test-mtls-orderers

# $(MAKE) gw-test
# $(MAKE) gw-test-auditor