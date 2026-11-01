#!/usr/bin/env bash
set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }
log() { printf '\n==> %s\n' "$*"; }

retry() { # retry N comando...
  local n=$1 i; shift
  for i in $(seq 1 "$n"); do "$@" && return 0; echo "  reintento $i/$n..."; sleep 3; done
  return 1
}

kc() { kubectl --context "$KUBE_CONTEXT" -n "$NS" "$@"; }

node_secret() { # secreto aleatorio y estable por identidad (build/<env>/secrets)
  local f="$BUILD/secrets/$1"
  mkdir -p "$BUILD/secrets"
  [ -f "$f" ] || (umask 077; openssl rand -hex 16 > "$f")
  cat "$f"
}

msp_config_yaml() { # dir_msp nombre_del_cert_en_cacerts
  cat > "$1/config.yaml" <<CFG
NodeOUs:
  Enable: true
  ClientOUIdentifier:
    Certificate: cacerts/$2
    OrganizationalUnitIdentifier: client
  PeerOUIdentifier:
    Certificate: cacerts/$2
    OrganizationalUnitIdentifier: peer
  AdminOUIdentifier:
    Certificate: cacerts/$2
    OrganizationalUnitIdentifier: admin
  OrdererOUIdentifier:
    Certificate: cacerts/$2
    OrganizationalUnitIdentifier: orderer
CFG
}
