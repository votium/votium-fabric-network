.PHONY: lint docs-check check

lint: ## Sintaxis de scripts, rutas antiguas y coherencia de la documentación
	@fail=0; \
	for f in $$(find scripts -name '*.sh'); do bash -n $$f || fail=1; done; \
	if grep -rnE 'scripts/(gen-|channel\.sh|peers\.sh|identities\.sh|lifecycle\.sh|rollout\.sh|ca-secrets|chaincode-package|cc-test|mtls-|raft-test|api-identity)|peer-env' Makefile mk scripts --exclude=dev.mk; then \
	  echo "Hay referencias a rutas antiguas"; fail=1; fi; \
	./scripts/dev/docs-check.sh || fail=1; \
	if command -v shellcheck >/dev/null 2>&1; then shellcheck -S error $$(find scripts -name '*.sh') || fail=1; \
	else echo "(shellcheck no instalado: opcional, brew install shellcheck)"; fi; \
	[ $$fail -eq 0 ] && echo "lint OK"

docs-check: ## Falla si la documentación cita un 'make <target>' inexistente
	./scripts/dev/docs-check.sh

check: lint ## Alias de lint