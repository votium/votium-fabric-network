#!/usr/bin/env bash
# Registra y enrola una identidad tipo client (<org>-api) para el backend.
source "$(dirname "$0")/../lib.sh"
ORGS="${*:-org1 org5}"

for org in $ORGS; do
  id="${org}-api"; ca="${org}-ca"
  dir="$BUILD/enrollments/$org/users/$id"
  if [ -f "$dir/msp/signcerts/cert.pem" ]; then echo "  $id ya enrolado"; continue; fi
  [ -f "$BUILD/enrollments/$org/users/$RCAADMIN_USER/msp/signcerts/cert.pem" ] \
    || { echo "Falta el bootstrap de $org: ejecuta make identities"; exit 1; }
  secret=$(node_secret "$id")
  out=$(fabric-ca-client register --id.name "$id" --id.secret "$secret" --id.type client \
          --url "https://${ca}.${DOMAIN}:${HTTPS_PORT}" \
          --tls.certfiles "$BUILD/cas/${ca}/tlsca-cert.pem" \
          --mspdir "$BUILD/enrollments/$org/users/$RCAADMIN_USER/msp" 2>&1) \
    || { grep -q "already registered" <<<"$out" || { echo "$out"; exit 1; }; }
  FABRIC_CA_CLIENT_HOME="$dir" fabric-ca-client enroll \
    --url "https://${id}:${secret}@${ca}.${DOMAIN}:${HTTPS_PORT}" \
    --tls.certfiles "$BUILD/cas/${ca}/tlsca-cert.pem"
  echo "  $id: $(openssl x509 -in "$dir/msp/signcerts/cert.pem" -noout -subject)"
done