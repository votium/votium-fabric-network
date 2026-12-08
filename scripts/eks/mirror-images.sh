
#!/usr/bin/env bash
set -euo pipefail

# Copia imágenes exclusivamente linux/arm64 a ECR (AWS Graviton).
# Idempotente: omite las etiquetas que ya existen.
# DRY_RUN=1 muestra las operaciones sin ejecutarlas.
# Requiere: Docker, Docker Buildx y AWS CLI.

source "$(dirname "$0")/../lib.sh"

[ "$(envc '.images.mirror // false')" = true ] \
  || die "images.mirror=false en $ENV: no hay nada que copiar"

REGION=$(envc '.aws.region // "us-east-1"')
DRY="${DRY_RUN:-0}"
REG=$(images_registry)

echo "Destino: $REG"
echo "Plataforma: linux/arm64 (AWS Graviton)"

if [ "$DRY" != 1 ]; then
  command -v docker >/dev/null 2>&1 \
    || die "Docker no está instalado"

  command -v aws >/dev/null 2>&1 \
    || die "AWS CLI no está instalado"

  docker buildx version >/dev/null 2>&1 \
    || die "Docker Buildx no está disponible"

  docker info >/dev/null 2>&1 \
    || die "Docker Engine no está disponible"

  aws ecr get-login-password --region "$REGION" \
    | docker login --username AWS --password-stdin "$REG"

  # Crear builder si no existe uno disponible.
  if ! docker buildx inspect >/dev/null 2>&1; then
    docker buildx create --name votium-builder --use
  fi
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

  # Descargar exclusivamente ARM64.
  docker pull --platform linux/arm64 "$src:$tag"

  # Etiquetar para ECR.
  docker tag \
    "$src:$tag" \
    "$REG/$repo:$tag"

  # Publicar en ECR.
  docker push "$REG/$repo:$tag"

  # Limpiar imágenes locales.
  docker image rm "$REG/$repo:$tag" "$src:$tag" >/dev/null 2>&1 || true

  echo "  [OK] $repo:$tag"
done

echo "Mirror de imágenes Graviton completado."
