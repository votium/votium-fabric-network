#!/usr/bin/env bash
# uso: package.sh [resolve|package] [chaincode...]
# Las imágenes las publica el pipeline de votium-chaincode (repo ECR votium/cc-<nombre>).
#   source=registry: resuelve el digest de la imagen ya publicada en ECR (EKS)
#   source=build:    construye desde un checkout local de votium-chaincode y publica en el registro local
source "$(dirname "$0")/../lib.sh"
cc_validate
MODE="${1:-package}"; shift || true
CCS="${*:-$(cc_names | tr '\n' ' ')}"
REGISTRY=$(images_registry)
SOURCE=$(envc '.chaincodes.source // "build"')
REGION=$(envc '.aws.region // "us-east-1"')
case "$SOURCE" in build|registry) ;; *) die "chaincodes.source debe ser build o registry (es '$SOURCE')" ;; esac
is_ecr() { [[ "$REGISTRY" == *.amazonaws.com ]]; }
if [ "$SOURCE" = build ] && is_ecr; then die "source=build solo es para registros locales; en ECR usa source=registry"; fi

build_dir() {
  local p; p=$(envc '.chaincodes.build_path // ""'); [ -n "$p" ] || die "Falta chaincodes.build_path en env/$ENV.yaml"
  p=${p//\{name\}/$1}
  case "$p" in /*) echo "$p" ;; *) echo "$ROOT/$p" ;; esac
}

registry_digest() { # cc -> digest en ECR
  local repo tag out; repo=$(cc_repo "$1"); tag=$(cc_tag "$1")
  is_ecr || die "source=registry exige un registro ECR (actual: $REGISTRY)"
  out=$(aws ecr describe-images --repository-name "$repo" --image-ids imageTag="$tag" --region "$REGION" \
        --query 'imageDetails[0].imageDigest' --output text 2>&1) \
    || die "No se encontró $repo:$tag en ECR. ¿Lo publicó el pipeline de votium-chaincode? ($out)"
  case "$out" in sha256:*) echo "$out" ;; *) die "Respuesta inesperada de ECR para $repo:$tag: $out" ;; esac
}

registry_platforms() { # cc digest -> "linux/arm64,linux/amd64" | single | unknown
  aws ecr batch-get-image --repository-name "$(cc_repo "$1")" --image-ids imageDigest="$2" --region "$REGION" \
    --accepted-media-types application/vnd.oci.image.index.v1+json application/vnd.docker.distribution.manifest.list.v2+json \
                           application/vnd.oci.image.manifest.v1+json application/vnd.docker.distribution.manifest.v2+json \
    --query 'images[0].imageManifest' --output text 2>/dev/null \
  | jq -r 'if .manifests then ([.manifests[].platform | select(.architecture != "unknown") | "\(.os)/\(.architecture)"] | join(",")) else "single" end' \
  2>/dev/null || echo unknown
}

build_local() { # cc -> digest (stdout); mensajes a stderr
  local cc=$1 dir img tag dig cmd
  dir=$(build_dir "$cc"); [ -f "$dir/Dockerfile" ] || die "No hay Dockerfile en $dir (chaincodes.build_path en env/$ENV.yaml)"
  img="$REGISTRY/$(cc_repo "$cc")"; tag=$(cc_tag "$cc")
  docker build --platform linux/arm64 -t "$img:$tag" "$dir" >&2
  cmd=$(docker inspect --format '{{json .Config.Entrypoint}} {{json .Config.Cmd}}' "$img:$tag")
  grep -q 'peer.address' <<<"$cmd" \
    || echo "AVISO: el arranque de $cc no menciona --peer.address; si no lee CORE_PEER_ADDRESS el pod fallará: $cmd" >&2
  docker push "$img:$tag" >&2
  dig=$(docker inspect --format='{{index .RepoDigests 0}}' "$img:$tag" | cut -d@ -f2)
  [ -n "$dig" ] || die "No se obtuvo el digest de $img"
  echo "$dig"
}

cmd_resolve() {
  local cc dig pin note
  echo "Origen: $SOURCE   Registro: $REGISTRY"
  printf '%-12s %-26s %-10s %-72s %s\n' CHAINCODE REPO TAG DIGEST ESTADO
  for cc in $CCS; do
    pin=$(cc_digest_pin "$cc")
    if [ "$SOURCE" = registry ]; then
      dig=$(registry_digest "$cc")
      if [ -z "$pin" ]; then note="digest sin fijar"; elif [ "$pin" = "$dig" ]; then note="fijado OK"; else note="NO COINCIDE con image_digest"; fi
    else dig="(se calcula al construir desde $(build_dir "$cc"))"; note="-"; fi
    printf '%-12s %-26s %-10s %-72s %s\n' "$cc" "$(cc_repo "$cc")" "$(cc_tag "$cc")" "$dig" "$note"
  done
}

cmd_package() {
  local cc dig pin plat d lbl img
  for cc in $CCS; do
    log "Chaincode $cc"
    img="$REGISTRY/$(cc_repo "$cc")"
    if [ "$SOURCE" = registry ]; then
      dig=$(registry_digest "$cc"); pin=$(cc_digest_pin "$cc")
      [ -z "$pin" ] || [ "$pin" = "$dig" ] || die "$cc: el digest en ECR ($dig) no coincide con image_digest ($pin)"
      [ -n "$pin" ] || echo "  AVISO: sin image_digest fijado; se usa el actual de ECR"
      plat=$(registry_platforms "$cc" "$dig")
      case "$plat" in
        *linux/arm64*) echo "  plataformas: $plat" ;;
        single|unknown) echo "  AVISO: arquitectura no verificable ($plat); los nodos son arm64" ;;
        *) die "$cc: la imagen no incluye linux/arm64 (plataformas: $plat)" ;;
      esac
    else
      dig=$(build_local "$cc")
    fi
    d="$BUILD/chaincode/$cc"; rm -rf "$d"; mkdir -p "$d"
    lbl=$(cc_label "$cc")
    printf '{"name":"%s","digest":"%s"}\n' "$img" "$dig" > "$d/image.json"
    printf '{"type":"k8s","label":"%s"}\n' "$lbl" > "$d/metadata.json"
    COPYFILE_DISABLE=1 tar --no-xattrs -C "$d" -zcf "$d/code.tar.gz" image.json 2>/dev/null \
      || COPYFILE_DISABLE=1 tar -C "$d" -zcf "$d/code.tar.gz" image.json
    COPYFILE_DISABLE=1 tar --no-xattrs -C "$d" -zcf "$d/$cc.tgz" code.tar.gz metadata.json 2>/dev/null \
      || COPYFILE_DISABLE=1 tar -C "$d" -zcf "$d/$cc.tgz" code.tar.gz metadata.json
    rm "$d/code.tar.gz"
    echo "  paquete: $d/$cc.tgz  ($dig)"
  done
}

case "$MODE" in resolve) cmd_resolve ;; package) cmd_package ;; *) die "uso: $0 [resolve|package] [chaincode...]" ;; esac
