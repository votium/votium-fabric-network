#!/usr/bin/env bash
# Genera $OVL/<etapa>/ (kustomize) sobre $OUT según env/<ENV>.yaml. NO editar a mano.
source "$(dirname "$0")/../lib.sh"
[ -d "$OUT" ] || die "Falta $OUT: ejecuta antes scripts/generate/manifests.sh"

SC=$(envc .storage_class)
MIRROR=$(envc '.images.mirror // false')
HARD_NP=$(envc '.hardening.network_policies // false')
HARD_ZONE=$(envc '.hardening.zone_spread // false')
HARD_PDB=$(envc '.hardening.orderer_pdb // false')
REG=""
if [ "$MIRROR" = true ]; then REG=$(images_registry); fi

rm -rf "$OVL"; mkdir -p "$OVL"/{core,cas,orderers,peers}

header() { # etapa
  cat <<EOF
# GENERADO por scripts/generate/overlays.sh - no editar
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../../base/$1
EOF
}

images_block() { # nombres de config/network.yaml (peer, orderer, ca, couchdb, builder)
  [ "$MIRROR" = true ] || return 0
  echo "images:"
  local n
  for n in "$@"; do
    echo "  - name: $(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .match' "$NET_FILE")"
    echo "    newName: $REG/$(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .repo' "$NET_FILE")"
  done
}

sc_patch() { # abre "patches:" con el parche de StorageClass
  cat <<EOF
patches:
  - target:
      kind: PersistentVolumeClaim
    patch: |-
      - op: add
        path: /spec/storageClassName
        value: ${SC}
EOF
}

res_ops() { # clave de .resources, índice de contenedor
  local v; v=$(yq -o=json -I=0 ".resources.$1" "$ENV_FILE")
  [ "$v" != null ] || return 0
  printf '      - op: replace\n        path: /spec/template/spec/containers/%s/resources\n        value: %s\n' "$2" "$v"
}

spread_ops() { # rol, whenUnsatisfiable
  cat <<EOF
      - op: add
        path: /spec/template/spec/topologySpreadConstraints
        value:
          - maxSkew: 1
            topologyKey: topology.kubernetes.io/zone
            whenUnsatisfiable: $2
            labelSelector:
              matchLabels:
                fabric-role: $1
EOF
}

deploy_patch() { # regex-nombre rol when res-clave0 [res-clave1]
  local ops=""
  if [ "$HARD_ZONE" = true ]; then ops="$(spread_ops "$2" "$3")"$'\n'; fi
  ops+="$(res_ops "$4" 0)"$'\n'
  if [ -n "${5:-}" ]; then ops+="$(res_ops "$5" 1)"$'\n'; fi
  [ -n "${ops//[$'\n' ]/}" ] || return 0
  printf '  - target:\n      kind: Deployment\n      name: "%s"\n    patch: |-\n%s' "$1" "$ops"
}

# ---------- core ----------
{
  header core
  if [ "$HARD_NP" = true ]; then echo "  - extras.yaml"; fi
} > "$OVL/core/kustomization.yaml"

if [ "$HARD_NP" = true ]; then
  BE=$(envc .namespaces.backend); TR=$(envc .namespaces.traefik)
  QP=$(envc '.quota.pods // 150'); QR=$(envc '.quota.requests_memory // "24Gi"'); QL=$(envc '.quota.limits_memory // "48Gi"')
  cat > "$OVL/core/extras.yaml" <<EOF
---
apiVersion: v1
kind: LimitRange
metadata:
  name: default-limits
spec:
  limits:
    - type: Container
      default: {memory: 384Mi}
      defaultRequest: {cpu: 25m, memory: 64Mi}
---
apiVersion: v1
kind: ResourceQuota
metadata:
  name: fabric-quota
spec:
  hard:
    pods: "${QP}"
    requests.memory: ${QR}
    limits.memory: ${QL}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-ingress
spec:
  podSelector: {}
  policyTypes: [Ingress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-same-namespace
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
    - from:
        - podSelector: {}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-from-traefik
spec:
  podSelector: {}
  policyTypes: [Ingress]
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: ${TR}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-backend-to-peers
spec:
  podSelector:
    matchLabels:
      fabric-role: peer
  policyTypes: [Ingress]
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: ${BE}
      ports:
        - protocol: TCP
          port: ${PEER_PORT}
EOF
fi

# ---------- cas ----------
{ header cas; images_block ca; sc_patch; deploy_patch "org[0-9]-ca" ca ScheduleAnyway ca; } > "$OVL/cas/kustomization.yaml"

# ---------- orderers ----------
{
  header orderers
  if [ "$HARD_PDB" = true ]; then echo "  - pdb.yaml"; fi
  images_block orderer
  sc_patch
  deploy_patch "org0-orderer[0-9]+" orderer DoNotSchedule orderer
} > "$OVL/orderers/kustomization.yaml"
if [ "$HARD_PDB" = true ]; then
  cat > "$OVL/orderers/pdb.yaml" <<EOF
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: orderers
spec:
  minAvailable: $((NUM_ORDERERS - 1))
  selector:
    matchLabels:
      fabric-role: orderer
EOF
fi

# ---------- peers ----------
{
  header peers
  images_block peer couchdb builder
  sc_patch
  deploy_patch "org[0-9]-peer[0-9]+" peer ScheduleAnyway peer couchdb
} > "$OVL/peers/kustomization.yaml"

echo "$OVL generado ($ENV): $(find "$OVL" -type f | wc -l | tr -d ' ') archivos"
