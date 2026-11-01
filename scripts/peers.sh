#!/usr/bin/env bash
# Fase 6: certs de cliente TLS, join de los 10 peers, estado.
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/peer-env.sh"
CHANNEL_NAME="${CHANNEL_NAME:-votium-channel}"

each_peer() {  # each_peer funcion  -> funcion org peer, para los 10 peers
  local n p
  for n in $(seq 1 "$NUM_ORGS"); do
    for p in $(seq 1 "$PEERS_PER_ORG"); do "$@" "org$n" "peer$p"; done
  done
}

cmd_tls_clients() {
  log "Descargando certificados de cliente TLS (build/tls-clients)"
  local n org d
  for n in $(seq 1 "$NUM_ORGS"); do
    org="org$n"; d="$BUILD/tls-clients/$org"; mkdir -p "$d"
    kc get secret "${org}-client-tls-cert" -o json | jq -r '.data["tls.crt"]' | base64 -d > "$d/tls.crt"
    (umask 077; kc get secret "${org}-client-tls-cert" -o json | jq -r '.data["tls.key"]' | base64 -d > "$d/tls.key")
    echo "  $org: OK"
  done
}

join_one() {
  local org=$1 peer=$2 out
  peer_env "$org" "$peer"
  out=$(peer channel list 2>&1 || true)
  if grep -q "$CHANNEL_NAME" <<<"$out"; then echo "  $org-$peer: ya unido"; return; fi
  retry 8 peer channel join -b "$BUILD/genesis_block.pb"
  echo "  $org-$peer: unido"
}

cmd_join() {
  [ -f "$BUILD/genesis_block.pb" ] || { echo "Falta el génesis: make channel-genesis"; exit 1; }
  cmd_tls_clients
  log "Uniendo los 10 peers a $CHANNEL_NAME"
  each_peer join_one
}

status_one() {
  local org=$1 peer=$2 h l
  peer_env "$org" "$peer"
  h=$(peer channel getinfo -c "$CHANNEL_NAME" 2>&1 | grep -o '"height":[0-9]*' || echo "ERROR")
  if kc logs "deploy/${org}-${peer}" -c main --tail=3000 2>/dev/null | grep -qi "elected as a leader"; then
    l="LIDER-DE-ORG"; else l="-"; fi
  printf '%-12s %-14s %s\n' "${org}-${peer}" "$h" "$l"
}

cmd_status() {
  log "Estado de los 10 peers (altura del ledger y líder gossip)"
  printf '%-12s %-14s %s\n' PEER ALTURA LIDER
  each_peer status_one
}

cmd_couch() {
  log "Bases de datos CouchDB del peer1 de cada org"
  local pw n; pw=$(kc get secret couchdb-credentials -o jsonpath='{.data.password}' | base64 -d)
  for n in $(seq 1 "$NUM_ORGS"); do
    echo "org$n-peer1: $(kc exec "deploy/org$n-peer1" -c couchdb -- curl -s -u "admin:$pw" localhost:5984/_all_dbs)"
  done
}

case "${1:-}" in
  tls-clients) cmd_tls_clients ;;
  join)        cmd_join ;;
  status)      cmd_status ;;
  couch)       cmd_couch ;;
  *) echo "uso: $0 {tls-clients|join|status|couch}"; exit 1 ;;
esac