#!/usr/bin/env bash
# Copia las imágenes de config/network.yaml a ECR. Idempotente: salta las etiquetas ya publicadas.
# DRY_RUN=1 solo muestra el plan. Requiere skopeo o docker buildx.
source "$(dirname "$0")/../lib.sh"
[ "$(envc '.images.mirror // false')" = true ] || die "images.mirror=false en $ENV: no hay nada que copiar"
REGION=$(envc '.aws.region // "us-east-1"'); DRY="${DRY_RUN:-0}"
REG=$(images_registry)
echo "Destino: $REG"

if [ "$DRY" != 1 ]; then
  command -v skopeo >/dev/null 2>&1 || docker buildx version >/dev/null 2>&1 || die "Hace falta skopeo o docker buildx"
  PW=$(aws ecr get-login-password --region "$REGION")
  echo "$PW" | docker login --username AWS --password-stdin "$REG" >/dev/null
fi

for n in $(net '.images[].name'); do
  src=$(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .source' "$NET_FILE")
  repo=$(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .repo' "$NET_FILE")
  tag=$(net "$(IMG=$n yq '.images[] | select(.name == strenv(IMG)) | .tag_from' "$NET_FILE")")
  if [ "$DRY" = 1 ]; then echo "  [dry-run] $src:$tag -> $REG/$repo:$tag"; continue; fi
  if aws ecr describe-images --repository-name "$repo" --image-ids imageTag="$tag" --region "$REGION" >/dev/null 2>&1; then
    echo "  $repo:$tag ya está en ECR"; continue
  fi
  echo "  copiando $src:$tag"
  if command -v skopeo >/dev/null 2>&1; then
    skopeo copy --all --dest-creds "AWS:$PW" "docker://$src:$tag" "docker://$REG/$repo:$tag"
  else
    docker buildx imagetools create -t "$REG/$repo:$tag" "$src:$tag"
  fi
done
