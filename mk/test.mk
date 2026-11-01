.PHONY: test test-chaincode test-mtls-peers test-mtls-orderers test-raft

test-chaincode: ## Casos de políticas de endorsement
	./scripts/cc-test.sh

test-mtls-peers: ## mTLS en peers
	./scripts/mtls-test.sh

test-mtls-orderers: ## mTLS en orderers
	./scripts/mtls-orderer-test.sh

test-raft: ## Tolerancia a fallos Raft (apaga orderers, tarda unos 5 min)
	./scripts/raft-test.sh

test: ## Regresión completa (sin raft)
	$(MAKE) channel-status
	$(MAKE) peers-status
	$(MAKE) cc-status
	$(MAKE) test-chaincode
	$(MAKE) gw-test
	$(MAKE) gw-test-auditor
	$(MAKE) test-mtls-peers
	$(MAKE) test-mtls-orderers