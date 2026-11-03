#!/usr/bin/env bash
# Secret <org>-ca-config: config del fabric-ca-server con la identidad de bootstrap (contraseña aleatoria)
source "$(dirname "$0")/../lib.sh"
OUT="${OUT:-base}"
for n in $(seq 0 "$NUM_ORGS"); do
  s="org$n-ca-config"
  if kc get secret "$s" >/dev/null 2>&1; then echo "  $s ya existe"; continue; fi
  src="$ROOT/$OUT/core/config/org$n/fabric-ca-server-config.yaml"
  [ -f "$src" ] || { echo "Falta $src: ejecuta make generate"; exit 1; }
  tmp=$(mktemp); chmod 600 "$tmp"
  PW=$(node_secret "rcaadmin-org$n") yq '
    .registry.identities = [{
      "name": "rcaadmin", "pass": strenv(PW), "type": "client", "affiliation": "",
      "attrs": {
        "hf.Registrar.Roles": "*", "hf.Registrar.DelegateRoles": "*", "hf.Revoker": true,
        "hf.IntermediateCA": true, "hf.GenCRL": true, "hf.Registrar.Attributes": "*",
        "hf.AffiliationMgr": true }}]' "$src" > "$tmp"
  kc create secret generic "$s" --from-file=fabric-ca-server-config.yaml="$tmp"
  rm -f "$tmp"
done
