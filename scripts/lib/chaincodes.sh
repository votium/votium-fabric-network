#!/usr/bin/env bash
# Acceso a config/chaincodes.yaml

cc_names()      { yq '.chaincodes[].name' "$CC_FILE"; }
cc_field()      { CC=$1 yq ".chaincodes[] | select(.name == strenv(CC)) | $2" "$CC_FILE"; }
cc_contract()   { cc_field "$1" '.contract // ""'; }
cc_functions()  { cc_field "$1" '.functions[]'; }
cc_digest_pin() { cc_field "$1" '.image_digest // ""'; }
cc_repo() { local r; r=$(cc_field "$1" '.image_repo // ""')
            if [ -n "$r" ]; then echo "$r"; else echo "$(yq .defaults.repo_prefix "$CC_FILE")$1"; fi; }
cc_tag()  { local t; t=$(cc_field "$1" '.image_tag // ""')
            if [ -n "$t" ]; then echo "$t"; else cc_field "$1" .version; fi; }
cc_label()  { echo "$1-$(cc_field "$1" .version | tr . -)"; }   # etiqueta del paquete (RFC1035)
cc_policy() { policy_expr "$(CC=$1 yq '.chaincodes[] | select(.name == strenv(CC)) | .policy' "$CC_FILE")"; }
cc_orgs() { # orgs donde se instala
  if [ "$(cc_field "$1" '.install_on | tag')" = '!!seq' ]; then cc_field "$1" '.install_on[]'
  else net '.orgs[].id'; fi
}

cc_validate() {
  local cc label
  [ "$(cc_names | sort | uniq -d | wc -l | tr -d ' ')" = 0 ] || die "Hay chaincodes duplicados en config/chaincodes.yaml"
  for cc in $(cc_names); do
    label=$(cc_label "$cc")
    [[ "$label" =~ ^[a-z]([-a-z0-9]*[a-z0-9])?$ ]] \
      || die "La etiqueta '$label' (chaincode '$cc') no es RFC1035: solo minúsculas, dígitos y '-'"
    [ ${#label} -le 28 ] || echo "AVISO: la etiqueta '$label' es larga; podría superar el límite de nombres de Kubernetes" >&2
    [ -n "$(cc_contract "$cc")" ]  || die "El chaincode '$cc' no define 'contract'"
    [ -n "$(cc_functions "$cc")" ] || die "El chaincode '$cc' no define 'functions'"
    cc_policy "$cc" >/dev/null
    cc_orgs "$cc" >/dev/null
  done
}
