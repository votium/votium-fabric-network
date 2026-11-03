#!/usr/bin/env bash
# Fases 4-5: certs TLS de orderers, bloque génesis, join de orderers al canal.
source "$(dirname "$0")/../lib.sh"
CHANNEL_NAME="${CHANNEL_NAME:-votium-channel}"
TLSCA="$BUILD/channel-msp/ordererOrganizations/org0/msp/tlscacerts/tlsca-signcert.pem"
ADM="$BUILD/enrollments/org0/users/org0admin/msp"

osn_args() {  # $1 = índice del orderer; rellena el array OSN
  OSN=(--orderer-address "org0-orderer$1-admin.${DOMAIN}:${HTTPS_PORT}"
       --ca-file "$TLSCA"
       --client-cert "$ADM/signcerts/cert.pem"
       --client-key "$ADM/keystore/key.pem")
}

cmd_genesis() {
  log "Extrayendo certificados TLS de los 5 orderers"
  for i in $(seq 1 "$NUM_ORDERERS"); do
    local d="$BUILD/channel-msp/ordererOrganizations/org0/orderers/org0-orderer$i/tls/signcerts"
    mkdir -p "$d"
    # 'openssl x509' deja solo el primer certificado (el hoja), aunque el secreto traiga cadena
    kc get secret "org0-orderer$i-tls-cert" -o json | jq -r '.data["tls.crt"]' | base64 -d \
      | openssl x509 > "$d/tls-cert.pem"
    echo "  orderer$i: $(openssl x509 -in "$d/tls-cert.pem" -noout -subject)"
  done
  log "Generando bloque génesis de $CHANNEL_NAME"
  FABRIC_CFG_PATH="$BUILD" configtxgen -profile VotiumGenesis \
    -channelID "$CHANNEL_NAME" -outputBlock "$BUILD/genesis_block.pb"
  FABRIC_CFG_PATH="$BUILD" configtxgen -inspectBlock "$BUILD/genesis_block.pb" \
    > "$BUILD/genesis_block.json"
  echo "  OK: $BUILD/genesis_block.pb"
}

cmd_join() {
  [ -f "$BUILD/genesis_block.pb" ] || { echo "Falta el génesis: make channel-genesis"; exit 1; }
  log "Uniendo los 5 orderers a $CHANNEL_NAME"
  for i in $(seq 1 "$NUM_ORDERERS"); do
    osn_args "$i"
    if osnadmin channel list "${OSN[@]}" --channelID "$CHANNEL_NAME" 2>&1 | grep -q consensusRelation; then
      echo "  orderer$i: ya unido"; continue
    fi
    retry 5 osnadmin channel join "${OSN[@]}" \
      --channelID "$CHANNEL_NAME" --config-block "$BUILD/genesis_block.pb"
    echo
  done
}

cmd_status() {
  log "Estado del canal en cada orderer"
  for i in $(seq 1 "$NUM_ORDERERS"); do
    osn_args "$i"
    echo "orderer$i: $(osnadmin channel list "${OSN[@]}" --channelID "$CHANNEL_NAME" 2>&1 | tr -d '\n ')"
  done
  log "Líder Raft (última línea de log relevante por orderer)"
  for i in $(seq 1 "$NUM_ORDERERS"); do
    echo "orderer$i: $(kc logs "deploy/org0-orderer$i" --tail=500 2>/dev/null | grep -iE 'leader' | tail -1 | cut -c1-200)"
  done
}

cmd_remove() {  # solo para desarrollo: saca el canal de los orderers
  for i in $(seq 1 "$NUM_ORDERERS"); do
    osn_args "$i"
    osnadmin channel remove "${OSN[@]}" --channelID "$CHANNEL_NAME" || true; echo
  done
}

case "${1:-}" in
  genesis) cmd_genesis ;;
  join)    cmd_join ;;
  status)  cmd_status ;;
  remove)  cmd_remove ;;
  *) echo "uso: $0 {genesis|join|status|remove}"; exit 1 ;;
esac