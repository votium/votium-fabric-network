#!/usr/bin/env bash
# Muestra la configuración resuelta y las políticas generadas (no necesita cluster).
source "$(dirname "$0")/lib.sh"
cc_validate
echo "Entorno:      $ENV   ($ENV_FILE)"
echo "Namespace:    $NS    Dominio: $DOMAIN    Contexto: $KUBE_CONTEXT"
echo "Canal:        $CHANNEL_NAME"
echo "Orgs:         $NUM_ORGS ($(net '.orgs[].id' | tr '\n' ' '))   Peers por org: $PEERS_PER_ORG   Orderers: $NUM_ORDERERS"
echo "Versiones:    fabric $FABRIC_VERSION, ca $FABRIC_CA_VERSION, couchdb $COUCHDB_VERSION, builder $BUILDER_VERSION"
echo "Estado:       build/$ENV"
echo
echo "Políticas del canal:"
echo "  Admins:               $(policy_expr "$(net .channel_policies.admins)")"
echo "  LifecycleEndorsement: $(policy_expr "$(net .channel_policies.lifecycle)")"
echo "  Endorsement:          $(policy_expr "$(net .channel_policies.endorsement)")"
echo
echo "Chaincodes (registro: $(images_registry 2>/dev/null || echo 'no resoluble ahora')):"
for cc in $(cc_names); do
  echo "  $cc  v$(cc_field "$cc" .version) seq $(cc_field "$cc" .sequence)  etiqueta $(cc_label "$cc")"
  echo "    política:   $(cc_policy "$cc")"
  echo "    instala en: $(cc_orgs "$cc" | tr '\n' ' ')"
  echo "    imagen:     $(cc_repo "$cc"):$(cc_tag "$cc")"
done
