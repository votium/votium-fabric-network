#!/usr/bin/env bash
# Traduce env/<ENV>.yaml y config/network.yaml a variables de make: build/env.<ENV>.mk
set -euo pipefail
ENV="${1:-local}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
F="$ROOT/env/$ENV.yaml"; NETF="$ROOT/config/network.yaml"
[ -f "$F" ] || { echo "No existe $F" >&2; exit 1; }
command -v yq >/dev/null 2>&1 || { echo "Falta yq (versión de Mike Farah, v4)" >&2; exit 1; }
mkdir -p "$ROOT/build"
e() { yq "$1" "$F"; }
{
  echo "NS := $(e .namespace)"
  echo "DOMAIN := $(e .domain)"
  echo "HTTPS_PORT := $(e .https_port)"
  echo "KUBE_CONTEXT := $(e .kube_context)"
  echo "PEERS_PER_ORG := $(e .peers_per_org)"
  echo "CHANNEL_NAME := $(yq .network.channel "$NETF")"
  echo "NUM_ORGS := $(yq '.orgs | length' "$NETF")"
  echo "NUM_ORDERERS := $(yq .orderer.count "$NETF")"
  echo "CLUSTER_NAME := $(e '.cluster.kind_name // ""')"
  echo "REG_NAME := $(e '.cluster.registry_name // ""')"
  echo "REG_PORT := $(e '.cluster.registry_port // ""')"
  echo "CERT_MANAGER_VERSION := $(e '.cluster.cert_manager_version // ""')"
  echo "TRAEFIK_CHART_VERSION := $(e '.cluster.traefik_chart_version // ""')"
  echo "export NS DOMAIN HTTPS_PORT KUBE_CONTEXT PEERS_PER_ORG CHANNEL_NAME NUM_ORGS NUM_ORDERERS"
} > "$ROOT/build/env.$ENV.mk"
