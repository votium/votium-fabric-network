#!/usr/bin/env bash
# uso: chaincode-package.sh [package|check] [chaincode...]
# Construye, publica y empaqueta (tipo k8s) cada chaincode de config/chaincodes.yaml.
source "$(dirname "$0")/../lib.sh"
cc_validate
MODE="${1:-package}"; shift || true
CCS="${*:-$(cc_names | tr '\n' ' ')}"
REGISTRY=$(images_registry)

cmd_package() {
  case "$REGISTRY" in *amazonaws.com*)
    aws ecr get-login-password --region "$(envc .aws.region)" \
      | docker login --username AWS --password-stdin "${REGISTRY%%/*}" ;;
  esac
  local cc img ver d dig lbl
  for cc in $CCS; do
    log "Chaincode $cc"
    ver=$(cc_field "$cc" .version)
    img="$REGISTRY/$(cc_field "$cc" .image_repo)"
    docker build --platform linux/arm64 -t "$img:$ver" "$ROOT/$(cc_field "$cc" .source)"
    docker push "$img:$ver"
    dig=$(docker inspect --format='{{index .RepoDigests 0}}' "$img:$ver" | cut -d@ -f2)
    [ -n "$dig" ] || die "No se obtuvo el digest de $img"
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

cmd_check() {
  local cc img
  for cc in $CCS; do
    img="$REGISTRY/$(cc_field "$cc" .image_repo):$(cc_field "$cc" .version)"
    docker run --rm "$img" node -e "const m=require('./index.js'); console.log('$cc: carga OK,', m.contracts.length, 'contrato(s)')"
  done
}

case "$MODE" in package) cmd_package ;; check) cmd_check ;; *) die "uso: $0 [package|check] [chaincode...]" ;; esac
