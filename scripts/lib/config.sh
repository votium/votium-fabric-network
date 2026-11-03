#!/usr/bin/env bash
# Lee config/network.yaml y env/<ENV>.yaml y exporta las variables que usan los scripts.
command -v yq >/dev/null 2>&1 || die "Falta yq (versión de Mike Farah, v4)"
yq --version 2>&1 | grep -qi mikefarah || die "yq debe ser la versión de Mike Farah (v4)"

ENV="${ENV:-local}"
NET_FILE="$ROOT/config/network.yaml"
CC_FILE="$ROOT/config/chaincodes.yaml"
ENV_FILE="$ROOT/env/$ENV.yaml"
[ -f "$ENV_FILE" ] || die "No existe $ENV_FILE (ENV=$ENV). Entornos disponibles: $(ls "$ROOT/env" | sed 's/\.yaml//' | tr '\n' ' ')"

net()  { yq "$1" "$NET_FILE"; }
envc() { yq "$1" "$ENV_FILE"; }

NS=$(envc .namespace);            DOMAIN=$(envc .domain)
HTTPS_PORT=$(envc .https_port);   KUBE_CONTEXT=$(envc .kube_context)
PEERS_PER_ORG=$(envc .peers_per_org)
CLUSTER_NAME=$(envc '.cluster.kind_name // ""')
CHANNEL_NAME=$(net .network.channel)
FABRIC_VERSION=$(net .fabric.version);       FABRIC_CA_VERSION=$(net .fabric.ca_version)
COUCHDB_VERSION=$(net .fabric.couchdb_version); BUILDER_VERSION=$(net .fabric.builder_version)
ORDERER_MSP=$(net .orderer.msp_id)
NUM_ORGS=$(net '.orgs | length');  NUM_ORDERERS=$(net .orderer.count)
BUILD="$ROOT/build/$ENV"
OUT="$BUILD/manifests/base"
OVL="$BUILD/manifests/overlay"
RCAADMIN_USER=rcaadmin
# Constantes de protocolo: coinciden con las plantillas de templates/
ORDERER_PORT=6050
PEER_PORT=7051
export ENV NS DOMAIN HTTPS_PORT KUBE_CONTEXT PEERS_PER_ORG OUT CLUSTER_NAME CHANNEL_NAME \
       FABRIC_VERSION FABRIC_CA_VERSION COUCHDB_VERSION BUILDER_VERSION ORDERER_MSP \
       NUM_ORGS NUM_ORDERERS BUILD OVL

config_validate() {
  local i
  for i in $(seq 1 "$NUM_ORGS"); do
    [ "$(net ".orgs[$((i-1))].id")" = "org$i" ] || die "orgs[$((i-1))].id debe ser org$i (convención org1..orgN, en orden)"
  done
  { [ "$NUM_ORDERERS" -ge 3 ] && [ $((NUM_ORDERERS % 2)) -eq 1 ]; } || die "orderer.count debe ser impar y >= 3 (quórum Raft)"
  [ "$PEERS_PER_ORG" -ge 1 ] || die "peers_per_org debe ser >= 1"
}
config_validate

# Registro de imágenes de chaincode (resuelve "auto" con la cuenta AWS actual)
images_registry() {
  local r; r=$(envc .images.registry)
  if [ "$r" = auto ]; then
    if [ -n "${ECR_REGISTRY:-}" ]; then echo "$ECR_REGISTRY"; return; fi
    local acct; acct=$(aws sts get-caller-identity --query Account --output text) \
      || die "No se pudo obtener la cuenta AWS (¿credenciales?)"
    r="${acct}.dkr.ecr.$(envc .aws.region).amazonaws.com"
  fi
  echo "$r"
}
