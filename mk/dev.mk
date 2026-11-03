.PHONY: lint

lint: ## Sintaxis de los scripts y referencias a rutas antiguas
	@fail=0; \
	for f in $$(find scripts -name '*.sh'); do bash -n $$f || fail=1; done; \
	if grep -rnE 'scripts/(gen-|channel\.sh|peers\.sh|identities\.sh|lifecycle\.sh|rollout\.sh|ca-secrets|chaincode-package|cc-test|mtls-|raft-test|api-identity)|peer-env' Makefile mk scripts --exclude=dev.mk; then \
	  echo "Hay referencias a rutas antiguas"; fail=1; fi; \
	if command -v shellcheck >/dev/null 2>&1; then shellcheck -S error $$(find scripts -name '*.sh') || fail=1; \
	else echo "(shellcheck no instalado: opcional, brew install shellcheck)"; fi; \
	[ $$fail -eq 0 ] && echo "lint OK"