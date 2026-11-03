#!/usr/bin/env bash
# Genera $OUT/ a partir de templates/ y config/fabric/. NO editar $OUT a mano.
source "$(dirname "$0")/../lib.sh"
cd "$ROOT"

VARS='${NS} ${DOMAIN} ${ORG} ${MSP} ${PEER} ${OTHER_PEER} ${ORDERER} ${ORDERER_MSP} ${FABRIC_VERSION} ${FABRIC_CA_VERSION} ${COUCHDB_VERSION} ${BUILDER_VERSION}'
render() { envsubst "$VARS" < "templates/$1" > "$2"; }

kustomization() {  # $1 = directorio de la etapa
  local dir=$1 f
  {
    echo "# GENERADO por scripts/generate/manifests.sh - no editar"
    echo "apiVersion: kustomize.config.k8s.io/v1beta1"
    echo "kind: Kustomization"
    echo "namespace: ${NS}"
    echo "resources:"
    for f in $(cd "$dir" && ls *.yaml | grep -v '^kustomization.yaml$' | sort); do echo "  - $f"; done
  } > "$dir/kustomization.yaml"
}

rm -rf "$OUT"
mkdir -p "$OUT"/{core,cas,orderers,peers}

# ---------- core ----------
render root-tls-cert-issuer.yaml "$OUT/core/root-tls-cert-issuer.yaml"
render builder-rbac.yaml         "$OUT/core/builder-rbac.yaml"
for n in $(seq 0 "$NUM_ORGS"); do
  export ORG="org$n"
  render tls-cert-issuer.yaml "$OUT/core/${ORG}-tls-cert-issuer.yaml"
  mkdir -p "$OUT/core/config/${ORG}"
  sed -e "s/org0-ca/${ORG}-ca/g" -e "s/\${NS}/${NS}/g" \
      config/fabric/fabric-ca-server-config.yaml > "$OUT/core/config/${ORG}/fabric-ca-server-config.yaml"
  if [ "$n" -gt 0 ]; then cp config/fabric/core.yaml "$OUT/core/config/${ORG}/core.yaml"; fi
done
kustomization "$OUT/core"
{
  echo "generatorOptions:"
  echo "  disableNameSuffixHash: true"
  echo "configMapGenerator:"
  for n in $(seq 0 "$NUM_ORGS"); do
    echo "  - name: org${n}-config"
    echo "    files:"
    if [ "$n" -gt 0 ]; then echo "      - config/org${n}/core.yaml"; fi
    echo "      - config/org${n}/fabric-ca-server-config.yaml"
  done
} >> "$OUT/core/kustomization.yaml"

# ---------- CAs ----------
for n in $(seq 0 "$NUM_ORGS"); do
  export ORG="org$n"
  render ca.yaml "$OUT/cas/${ORG}-ca.yaml"
done
kustomization "$OUT/cas"

# ---------- orderers ----------
unset ORG
export ORDERER_MSP
for i in $(seq 1 "$NUM_ORDERERS"); do
  export ORDERER="orderer$i"
  render orderer.yaml "$OUT/orderers/org0-${ORDERER}.yaml"
done
kustomization "$OUT/orderers"

# ---------- peers ----------
unset ORDERER
for n in $(seq 1 "$NUM_ORGS"); do
  export ORG="org$n" MSP="$(msp_of "org$n")"
  render peer-gateway.yaml   "$OUT/peers/${ORG}-peer-gateway.yaml"
  render client-tls-cert.yaml "$OUT/peers/${ORG}-client-tls-cert.yaml"
  for p in $(seq 1 "$PEERS_PER_ORG"); do
    export PEER="peer$p"
    if [ "$PEERS_PER_ORG" -eq 1 ]; then export OTHER_PEER="peer1"
    elif [ "$p" -eq 1 ]; then export OTHER_PEER="peer2"; else export OTHER_PEER="peer1"; fi
    render peer.yaml "$OUT/peers/${ORG}-${PEER}.yaml"
  done
done
kustomization "$OUT/peers"

echo "$OUT generado ($ENV): $(find "$OUT" -type f | wc -l | tr -d ' ') archivos"
