#!/usr/bin/env bash
# Fase 3: enrolamiento bootstrap, MSP de nodos (como Secrets), admins y MSP de canal.
# Idempotente: se puede relanzar sin duplicar identidades.
source "$(dirname "$0")/../lib.sh"

CA_URL() { echo "https://${1}-ca.${DOMAIN}:${HTTPS_PORT}"; }

enroll_bootstrap() {
  local org=$1 ca="$1-ca" dir="$BUILD/cas/$1-ca"
  mkdir -p "$dir"
  kc get secret "${ca}-tls-cert" -o json | jq -r '.data["ca.crt"]' | base64 -d > "$dir/tlsca-cert.pem"
  if [ -f "$BUILD/enrollments/$org/users/$RCAADMIN_USER/msp/signcerts/cert.pem" ]; then
    echo "  $org: bootstrap ya enrolado"; return
  fi
  retry 5 fabric-ca-client enroll \
    --url "https://${RCAADMIN_USER}:$(node_secret "rcaadmin-$org")@${ca}.${DOMAIN}:${HTTPS_PORT}" \
    --tls.certfiles "$dir/tlsca-cert.pem" \
    --mspdir "$BUILD/enrollments/$org/users/$RCAADMIN_USER/msp"
}

ca_register() { # org id secret type [args extra...]
  local org=$1 id=$2 secret=$3 type=$4 out; shift 4
  if ! out=$(fabric-ca-client register \
        --id.name "$id" --id.secret "$secret" --id.type "$type" \
        --url "$(CA_URL "$org")" \
        --tls.certfiles "$BUILD/cas/${org}-ca/tlsca-cert.pem" \
        --mspdir "$BUILD/enrollments/$org/users/$RCAADMIN_USER/msp" "$@" 2>&1); then
    if grep -q "already registered" <<<"$out"; then echo "  $id ya registrada"
    else echo "$out"; return 1; fi
  fi
}

# Enrola el nodo desde fuera del cluster y guarda su MSP en el Secret <org>-<nodo>-msp
node_msp() { # tipo(peer|orderer) org nodo csr_hosts
  local type=$1 org=$2 node=$3 hosts=$4
  local id="${org}-${node}" ca="${org}-ca" sname="${org}-${node}-msp"
  if kc get secret "$sname" >/dev/null 2>&1; then echo "  $id: Secret $sname ya existe"; return; fi
  local pw dir; pw=$(node_secret "$id"); dir="$BUILD/nodes/$id"
  ca_register "$org" "$id" "$pw" "$type"
  rm -rf "$dir"; mkdir -p "$dir"
  ( export FABRIC_CA_CLIENT_HOME="$dir/client"
    retry 5 fabric-ca-client enroll \
      --url "https://${id}:${pw}@${ca}.${DOMAIN}:${HTTPS_PORT}" \
      --csr.hosts "$hosts" \
      --tls.certfiles "$BUILD/cas/${ca}/tlsca-cert.pem" \
      --mspdir "$dir/msp" )
  msp_config_yaml "$dir/msp" "${org}-ca.pem"
  kc create secret generic "$sname" \
    --from-file=cert.pem="$dir/msp/signcerts/cert.pem" \
    --from-file=key.pem="$(ls "$dir"/msp/keystore/*_sk | head -1)" \
    --from-file=ca.pem="$(ls "$dir"/msp/cacerts/*.pem | head -1)" \
    --from-file=config.yaml="$dir/msp/config.yaml"
  rm -rf "$dir"   # la clave queda solo en el Secret
  echo "  $id: Secret $sname creado"
}

org_admin() {
  local org=$1 id="${1}admin" ca="${1}-ca"
  local dir="$BUILD/enrollments/$org/users/$id"
  if [ -f "$dir/msp/keystore/key.pem" ]; then echo "  $id ya enrolado"; return; fi
  local secret; secret=$(node_secret "$id")
  ca_register "$org" "$id" "$secret" admin \
    --id.attrs "hf.Registrar.Roles=client,hf.Registrar.Attributes=*,hf.Revoker=true,hf.GenCRL=true,admin=true:ecert,abac.init=true:ecert"
  FABRIC_CA_CLIENT_HOME="$dir" fabric-ca-client enroll \
    --url "https://${id}:${secret}@${ca}.${DOMAIN}:${HTTPS_PORT}" \
    --tls.certfiles "$BUILD/cas/${ca}/tlsca-cert.pem"
  msp_config_yaml "$dir/msp" "${ca}-$(echo "$DOMAIN" | tr -s . -)-${HTTPS_PORT}.pem"
  mv "$dir"/msp/keystore/*_sk "$dir/msp/keystore/key.pem"
  echo "  $id: enrolado"
}

channel_msp() { # org tipo(orderer|peer)
  local org=$1 type=$2 ca="${1}-ca"
  local d="$BUILD/channel-msp/${type}Organizations/${org}/msp"
  mkdir -p "$d/cacerts" "$d/tlscacerts"
  curl -sf --cacert "$BUILD/cas/${ca}/tlsca-cert.pem" "$(CA_URL "$org")/cainfo" \
    | jq -r .result.CAChain | base64 -d > "$d/cacerts/ca-signcert.pem"
  kc get secret "${ca}-tls-cert" -o json | jq -r '.data["ca.crt"]' | base64 -d \
    > "$d/tlscacerts/tlsca-signcert.pem"
  msp_config_yaml "$d" ca-signcert.pem
  echo "  channel-msp ${org}: OK"
}

cmd_bootstrap() { log "Enrolando admin bootstrap de las 6 CAs"
  for n in $(seq 0 $NUM_ORGS); do enroll_bootstrap "org$n"; done; }

cmd_nodes() { log "MSP de orderers y peers (Secrets)"
  for i in $(seq 1 $NUM_ORDERERS); do
    node_msp orderer org0 "orderer$i" "org0-orderer$i"
  done
  for n in $(seq 1 $NUM_ORGS); do for p in $(seq 1 $PEERS_PER_ORG); do
    node_msp peer "org$n" "peer$p" "localhost,org$n-peer$p,org$n-peer-gateway-svc"
  done; done; }

cmd_admins() { log "Admins de las 6 orgs"
  for n in $(seq 0 $NUM_ORGS); do org_admin "org$n"; done; }

cmd_channel_msp() { log "MSP de canal (cacerts + tlscacerts + config.yaml)"
  channel_msp org0 orderer
  for n in $(seq 1 $NUM_ORGS); do channel_msp "org$n" peer; done; }

case "${1:-all}" in
  bootstrap)   cmd_bootstrap ;;
  nodes)       cmd_nodes ;;
  admins)      cmd_admins ;;
  channel-msp) cmd_channel_msp ;;
  all)         cmd_bootstrap; cmd_nodes; cmd_admins; cmd_channel_msp ;;
  *) echo "uso: $0 {bootstrap|nodes|admins|channel-msp|all}"; exit 1 ;;
esac
