#!/usr/bin/env bash
# Humo de los chaincodes: cada uno responde y expone el contrato y las funciones de config/chaincodes.yaml.
source "$(dirname "$0")/../lib.sh"
source "$ROOT/scripts/lib/testing.sh"
set +e
cc_validate
FAILED=0
MD="$BUILD/chaincode-metadata"; mkdir -p "$MD"

fetch_metadata() { # org cc  (la primera llamada lanza el pod: se reintenta)
  local org=$1 cc=$2 i out
  peer_env "$org" peer1
  for i in 1 2 3 4 5 6; do
    if out=$(peer chaincode query -C "$CHANNEL_NAME" -n "$cc" -c '{"Args":["org.hyperledger.fabric:GetMetadata"]}' 2>/dev/null); then
      printf '%s' "$out"; return 0
    fi
    sleep 5
  done
  return 1
}

check_cc() { # cc org
  local cc=$1 org=$2 contract json got want
  contract=$(cc_contract "$cc")
  json=$(fetch_metadata "$org" "$cc") || { echo "no respondió (¿pod de chaincode caído? kubectl -n $NS get pods | grep $cc)"; return 1; }
  printf '%s' "$json" > "$MD/$cc.json"
  got=$(jq -r --arg c "$contract" '.contracts[$c].transactions[]?.name' <<<"$json" | sort)
  [ -n "$got" ] || { echo "el contrato '$contract' no existe en $cc (contratos: $(jq -r '.contracts | keys | join(",")' <<<"$json"))"; return 1; }
  want=$(cc_functions "$cc" | sort)
  [ "$got" = "$want" ] || { echo "funciones distintas (< esperadas en config, > desplegadas):"; diff <(echo "$want") <(echo "$got"); return 1; }
}

for cc in $(cc_names); do
  orgs=" $(cc_orgs "$cc" | tr '\n' ' ') "
  for org in org1 org5; do
    case "$orgs" in *" $org "*) expect pass "$cc ($(cc_contract "$cc")) responde y coincide con la configuración [$org]" check_cc "$cc" "$org" ;; esac
  done
done

echo; echo "Firmas desplegadas (nombre, parámetros y etiquetas):"
for cc in $(cc_names); do
  [ -f "$MD/$cc.json" ] || continue
  echo "== $cc"
  jq -r --arg c "$(cc_contract "$cc")" '.contracts[$c].transactions[]? |
    "  \(.name)(\((.parameters // []) | map(.name) | join(", ")))  [\((.tag // []) | join(","))]"' "$MD/$cc.json"
done

[ $FAILED -eq 0 ] && echo && echo "Chaincodes: TODO OK" || { echo "Chaincodes: HAY FALLOS"; exit 1; }
