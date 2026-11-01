#!/usr/bin/env bash
# Se carga con: source scripts/peer-env.sh   (requiere haber cargado lib.sh)
peer_env() {  # org(org1..orgN) peer(peer1|peer2)
  local org=$1 peer=$2
  export FABRIC_CFG_PATH="$ROOT/config/fabric"
  export CORE_PEER_TLS_ENABLED=true
  export CORE_PEER_LOCALMSPID="$(msp_of "$org")"
  export CORE_PEER_ADDRESS="${org}-${peer}.${DOMAIN}:${HTTPS_PORT}"
  export CORE_PEER_MSPCONFIGPATH="$BUILD/enrollments/${org}/users/${org}admin/msp"
  export CORE_PEER_TLS_ROOTCERT_FILE="$BUILD/channel-msp/peerOrganizations/${org}/msp/tlscacerts/tlsca-signcert.pem"
  if [ -f "$BUILD/tls-clients/${org}/tls.crt" ]; then
    export CORE_PEER_TLS_CLIENTAUTHREQUIRED=true
    export CORE_PEER_TLS_CLIENTCERT_FILE="$BUILD/tls-clients/${org}/tls.crt"
    export CORE_PEER_TLS_CLIENTKEY_FILE="$BUILD/tls-clients/${org}/tls.key"
  fi
}
