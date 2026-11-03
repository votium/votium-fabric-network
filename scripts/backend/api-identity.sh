#!/usr/bin/env bash
# Registra y enrola identidades tipo client. Sin argumentos usa backend.orgs y backend.explorer de env/<ENV>.yaml.
# Con argumentos: org[:usuario] ... (usuario por defecto: <org>-api)
source "$(dirname "$0")/../lib.sh"
SPECS="$*"
if [ -z "$SPECS" ]; then
  SPECS="$(envc '.backend.orgs[]' | tr '\n' ' ')"
  if [ "$(envc '.backend.explorer | tag')" = '!!map' ]; then
    SPECS="$SPECS $(envc .backend.explorer.org):$(envc .backend.explorer.user)"
  fi
fi
[ -n "${SPECS// /}" ] || die "No hay identidades que crear (backend.orgs vacío)"

for spec in $SPECS; do
  org=${spec%%:*}; user=${spec#*:}
  [ "$user" != "$spec" ] || user="${org}-api"
  ca="${org}-ca"; dir="$BUILD/enrollments/$org/users/$user"
  if [ -f "$dir/msp/signcerts/cert.pem" ]; then echo "  $user ya enrolado"; continue; fi
  [ -f "$BUILD/enrollments/$org/users/$RCAADMIN_USER/msp/signcerts/cert.pem" ] \
    || die "Falta el bootstrap de $org: ejecuta make identities"
  secret=$(node_secret "$user")
  out=$(fabric-ca-client register --id.name "$user" --id.secret "$secret" --id.type client \
          --url "https://${ca}.${DOMAIN}:${HTTPS_PORT}" \
          --tls.certfiles "$BUILD/cas/${ca}/tlsca-cert.pem" \
          --mspdir "$BUILD/enrollments/$org/users/$RCAADMIN_USER/msp" 2>&1) \
    || { grep -q "already registered" <<<"$out" || { echo "$out"; exit 1; }; }
  FABRIC_CA_CLIENT_HOME="$dir" fabric-ca-client enroll \
    --url "https://${user}:${secret}@${ca}.${DOMAIN}:${HTTPS_PORT}" \
    --tls.certfiles "$BUILD/cas/${ca}/tlsca-cert.pem"
  echo "  $user: $(openssl x509 -in "$dir/msp/signcerts/cert.pem" -noout -subject)"
done
