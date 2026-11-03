#!/usr/bin/env bash
# Comprueba que Terraform dejó lo necesario. NO instala nada. Sale con error si algo obligatorio falta.
source "$(dirname "$0")/../lib.sh"
cc_validate
[ "$ENV" = eks ] || die "preflight solo aplica a ENV=eks"
FAIL=0; WARN=0
ok()   { echo "OK      $*"; }
bad()  { echo "FALLO   $*"; FAIL=$((FAIL + 1)); }
warn() { echo "AVISO   $*"; WARN=$((WARN + 1)); }
chk()  { local lvl=$1 name=$2; shift 2
         if "$@" >/dev/null 2>&1; then ok "$name"; elif [ "$lvl" = warn ]; then warn "$name"; else bad "$name"; fi; }
K() { kubectl --context "$KUBE_CONTEXT" "$@"; }
REGION=$(envc .aws.region); BUCKET=$(envc .aws.state_bucket); CLUSTER=$(envc .aws.cluster_name)

echo "== Configuración"
[ "$CLUSTER" != CAMBIAR ] && ok "aws.cluster_name definido ($CLUSTER)" || bad "aws.cluster_name sin definir en env/eks.yaml"
[ "$BUCKET"  != CAMBIAR ] && ok "aws.state_bucket definido ($BUCKET)"  || bad "aws.state_bucket sin definir en env/eks.yaml"

echo "== Herramientas y credenciales"
for t in aws kubectl docker jq yq envsubst peer osnadmin configtxgen fabric-ca-client; do
  chk fail "herramienta $t" command -v "$t"
done
chk fail "credenciales AWS" aws sts get-caller-identity
chk fail "contexto de kubectl '$KUBE_CONTEXT' alcanzable" K get --raw /readyz

echo "== Nodos"
NODES=$(K get nodes -o json 2>/dev/null || echo '{"items":[]}')
[ "$(jq '[.items[] | select(.status.conditions[] | select(.type=="Ready" and .status=="True"))] | length' <<<"$NODES")" -ge 3 ] \
  && ok "al menos 3 nodos Ready" || bad "se esperaban al menos 3 nodos Ready"
[ "$(jq -c '[.items[].status.nodeInfo.architecture] | unique' <<<"$NODES")" = '["arm64"]' ] \
  && ok "todos los nodos son arm64" || bad "hay nodos que no son arm64 (las imágenes de chaincode son arm64)"
[ "$(jq '[.items[].metadata.labels["topology.kubernetes.io/zone"]] | unique | length' <<<"$NODES")" -ge 3 ] \
  && ok "nodos repartidos en 3 zonas" || bad "los nodos no cubren 3 zonas"

echo "== Almacenamiento"
SC=$(envc .storage_class)
chk fail "StorageClass $SC existe" K get sc "$SC"
[ "$(K get sc "$SC" -o jsonpath='{.volumeBindingMode}' 2>/dev/null)" = WaitForFirstConsumer ] \
  && ok "$SC con WaitForFirstConsumer" || bad "$SC debe usar volumeBindingMode WaitForFirstConsumer"
chk fail "driver ebs.csi.aws.com instalado" K get csidriver ebs.csi.aws.com

echo "== Componentes del cluster"
chk fail "CRD de cert-manager (certificates)" K get crd certificates.cert-manager.io
chk fail "cert-manager disponible" K -n cert-manager wait --for=condition=Available deploy --all --timeout=5s
chk fail "CRD de Traefik (ingressroutetcps)" K get crd ingressroutetcps.traefik.io
TR=$(envc .namespaces.traefik)
chk fail "Traefik disponible" K -n "$TR" wait --for=condition=Available deploy --all --timeout=5s
LB=$(K -n "$TR" get svc traefik -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
[ -n "$LB" ] && ok "Service traefik con NLB ($LB)" || bad "el Service 'traefik' no tiene hostname de NLB (¿nombre del release distinto?)"
chk warn "AWS Load Balancer Controller presente" bash -c "kubectl --context '$KUBE_CONTEXT' get deploy -A | grep -q aws-load-balancer-controller"
chk warn "vpc-cni con network policy agent" bash -c "kubectl --context '$KUBE_CONTEXT' -n kube-system get ds aws-node -o jsonpath='{.spec.template.spec.containers[*].name}' | grep -q network-policy-agent"
chk warn "metrics-server" K -n kube-system get deploy metrics-server

echo "== Namespaces y permisos"
for ns in "$NS" "$(envc .namespaces.backend)" "$TR"; do chk fail "namespace $ns" K get ns "$ns"; done
LVL=$(K get ns "$NS" -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}' 2>/dev/null || true)
[ "$LVL" = restricted ] && bad "el namespace $NS aplica Pod Security 'restricted' (peers y CouchDB no lo cumplen)" || ok "Pod Security de $NS compatible (${LVL:-sin etiqueta})"
for r in secrets deployments persistentvolumeclaims certificates.cert-manager.io ingressroutetcps.traefik.io; do
  chk fail "permiso create $r en $NS" bash -c "[ \"\$(kubectl --context '$KUBE_CONTEXT' -n '$NS' auth can-i create $r)\" = yes ]"
done

echo "== ECR"
REPOS="$(net '.images[].repo') $(for c in $(cc_names); do cc_field "$c" .image_repo; done)"
for r in $REPOS; do chk fail "repositorio ECR $r" aws ecr describe-repositories --repository-names "$r" --region "$REGION"; done

echo "== S3, DNS y Secrets Manager"
[ "$BUCKET" = CAMBIAR ] || chk fail "bucket de estado accesible" aws s3api head-bucket --bucket "$BUCKET" --region "$REGION"
[ "$BUCKET" = CAMBIAR ] || chk warn "bucket con versionado" bash -c "[ \"\$(aws s3api get-bucket-versioning --bucket '$BUCKET' --query Status --output text)\" = Enabled ]"
chk warn "DNS: org1-ca.$DOMAIN resuelve (solo desde la VPC)" getent hosts "org1-ca.$DOMAIN"
chk warn "Secrets Manager accesible" aws secretsmanager list-secrets --max-results 1 --region "$REGION"

echo; echo "Resultado: $FAIL fallo(s), $WARN aviso(s)"
[ "$FAIL" -eq 0 ]
