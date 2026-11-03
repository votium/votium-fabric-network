#!/usr/bin/env bash
# Comprueba que cada 'make <target>' citado en README.md y docs/*.md existe en Makefile o mk/*.mk
set -euo pipefail
cd "$(dirname "$0")/../.."
targets=$( { cat Makefile mk/*.mk | grep -oE '^[a-zA-Z0-9_-]+:' | tr -d ':'
             echo stage-core stage-cas stage-orderers stage-peers; } | tr ' ' '\n' | sort -u)
fail=0
while IFS= read -r t; do
  [ -n "$t" ] || continue
  grep -qx "$t" <<<"$targets" || { echo "docs: el target 'make $t' no existe"; fail=1; }
done < <(grep -hoE 'make( ENV=[a-z]+)? [a-z][a-z0-9-]+' README.md docs/*.md 2>/dev/null | awk '{print $NF}' | sort -u)
[ $fail -eq 0 ] && echo "docs-check OK"
exit $fail
