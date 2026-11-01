#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/peer-env.sh"
CH="${CHANNEL_NAME:-votium-channel}"
OTLS="$BUILD/channel-msp/ordererOrganizations/org0/msp/tlscacerts/tlsca-signcert.pem"
set +e
FAILED=0
E="raft$(date +%s)"

expect() {
  local want=$1 name=$2 out rc; shift 2
  out=$("$@" 2>&1); rc=$?
  if { [ "$want" = pass ] && [ $rc -eq 0 ]; } || { [ "$want" = fail ] && [ $rc -ne 0 ]; }; then
    echo "OK     $name"
  else
    echo "FALLO  $name (rc=$rc, esperado: $want)"; echo "$out" | tail -4; FAILED=1
  fi
}

cargs() { local fn=$1; shift; jq -cn --arg f "$fn" '{function:$f,Args:$ARGS.positional}' --args "$@"; }

# invoke_via <indice_orderer> <id_candidato>
invoke_via() {
  local oi=$1 cid=$2 o
  peer_env org1 peer1
  local pa=()
  for o in org1 org2; do
    pa+=(--peerAddresses "$o-peer1.${DOMAIN}:${HTTPS_PORT}"
         --tlsRootCertFiles "$BUILD/channel-msp/peerOrganizations/$o/msp/tlscacerts/tlsca-signcert.pem")
  done
  peer chaincode invoke -o "org0-orderer${oi}.${DOMAIN}:${HTTPS_PORT}" --tls --cafile "$OTLS" --clientauth \
    --certfile "$BUILD/tls-clients/org1/tls.crt" --keyfile "$BUILD/tls-clients/org1/tls.key" \
    --connTimeout 10s --waitForEvent --waitForEventTimeout 30s \
    -C "$CH" -n candidates -c "$(cargs Candidates:RegisterCandidate "$E" "$cid" "Candidato $cid")" "${pa[@]}"
}
exists() { peer_env org1 peer1
  peer chaincode query -C "$CH" -n candidates -c "$(cargs Candidates:GetCandidate "$E" "$1")"; }

stop_orderer()  { kc scale "deploy/org0-orderer$1" --replicas=0 >/dev/null
                  kc wait --for=delete pod -l "app=org0-orderer$1" --timeout=90s >/dev/null 2>&1
                  echo "  orderer$1 APAGADO"; }
start_orderer() { kc scale "deploy/org0-orderer$1" --replicas=1 >/dev/null
                  kc rollout status "deploy/org0-orderer$1" --timeout=180s >/dev/null
                  echo "  orderer$1 ENCENDIDO"; }
heights() { for i in 1 2 3 4 5; do
    osnadmin channel list --orderer-address "org0-orderer$i-admin.${DOMAIN}:${HTTPS_PORT}" \
      --ca-file "$OTLS" --client-cert "$BUILD/enrollments/org0/users/org0admin/msp/signcerts/cert.pem" \
      --client-key "$BUILD/enrollments/org0/users/org0admin/msp/keystore/key.pem" \
      --channelID "$CH" 2>/dev/null | tr -d '\n ' | sed -n 's/.*"height":\([0-9]*\).*/\1/p' | tr -d '\n'
    echo -n " "; done; echo; }
same_heights() { local h; h=$(heights | tr ' ' '\n' | grep -v '^$' | sort -u | wc -l); [ "$h" -eq 1 ]; }

echo "Alturas iniciales por orderer: $(heights)"
echo "Calentando contenedores de chaincode..."
exists warmup >/dev/null 2>&1

echo; echo "== Fase A: los 5 orderers vivos"
expect pass "transaccion con 5 orderers" invoke_via 1 base

echo; echo "== Fase B: caen 2 orderers (quedan 3 = quorum)"
stop_orderer 1; stop_orderer 2
sleep 20
expect pass "transaccion con 3 orderers vivos (entra por orderer3)" invoke_via 3 con3
expect pass "   ...segunda transaccion con 3 orderers (por orderer4)"  invoke_via 4 con3b

echo; echo "== Fase C: cae el tercero (quedan 2, sin quorum)"
stop_orderer 3
sleep 20
expect fail "transaccion SIN quorum (2 de 5) debe fallar" invoke_via 4 sinquorum

echo; echo "== Fase D: recuperacion"
start_orderer 3; start_orderer 2; start_orderer 1
sleep 30
expect pass "transaccion tras recuperar los 5" invoke_via 5 recuperado
expect pass "   ...se conserva el dato escrito con 3 orderers" exists con3
expect pass "   ...se conserva el dato escrito con 5 orderers"  exists base
expect fail "   ...la transaccion sin quorum NO se confirmo"    exists sinquorum
sleep 15
echo "Alturas finales por orderer: $(heights)"
expect pass "los 5 orderers tienen la misma altura" same_heights

[ $FAILED -eq 0 ] && echo "Tolerancia a fallos Raft: TODO OK" || { echo "Tolerancia a fallos Raft: HAY FALLOS"; exit 1; }