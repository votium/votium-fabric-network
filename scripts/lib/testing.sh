#!/usr/bin/env bash
# Helpers compartidos por los tests. El script que los usa debe definir FAILED=0.

expect() {  # expect pass|fail nombre comando...
  local want=$1 name=$2 out rc; shift 2
  out=$("$@" 2>&1); rc=$?
  if { [ "$want" = pass ] && [ $rc -eq 0 ]; } || { [ "$want" = fail ] && [ $rc -ne 0 ]; }; then
    echo "OK     $name"
  else
    echo "FALLO  $name (rc=$rc, esperado: $want)"; echo "$out" | tail -4; FAILED=1
  fi
}

# Argumentos JSON para peer chaincode invoke/query: cargs Contrato:Funcion arg1 arg2...
cargs() { local fn=$1; shift; jq -cn --arg f "$fn" '{function:$f,Args:$ARGS.positional}' --args "$@"; }
