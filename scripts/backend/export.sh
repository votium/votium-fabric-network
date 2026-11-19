#!/usr/bin/env bash
# Entrega las credenciales del backend con el MISMO formato (3 JSON por org) a dos destinos:
#   - Secrets Manager (por defecto, EKS)
#   - archivos, con OUT_DIR=<dir> (desarrollo local): <dir>/<org>/{api-identity,client-tls,connection}.json
# DRY_RUN=1 valida la construcción sin escribir en ningún sitio.
source "$(dirname "$0")/../lib.sh"
DRY="${DRY_RUN:-0}"; OUT_DIR="${OUT_DIR:-}"
if [ "$ENV" = local ] && [ -z "$OUT_DIR" ] && [ "$DRY" != 1 ]; then
  die "En local usa OUT_DIR=<dir> (archivos) o DRY_RUN=1 (no hay Secrets Manager)"
fi
SP=$(envc '.aws.secrets_prefix // "votium/fabric"'); REGION=$(envc '.aws.region // "us-east-1"'); KMS=$(envc '.aws.kms_key_id // ""')
if [ -n "$OUT_DIR" ]; then mkdir -p "$OUT_DIR"; OUT_DIR=$(cd "$OUT_DIR" && pwd); chmod 700 "$OUT_DIR"; fi
TMP=$(mktemp -d); chmod 700 "$TMP"; trap 'rm -rf "$TMP"' EXIT

put() { # nombre archivo
  if [ "$DRY" = 1 ]; then echo "  [dry-run] $1  campos: $(jq -c 'keys' "$2")"; return; fi
  if [ -n "$OUT_DIR" ]; then
    local dest="$OUT_DIR/${1#"$SP"/}.json"
    mkdir -p "$(dirname "$dest")"; chmod 700 "$(dirname "$dest")"
    ( umask 077; cp "$2" "$dest" ); chmod 600 "$dest"
    echo "  $dest"; return
  fi
  if aws secretsmanager describe-secret --secret-id "$1" --region "$REGION" >/dev/null 2>&1; then
    aws secretsmanager put-secret-value --secret-id "$1" --secret-string "file://$2" --region "$REGION" >/dev/null
    echo "  $1: nueva versión"
  else
    aws secretsmanager create-secret --name "$1" --secret-string "file://$2" --region "$REGION" ${KMS:+--kms-key-id "$KMS"} >/dev/null
    echo "  $1: creado"
  fi
}

identity_json() { # org usuario
  local d="$BUILD/enrollments/$1/users/$2" k
  [ -f "$d/msp/signcerts/cert.pem" ] || die "Falta la identidad $2: ejecuta make backend-identities"
  k=$(ls "$d"/msp/keystore/*_sk 2>/dev/null | head -1); [ -n "$k" ] || die "Falta la clave de $2"
  jq -n --arg mspId "$(msp_of "$1")" --rawfile certificate "$d/msp/signcerts/cert.pem" --rawfile privateKey "$k" \
    '{mspId:$mspId, certificate:$certificate, privateKey:$privateKey}'
}

tls_json() { # org
  local c="$BUILD/tls-clients/$1"
  [ -f "$c/tls.crt" ] || die "Faltan los certificados TLS de cliente de $1 (se descargan al unir los peers)"
  jq -n --rawfile cert "$c/tls.crt" --rawfile key "$c/tls.key" \
    --rawfile peerTlsCa "$BUILD/channel-msp/peerOrganizations/$1/msp/tlscacerts/tlsca-signcert.pem" \
    '{cert:$cert, key:$key, peerTlsCa:$peerTlsCa}'
}

connection_json() { # org
  local endpoint="$1-peer-gateway-svc.${NS}.svc.cluster.local:${PEER_PORT}"
  if [ -n "$OUT_DIR" ]; then endpoint="$1-peer1.${DOMAIN}:${HTTPS_PORT}"; fi
  jq -n --arg endpoint "$endpoint" --arg channel "$CHANNEL_NAME" \
    --arg mspId "$(msp_of "$1")" --argjson chaincodes "$(cc_names | jq -R . | jq -sc .)" \
    '{endpoint:$endpoint, channel:$channel, mspId:$mspId, chaincodes:$chaincodes}'
}

log "Publicando credenciales del backend (${OUT_DIR:-Secrets Manager: $SP/})"
for org in $(envc '.backend.orgs[]'); do
  identity_json "$org" "${org}-api" > "$TMP/a.json"; put "$SP/$org/api-identity" "$TMP/a.json"
  tls_json "$org"                   > "$TMP/t.json"; put "$SP/$org/client-tls"   "$TMP/t.json"
  connection_json "$org"            > "$TMP/c.json"; put "$SP/$org/connection"   "$TMP/c.json"
done

if [ "$(envc '.backend.explorer | tag')" = '!!map' ]; then
  EO=$(envc .backend.explorer.org); EU=$(envc .backend.explorer.user)
  log "Publicando credenciales de Explorer..."
  identity_json "$EO" "$EU" > "$TMP/e.json"; put "$SP/explorer/identity" "$TMP/e.json"
fi
