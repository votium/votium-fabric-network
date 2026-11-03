#!/usr/bin/env bash
# Prepara un bastión Amazon Linux 2023 arm64. uso: bootstrap-bastion.sh <cluster> [región] [alias]
set -euo pipefail
[ "$(uname -m)" = aarch64 ] || { echo "Se esperaba arm64"; exit 1; }
CLUSTER="${1:?uso: $0 <cluster> [región] [alias]}"; REGION="${2:-us-east-1}"; ALIAS="${3:-votium-eks}"

sudo dnf install -y docker git jq gettext openssl bind-utils make tar gzip
sudo dnf install -y skopeo || echo "AVISO: skopeo no disponible; haz el mirror desde tu Mac"
sudo systemctl enable --now docker; sudo usermod -aG docker "$USER"

KV=$(aws eks describe-cluster --name "$CLUSTER" --region "$REGION" --query cluster.version --output text)
KFULL=$(curl -fsSL "https://dl.k8s.io/release/stable-${KV}.txt")
curl -fsSLo /tmp/kubectl "https://dl.k8s.io/release/${KFULL}/bin/linux/arm64/kubectl"
sudo install /tmp/kubectl /usr/local/bin/kubectl
sudo curl -fsSLo /usr/local/bin/yq https://github.com/mikefarah/yq/releases/latest/download/yq_linux_arm64
sudo chmod +x /usr/local/bin/yq

mkdir -p ~/fabric-bin && cd ~/fabric-bin
curl -sSLO https://raw.githubusercontent.com/hyperledger/fabric/main/scripts/install-fabric.sh
chmod +x install-fabric.sh && ./install-fabric.sh --fabric-version 2.5.16 --ca-version 1.5.17 binary
grep -q fabric-bin ~/.bashrc || echo 'export PATH=$HOME/fabric-bin/bin:$PATH' >> ~/.bashrc

aws eks update-kubeconfig --name "$CLUSTER" --region "$REGION" --alias "$ALIAS"
echo "Listo. Cierra y abre la sesión (grupo docker). Verifica con: kubectl --context $ALIAS get nodes"
