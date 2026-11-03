#!/usr/bin/env bash
# Genera build/<env>/configtx.yaml desde config/network.yaml (orgs, políticas, Raft)
source "$(dirname "$0")/../lib.sh"
OUTF="$BUILD/configtx.yaml"
mkdir -p "$BUILD"

ADMINS=$(policy_expr "$(net .channel_policies.admins)")
LIFECYCLE=$(policy_expr "$(net .channel_policies.lifecycle)")
ENDORSEMENT=$(policy_expr "$(net .channel_policies.endorsement)")
TICK=$(net .orderer.raft.tick_interval);   ELECTION=$(net .orderer.raft.election_tick)
HEARTBEAT=$(net .orderer.raft.heartbeat_tick); INFLIGHT=$(net .orderer.raft.max_inflight_blocks)
SNAPSHOT=$(net .orderer.raft.snapshot_interval_size)
BTIMEOUT=$(net .orderer.batch.timeout);    BCOUNT=$(net .orderer.batch.max_message_count)
BABS=$(net .orderer.batch.absolute_max_bytes); BPREF=$(net .orderer.batch.preferred_max_bytes)
orderer_cert() { echo "./channel-msp/ordererOrganizations/org0/orderers/org0-orderer$1/tls/signcerts/tls-cert.pem"; }

{
cat <<EOF
# GENERADO por scripts/generate/configtx.sh - no editar
---
Organizations:
  - &OrdererOrg
    Name: OrdererOrg
    ID: ${ORDERER_MSP}
    MSPDir: ./channel-msp/ordererOrganizations/org0/msp
    Policies:
      Readers:
        Type: Signature
        Rule: "OR('${ORDERER_MSP}.member')"
      Writers:
        Type: Signature
        Rule: "OR('${ORDERER_MSP}.member')"
      Admins:
        Type: Signature
        Rule: "OR('${ORDERER_MSP}.admin')"
    OrdererEndpoints:
EOF
for i in $(seq 1 "$NUM_ORDERERS"); do
  echo "      - org0-orderer$i.${NS}.svc.cluster.local:${ORDERER_PORT}"
done

for n in $(seq 1 "$NUM_ORGS"); do
  M=$(msp_of "org$n")
cat <<EOF
  - &Org$n
    Name: ${M}
    ID: ${M}
    MSPDir: ./channel-msp/peerOrganizations/org$n/msp
    Policies:
      Readers:
        Type: Signature
        Rule: "OR('${M}.admin','${M}.peer','${M}.client')"
      Writers:
        Type: Signature
        Rule: "OR('${M}.admin','${M}.client')"
      Admins:
        Type: Signature
        Rule: "OR('${M}.admin')"
      Endorsement:
        Type: Signature
        Rule: "OR('${M}.peer')"
    AnchorPeers:
      - Host: org$n-peer1.${NS}.svc.cluster.local
        Port: ${PEER_PORT}
EOF
done

cat <<EOF

Capabilities:
  Channel: &ChannelCapabilities
    V2_0: true
  Orderer: &OrdererCapabilities
    V2_0: true
  Application: &ApplicationCapabilities
    V2_5: true

Application: &ApplicationDefaults
  Organizations:
  Policies:
    Readers:
      Type: ImplicitMeta
      Rule: "ANY Readers"
    Writers:
      Type: ImplicitMeta
      Rule: "ANY Writers"
    Admins:
      Type: Signature
      Rule: "${ADMINS}"
    LifecycleEndorsement:
      Type: Signature
      Rule: "${LIFECYCLE}"
    Endorsement:
      Type: Signature
      Rule: "${ENDORSEMENT}"
  Capabilities:
    <<: *ApplicationCapabilities

Orderer: &OrdererDefaults
  OrdererType: etcdraft
  EtcdRaft:
    Consenters:
EOF
for i in $(seq 1 "$NUM_ORDERERS"); do
cat <<EOF
      - Host: org0-orderer$i
        Port: ${ORDERER_PORT}
        ClientTLSCert: $(orderer_cert $i)
        ServerTLSCert: $(orderer_cert $i)
EOF
done

cat <<EOF
    Options:
      TickInterval: ${TICK}
      ElectionTick: ${ELECTION}
      HeartbeatTick: ${HEARTBEAT}
      MaxInflightBlocks: ${INFLIGHT}
      SnapshotIntervalSize: ${SNAPSHOT}
  BatchTimeout: ${BTIMEOUT}
  BatchSize:
    MaxMessageCount: ${BCOUNT}
    AbsoluteMaxBytes: ${BABS}
    PreferredMaxBytes: ${BPREF}
  Organizations:
  Policies:
    Readers:
      Type: ImplicitMeta
      Rule: "ANY Readers"
    Writers:
      Type: ImplicitMeta
      Rule: "ANY Writers"
    Admins:
      Type: ImplicitMeta
      Rule: "MAJORITY Admins"
    BlockValidation:
      Type: ImplicitMeta
      Rule: "ANY Writers"

Channel: &ChannelDefaults
  Policies:
    Readers:
      Type: ImplicitMeta
      Rule: "ANY Readers"
    Writers:
      Type: ImplicitMeta
      Rule: "ANY Writers"
    Admins:
      Type: ImplicitMeta
      Rule: "MAJORITY Admins"
  Capabilities:
    <<: *ChannelCapabilities

Profiles:
  VotiumGenesis:
    <<: *ChannelDefaults
    Orderer:
      <<: *OrdererDefaults
      Organizations:
        - *OrdererOrg
      Capabilities: *OrdererCapabilities
    Application:
      <<: *ApplicationDefaults
      Organizations:
EOF
for n in $(seq 1 "$NUM_ORGS"); do echo "        - *Org$n"; done
echo "      Capabilities: *ApplicationCapabilities"
} > "$OUTF"

echo "Generado $OUTF"
