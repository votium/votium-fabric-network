#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
source "$ROOT/scripts/peer-env.sh"
CH="${CHANNEL_NAME:-votium-channel}"
ORDERER="org0-orderer1.${DOMAIN}:${HTTPS_PORT}"
OTLS="$BUILD/channel-msp/ordererOrganizations/org0/msp/tlscacerts/tlsca-signcert.pem"
set +e
FAILED=0
E="e$(date +%s)"
h() { printf '%s-%s' "$1" "$E" | shasum -a 256 | cut -d' ' -f1; }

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

invoke() {  # invoke <org_cliente> <cc> <json> <orgs_endosantes...>
  local as=$1 cc=$2 args=$3 o; shift 3
  peer_env "$as" peer1
  local pa=()
  for o in "$@"; do
    pa+=(--peerAddresses "$o-peer1.${DOMAIN}:${HTTPS_PORT}"
         --tlsRootCertFiles "$BUILD/channel-msp/peerOrganizations/$o/msp/tlscacerts/tlsca-signcert.pem")
  done
  peer chaincode invoke -o "$ORDERER" --tls --cafile "$OTLS" --clientauth \
    --certfile "$BUILD/tls-clients/$as/tls.crt" --keyfile "$BUILD/tls-clients/$as/tls.key" \
    --connTimeout 20s --waitForEvent --waitForEventTimeout 45s -C "$CH" -n "$cc" -c "$args" "${pa[@]}"
  local rc=$?; sleep 3; return $rc
}
query() { local as=$1 cc=$2 args=$3; peer_env "$as" peer1; peer chaincode query -C "$CH" -n "$cc" -c "$args"; }
total_is() { query org1 voting "$(cargs Voting:GetResults "$E")" | jq -e ".total==$1" >/dev/null; }

echo "Calentando contenedores de chaincode (la primera llamada lanza cada pod)..."
for o in org1 org2 org3 org4 org5; do
  query $o voting         "$(cargs Voting:GetResults warmup)"            >/dev/null 2>&1
  query $o election-admin "$(cargs ElectionAdmin:GetElection warmup)"    >/dev/null 2>&1
  query $o candidates     "$(cargs Candidates:ListCandidates warmup)"    >/dev/null 2>&1
done
echo "Elección de prueba: $E"; echo

# --- election-admin: AND de las 4 orgs ---
expect pass "iniciar elección con Org1+Org2+Org3+Org4" \
  invoke org1 election-admin "$(cargs ElectionAdmin:StartElection "$E" 'Elección de prueba' '{"maxVotes":1}')" org1 org2 org3 org4
expect fail "iniciar elección con solo 3 orgs (política AND de 4)" \
  invoke org1 election-admin "$(cargs ElectionAdmin:StartElection "${E}x" 'Invalida' '{}')" org1 org2 org3
expect fail "   ...la elección inválida NO quedó escrita" \
  query org1 election-admin "$(cargs ElectionAdmin:GetElection "${E}x")"
expect fail "Org5 (auditor) intenta iniciar una elección" \
  invoke org5 election-admin "$(cargs ElectionAdmin:StartElection "${E}y" 'Org5' '{}')" org1 org2 org3 org4

# --- candidates: AND Org1+Org2 ---
expect pass "registrar candidato c1 con Org1+Org2" \
  invoke org1 candidates "$(cargs Candidates:RegisterCandidate "$E" c1 'Candidata Uno')" org1 org2
expect fail "registrar candidato c2 solo con Org1" \
  invoke org1 candidates "$(cargs Candidates:RegisterCandidate "$E" c2 'Candidato Dos')" org1
expect pass "registrar candidato c2 con Org1+Org2" \
  invoke org1 candidates "$(cargs Candidates:RegisterCandidate "$E" c2 'Candidato Dos')" org1 org2

# --- voting: 3 de 4 ---
expect pass "voto con 3 de 4 orgs (Org1+Org2+Org3)" \
  invoke org1 voting "$(cargs Voting:CastVote "$E" c1 "$(h v1)")" org1 org2 org3
expect fail "voto con solo 2 orgs" \
  invoke org1 voting "$(cargs Voting:CastVote "$E" c1 "$(h v2)")" org1 org2
expect pass "   ...el recuento sigue en 1 voto" total_is 1
expect fail "voto duplicado del mismo votante" \
  invoke org1 voting "$(cargs Voting:CastVote "$E" c2 "$(h v1)")" org1 org2 org3
expect fail "voto a un candidato inexistente" \
  invoke org1 voting "$(cargs Voting:CastVote "$E" zzz "$(h v3)")" org1 org2 org3
expect fail "Org5 (auditor) intenta votar" \
  invoke org5 voting "$(cargs Voting:CastVote "$E" c1 "$(h v4)")" org1 org2 org3

# --- Org5: solo lectura ---
expect pass "Org5 consulta resultados desde su peer" query org5 voting "$(cargs Voting:GetResults "$E")"
expect pass "Org5 consulta la elección desde su peer" query org5 election-admin "$(cargs ElectionAdmin:GetElection "$E")"

# --- cierre y conteo: AND de 4 ---
expect pass "cerrar elección con las 4 orgs" \
  invoke org1 election-admin "$(cargs ElectionAdmin:CloseElection "$E")" org1 org2 org3 org4
expect fail "votar con la elección cerrada" \
  invoke org1 voting "$(cargs Voting:CastVote "$E" c1 "$(h v5)")" org1 org2 org3
RES=$(query org1 voting "$(cargs Voting:GetResults "$E")" 2>/dev/null)
expect pass "conteo final con las 4 orgs" \
  invoke org1 election-admin "$(cargs ElectionAdmin:FinalizeCount "$E" "$RES")" org1 org2 org3 org4

echo; echo "Resultado final guardado: $(query org5 election-admin "$(cargs ElectionAdmin:GetElection "$E")" 2>/dev/null | jq -c '{status,results}')"
[ $FAILED -eq 0 ] && echo "Chaincodes y políticas: TODO OK" || { echo "Chaincodes y políticas: HAY FALLOS"; exit 1; }