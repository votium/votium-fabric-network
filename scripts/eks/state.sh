#!/usr/bin/env bash
# uso: state.sh pull|push . Sincroniza build/<ENV> (sin manifests) con S3. No hay bloqueo: una sola persona a la vez.
source "$(dirname "$0")/../lib.sh"
[ "$ENV" != local ] || die "state.sh no aplica a local"
BUCKET=$(envc .aws.state_bucket); KEY="fabric/$ENV/build.tgz"
KMS=$(envc '.aws.kms_key_id // ""'); REGION=$(envc .aws.region)
[ "$BUCKET" != CAMBIAR ] || die "Define aws.state_bucket en env/$ENV.yaml"

case "${1:-}" in
  pull)
    if [ -d "$BUILD" ] && [ -n "$(ls -A "$BUILD" 2>/dev/null)" ] && [ "${FORCE:-0}" != 1 ]; then
      echo "build/$ENV ya tiene contenido: no se sobrescribe (FORCE=1 para forzar)"; exit 0
    fi
    if ! aws s3api head-object --bucket "$BUCKET" --key "$KEY" --region "$REGION" >/dev/null 2>&1; then
      echo "No hay estado remoto todavía (primer despliegue)"; exit 0
    fi
    mkdir -p "$ROOT/build"
    aws s3 cp "s3://$BUCKET/$KEY" - --region "$REGION" | tar -xz -C "$ROOT/build"
    echo "Estado restaurado en build/$ENV" ;;
  push)
    [ -d "$BUILD" ] || die "No existe build/$ENV"
    tar --exclude="$ENV/manifests" -czf - -C "$ROOT/build" "$ENV" \
      | aws s3 cp - "s3://$BUCKET/$KEY" --region "$REGION" --sse aws:kms ${KMS:+--sse-kms-key-id "$KMS"}
    echo "Estado guardado en s3://$BUCKET/$KEY" ;;
  *) die "uso: $0 pull|push" ;;
esac
