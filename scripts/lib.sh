#!/usr/bin/env bash
# Cargador común. Los scripts hacen: source "$(dirname "$0")/lib.sh"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/lib/common.sh"
source "$ROOT/scripts/lib/config.sh"
source "$ROOT/scripts/lib/policy.sh"
source "$ROOT/scripts/lib/chaincodes.sh"
source "$ROOT/scripts/lib/peer.sh"
