
#!/usr/bin/env bash
set -euo pipefail

# Copia exclusivamente imágenes linux/arm64 a ECR (AWS Graviton).
# Idempotente: omite las etiquetas que ya existen.
# DRY_RUN=1 muestra las operaciones sin ejecutarlas.
# Requiere: skopeo, aws, yq.

source "$(dirname "$0")/../lib.sh"

[ "$(envc '.images.mirror // false')" = true ] \
  || die "images.mirror=false en $ENV: no hay nada que copiar"

REGION=$(envc '.aws.region // "us-east-1"')
DRY="${DRY_RUN:-0}"
REG=$(images_registry)

echo "Destino: $REG"
echo "Plataforma: linux/arm64 (AWS Graviton)"

if [ "$DRY" != 1 ]; then
  command -v skopeo >/dev/null 2>&1 \
    || die "Hace falta instalar skopeo"

  command -v aws >/dev/null 2>&1 \
    || die "Hace falta instalar AWS CLI"

  PW=$(aws ecr get-login-password --region "$REGION")

  echo "$PW" | skopeo login \
    --username AWS \
    --password-stdin "$REG"

  unset PW
fi

for n in $(net '.images[].name'); do
  src=$(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .source' "$NET_FILE")
  repo=$(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .repo' "$NET_FILE")
  tag=$(net "$(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .tag_from' "$NET_FILE")")

  if [ "$DRY" = 1 ]; then
    echo "  [dry-run] $src:$tag -> $REG/$repo:$tag (linux/arm64)"
    continue
  fi

  if aws ecr describe-images \
    --repository-name "$repo" \
    --image-ids imageTag="$tag" \
    --region "$REGION" >/dev/null 2>&1; then
    echo "  $repo:$tag ya está en ECR"
    continue
  fi

  echo "  copiando $src:$tag (linux/arm64)"

  skopeo copy \
    --override-os linux \
    --override-arch arm64 \
    "docker://$src:$tag" \
    "docker://$REG/$repo:$tag"

  echo "  [OK] $repo:$tag"
done

echo "Mirror de imágenes Graviton completado."
