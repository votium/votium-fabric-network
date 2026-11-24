#!/usr/bin/env bash
# Ciclo de vida del chaincode (k8s builder): precheck, install, approve, ready, commit, status.
# Versión, secuencia, política y orgs salen de config/chaincodes.yaml y config/network.yaml.
source "$(dirname "$0")/../lib.sh"
cc_validate
CH="$CHANNEL_NAME"
CCS="${CCS:-$(cc_names | tr '\n' ' ')}"      # CCS="voting" limita la operación a un subconjunto
ORDERER="org0-orderer1.${DOMAIN}:${HTTPS_PORT}"
OTLS="$BUILD/channel-msp/ordererOrganizations/org0/msp/tlscacerts/tlsca-signcert.pem"

lifecycle_orgs() { policy_orgs "$(net .channel_policies.lifecycle)"; }
tls_root() { echo "$BUILD/channel-msp/peerOrganizations/$1/msp/tlscacerts/tlsca-signcert.pem"; }
orderer_args() {  # org -> rellena ORD con flags del orderer (TLS + mTLS)
  ORD=(-o "$ORDERER" --tls --cafile "$OTLS" --clientauth
       --certfile "$BUILD/tls-clients/$1/tls.crt" --keyfile "$BUILD/tls-clients/$1/tls.key"
       --connTimeout 20s)
}
pkg()    { echo "$BUILD/chaincode/$1/$1.tgz"; }
pkg_id() { peer_env org1 peer1; peer lifecycle chaincode calculatepackageid "$(pkg "$1")"; }
# Instala en el peer de peer_env. "already successfully installed" es éxito: pasa cuando
# queryinstalled falla de forma transitoria y el paquete ya estaba instalado.
install_pkg() {
  local out
  out=$(peer lifecycle chaincode install "$1" 2>&1) && { echo "$out"; return 0; }
  if grep -q "already successfully installed" <<<"$out"; then
    echo "  (ya estaba instalado)"; return 0
  fi
  echo "$out" >&2; return 1
}

cmd_precheck() {
  log "Comprobaciones previas"
  local cc img name dig v
  for cc in $CCS; do
    [ -f "$(pkg "$cc")" ] || die "Falta $(pkg "$cc"): ejecuta make cc-package"
    img=$(tar -xzOf "$(pkg "$cc")" code.tar.gz | tar -xzO image.json)
    name=$(jq -r .name <<<"$img"); dig=$(jq -r .digest <<<"$img")
    case "$dig" in sha256:*) ;; *) die "$cc: digest inválido ($dig)" ;; esac
    if [[ "$KUBE_CONTEXT" == kind-* ]]; then
      docker exec "${CLUSTER_NAME}-control-plane" crictl pull "$name@$dig" >/dev/null 2>&1 \
        || die "$cc: el nodo de kind NO puede descargar $name"
      echo "  $cc: el nodo descarga $name@${dig:0:19}..."
    else
      echo "  $cc: $name@${dig:0:19}... (la descarga se comprueba al lanzar el chaincode)"
    fi
  done
  for v in pods secrets; do
    echo "RBAC create $v: $(kubectl --context "$KUBE_CONTEXT" -n "$NS" auth can-i create "$v" --as="system:serviceaccount:$NS:default")"
  done
}

cmd_install() {
  log "Instalando paquetes en todos los peers de cada org ($PEERS_PER_ORG por org)"
  # Cada peer que pueda endosar necesita el paquete: el Gateway reparte entre peer1..peerN,
  # y un peer sin el paquete de la sequence vigente hace fallar el endorsement.
  local cc org id p
  for cc in $CCS; do
    id=$(pkg_id "$cc")
    for org in $(cc_orgs "$cc"); do
      for p in $(seq 1 "$PEERS_PER_ORG"); do
        peer_env "$org" "peer$p"
        if peer lifecycle chaincode queryinstalled 2>/dev/null | grep -q "$id"; then
          echo "  $cc en $org-peer$p: ya instalado"; continue
        fi
        echo "  $cc en $org-peer$p: instalando"
        retry 3 install_pkg "$(pkg "$cc")"
      done
    done
  done
}

cmd_approve() {
  log "approveformyorg (misma definición y política en todas las orgs que lo instalan)"
  local cc org id
  for cc in $CCS; do
    for org in $(cc_orgs "$cc"); do
      peer_env "$org" peer1; orderer_args "$org"
      id=$(pkg_id "$cc")
      echo "  $cc: aprueba $org"
      peer lifecycle chaincode approveformyorg "${ORD[@]}" \
        --channelID "$CH" --name "$cc" --version "$(cc_field "$cc" .version)" \
        --sequence "$(cc_field "$cc" .sequence)" --package-id "$id" \
        --signature-policy "$(cc_policy "$cc")"
    done
  done
}

ready_one() {
  local cc=$1 out msps o
  peer_env org1 peer1
  out=$(peer lifecycle chaincode checkcommitreadiness --channelID "$CH" --name "$cc" \
        --version "$(cc_field "$cc" .version)" --sequence "$(cc_field "$cc" .sequence)" \
        --signature-policy "$(cc_policy "$cc")" --output json)
  msps=$(for o in $(lifecycle_orgs); do msp_of "$o"; done | jq -R . | jq -sc .)
  echo "  $cc: $(jq -c .approvals <<<"$out")"
  jq -e --argjson m "$msps" '.approvals as $a | all($m[]; $a[.] == true)' <<<"$out" >/dev/null
}
cmd_ready() {
  log "checkcommitreadiness (deben aprobar las orgs de LifecycleEndorsement)"
  local cc
  for cc in $CCS; do retry 5 ready_one "$cc"; done
}

cmd_commit() {
  log "commit, endosado por las orgs de LifecycleEndorsement"
  local cc o pa want have
  for cc in $CCS; do
    peer_env org1 peer1; orderer_args org1
    # Compara la secuencia confirmada con la pedida: si solo se mira que exista, un upgrade nunca se confirma.
    want=$(cc_field "$cc" .sequence)
    have=$(peer lifecycle chaincode querycommitted --channelID "$CH" --name "$cc" --output json 2>/dev/null \
           | jq -r '.sequence // 0' 2>/dev/null || echo 0)
    have=${have:-0}
    if [ "$have" -ge "$want" ]; then
      echo "  $cc: ya confirmado (sequence $have)"; continue
    fi
    echo "  $cc: sequence confirmada $have -> $want"
    pa=()
    for o in $(lifecycle_orgs); do
      pa+=(--peerAddresses "$o-peer1.${DOMAIN}:${HTTPS_PORT}" --tlsRootCertFiles "$(tls_root "$o")")
    done
    echo "  $cc: commit"
    peer lifecycle chaincode commit "${ORD[@]}" \
      --channelID "$CH" --name "$cc" --version "$(cc_field "$cc" .version)" \
      --sequence "$(cc_field "$cc" .sequence)" --signature-policy "$(cc_policy "$cc")" "${pa[@]}"
  done
}

cmd_status() {
  log "Definiciones confirmadas en el canal"
  peer_env org1 peer1
  peer lifecycle chaincode querycommitted --channelID "$CH"
  log "Pods de chaincode (se crean en la primera invocación)"
  kc get pods | grep -E 'peer[0-9]+-cc' || echo "(todavía ninguno)"
}

case "${1:-}" in
  precheck) cmd_precheck ;;
  install)  cmd_install ;;
  approve)  cmd_approve ;;
  ready)    cmd_ready ;;
  commit)   cmd_commit ;;
  status)   cmd_status ;;
  all)      cmd_precheck; cmd_install; cmd_approve; sleep 3; cmd_ready; cmd_commit; sleep 3; cmd_status ;;
  *) echo "uso: $0 {precheck|install|approve|ready|commit|status|all}"; exit 1 ;;
esac
