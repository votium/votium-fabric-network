#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/peer-env.sh"
CH="${CHANNEL_NAME:-votium-channel}"
OTLS="$BUILD/channel-msp/ordererOrganizations/org0/msp/tlscacerts/tlsca-signcert.pem"
set +e
FAILED=0

expect() {  # expect pass|fail nombre comando...
  local want=$1 name=$2 out rc; shift 2
  out=$("$@" 2>&1); rc=$?
  if { [ "$want" = pass ] && [ $rc -eq 0 ]; } || { [ "$want" = fail ] && [ $rc -ne 0 ]; }; then
    echo "OK     $name"
  else
    echo "FALLO  $name (rc=$rc, esperado: $want)"; echo "$out" | tail -3; FAILED=1
  fi
}

fetch() {  # fetch <indice-orderer> [flags extra de cliente TLS...]
  local i=$1 d; shift
  d=$(mktemp -d)
  peer_env org1 peer1
  peer channel fetch newest "$d/b.block" -c "$CH" \
    -o "org0-orderer${i}.${DOMAIN}:${HTTPS_PORT}" \
    --connTimeout 8s --tls --cafile "$OTLS" "$@"
}
good() { fetch "$1" --clientauth \
           --certfile "$BUILD/tls-clients/org1/tls.crt" \
           --keyfile  "$BUILD/tls-clients/org1/tls.key"; }
none() { fetch "$1"; }
fake() {
  local d; d=$(mktemp -d)
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
    -keyout "$d/bad.key" -out "$d/bad.crt" -subj "/CN=intruso" -days 1 2>/dev/null
  fetch "$1" --clientauth --certfile "$d/bad.crt" --keyfile "$d/bad.key"
}

for i in 1 2 3 4 5; do
  expect pass "orderer$i acepta cliente con certificado válido" good "$i"
done
expect fail "orderer1 rechaza cliente SIN certificado"        none 1
expect fail "orderer5 rechaza cliente SIN certificado"        none 5
expect fail "orderer1 rechaza certificado de una CA ajena"    fake 1
expect fail "orderer5 rechaza certificado de una CA ajena"    fake 5

[ $FAILED -eq 0 ] && echo "mTLS de orderers: TODO OK" || { echo "mTLS de orderers: HAY FALLOS"; exit 1; }