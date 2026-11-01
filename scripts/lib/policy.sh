#!/usr/bin/env bash
# Construye políticas de Fabric desde su definición estructurada.
# Un nodo de política es YAML: {type: all|any|n_of, n: <N>, role: peer, group: <grupo> | orgs: [..]}

msp_of() { # org-id -> MSP id
  local m; m=$(ID="$1" yq '.orgs[] | select(.id == strenv(ID)) | .msp' "$NET_FILE")
  [ -n "$m" ] || die "La organización '$1' no existe en config/network.yaml"
  echo "$m"
}

policy_orgs() { # nodo -> ids de org, uno por línea
  local node=$1 g
  g=$(printf '%s\n' "$node" | yq '.group // ""')
  if [ -n "$g" ]; then
    local out; out=$(GROUP=$g yq '.groups | to_entries | .[] | select(.key == strenv(GROUP)) | .value[]' "$NET_FILE")
    [ -n "$out" ] || die "El grupo '$g' no existe en config/network.yaml"
    echo "$out"
  else
    printf '%s\n' "$node" | yq '.orgs[]'
  fi
}

policy_expr() { # nodo -> expresión (AND(...), OR(...), OutOf(n,...))
  local node=$1 type role n msps="" o count=0
  type=$(printf '%s\n' "$node" | yq '.type')
  role=$(printf '%s\n' "$node" | yq '.role // "peer"')
  n=$(printf '%s\n' "$node" | yq '.n // 0')
  while IFS= read -r o; do
    [ -n "$o" ] || continue
    msps="${msps:+$msps,}'$(msp_of "$o").${role}'"
    count=$((count + 1))
  done < <(policy_orgs "$node")
  [ "$count" -gt 0 ] || die "Política sin organizaciones: $node"
  case "$type" in
    all)  echo "AND($msps)" ;;
    any)  echo "OR($msps)" ;;
    n_of) { [ "$n" -ge 1 ] && [ "$n" -le "$count" ]; } || die "n=$n fuera de rango (1..$count) en: $node"
          echo "OutOf($n,$msps)" ;;
    *)    die "Tipo de política desconocido '$type' en: $node" ;;
  esac
}
