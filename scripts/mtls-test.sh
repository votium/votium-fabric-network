#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/peer-env.sh"
CH="${CHANNEL_NAME:-votium-channel}"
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

t_con_cert()  { peer_env org1 peer1; peer channel getinfo -c "$CH"; }
t_sin_cert()  { peer_env org1 peer1
                unset CORE_PEER_TLS_CLIENTCERT_FILE CORE_PEER_TLS_CLIENTKEY_FILE
                export CORE_PEER_TLS_CLIENTAUTHREQUIRED=false
                peer channel getinfo -c "$CH"; }
t_cert_falso(){ peer_env org1 peer1
                local d; d=$(mktemp -d)
                openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
                  -keyout "$d/bad.key" -out "$d/bad.crt" -subj "/CN=intruso" -days 1 2>/dev/null
                export CORE_PEER_TLS_CLIENTCERT_FILE="$d/bad.crt" CORE_PEER_TLS_CLIENTKEY_FILE="$d/bad.key"
                peer channel getinfo -c "$CH"; }

expect pass "peer1 de org1 acepta cliente con certificado válido" t_con_cert
expect fail "peer1 de org1 rechaza cliente SIN certificado"        t_sin_cert
expect fail "peer1 de org1 rechaza certificado de una CA ajena"    t_cert_falso

[ $FAILED -eq 0 ] && echo "mTLS de peers: TODO OK" || { echo "mTLS de peers: HAY FALLOS"; exit 1; }