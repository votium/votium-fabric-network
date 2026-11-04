# Makefile raíz: elige el entorno y delega en mk/*.mk. ENV=local (por defecto) o ENV=eks
SHELL := $(shell which bash)
ENV ?= local
export ENV

$(shell ./scripts/lib/envmk.sh $(ENV))
ifeq ($(wildcard build/env.$(ENV).mk),)
$(error No se pudo cargar env/$(ENV).yaml: comprueba que exista y que yq (Mike Farah) esté instalado)
endif
include build/env.$(ENV).mk
BUILD := build/$(ENV)

KC = kubectl --context $(KUBE_CONTEXT)

define require_env
@[ "$(ENV)" = "$(1)" ] || { echo "Este target solo existe con ENV=$(1) (actual: $(ENV))"; exit 1; }
endef

.DEFAULT_GOAL := help
.PHONY: help show-config up up-local down

include mk/*.mk

help: ## Muestra esta ayuda
	@echo "Entorno actual: ENV=$(ENV)   (cambia con ENV=local|eks)"; echo
	@awk 'BEGIN{FS=":.*## "} /^[a-zA-Z0-9_-]+:.*## /{printf "  %-22s %s\n",$$1,$$2}' $(MAKEFILE_LIST) | sort

show-config: ## Muestra la configuración resuelta y las políticas
	./scripts/show-config.sh

up: ## Despliegue completo del entorno (local: cluster + red + chaincodes)
	$(MAKE) up-$(ENV)

up-local:
	$(MAKE) cluster-up
	$(MAKE) network-up
	$(MAKE) cc-up
	$(MAKE) gw-identity

down: net-down ## [local] Elimina la red Fabric y su estado generado