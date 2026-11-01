#!/usr/bin/env bash
# Acceso a config/chaincodes.yaml

cc_names() { yq '.chaincodes[].name' "$CC_FILE"; }
cc_field() { CC=$1 yq ".chaincodes[] | select(.name == strenv(CC)) | $2" "$CC_FILE"; }
cc_label() { echo "$1-$(cc_field "$1" .version | tr . -)"; }   # etiqueta del paquete (RFC1035)
cc_policy() { policy_expr "$(CC=$1 yq '.chaincodes[] | select(.name == strenv(CC)) | .policy' "$CC_FILE")"; }
cc_orgs() { # orgs donde se instala
  if [ "$(cc_field "$1" '.install_on | tag')" = '!!seq' ]; then cc_field "$1" '.install_on[]'
  else net '.orgs[].id'; fi
}

cc_validate() {
  local cc label
  for cc in $(cc_names); do
    label=$(cc_label "$cc")
    [[ "$label" =~ ^[a-z]([-a-z0-9]*[a-z0-9])?$ ]] \
      || die "La etiqueta '$label' (chaincode '$cc') no es RFC1035: solo minúsculas, dígitos y '-'"
    # Estimación: el builder compone el nombre del Job con prefijo + etiqueta + sufijos (límite 63)
    [ ${#label} -le 28 ] || echo "AVISO: la etiqueta '$label' es larga; podría superar el límite de nombres de Kubernetes" >&2
    cc_policy "$cc" >/dev/null
    cc_orgs "$cc" >/dev/null
  done
}
