#!/usr/bin/env bash
# uso: rollout.sh status|restart <cas|orderers|peers> [pausa_seg]
source "$(dirname "$0")/../lib.sh"
action=${1:?acción}; group=${2:?grupo}; pause=${3:-0}
deploys() {
  local n i p
  case "$group" in
    cas)      for n in $(seq 0 "$NUM_ORGS"); do echo "org$n-ca"; done ;;
    orderers) for i in $(seq 1 "$NUM_ORDERERS"); do echo "org0-orderer$i"; done ;;
    peers)    for n in $(seq 1 "$NUM_ORGS"); do for p in $(seq 1 "$PEERS_PER_ORG"); do echo "org$n-peer$p"; done; done ;;
    *) die "grupo desconocido: $group" ;;
  esac
}
case "$action" in
  status)  for d in $(deploys); do kc rollout status "deploy/$d" --timeout=300s; done ;;
  restart) for d in $(deploys); do
             kc rollout restart "deploy/$d"; kc rollout status "deploy/$d" --timeout=300s
             if [ "$pause" -gt 0 ]; then sleep "$pause"; fi
           done ;;
  *) die "acción desconocida: $action" ;;
esac
