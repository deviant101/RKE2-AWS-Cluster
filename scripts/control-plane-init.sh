#!/usr/bin/env bash
################################################################################
# RKE2 Control Plane (Master) Node Init Script
# This script is rendered via Terraform templatefile() and passed as user_data.
# All variables are injected at plan/apply time — no CLI argument parsing needed.
################################################################################
set -euo pipefail

exec > >(tee /var/log/rke2-init.log) 2>&1
echo "========== RKE2 Control Plane Init Started: $(date) =========="

# -------------------------------------------------------------------
# System Preparation
# -------------------------------------------------------------------
swapoff -a
sed -i '/swap/d' /etc/fstab

cat > /etc/modules-load.d/rke2.conf <<EOF
br_netfilter
overlay
EOF
modprobe br_netfilter
modprobe overlay

cat > /etc/sysctl.d/99-rke2.conf <<EOF
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sysctl --system > /dev/null 2>&1

if command -v ufw &> /dev/null; then
  ufw disable 2>/dev/null || true
fi

# -------------------------------------------------------------------
# Install RKE2 Server
# -------------------------------------------------------------------
%{ if rke2_version != "" ~}
curl -sfL https://get.rke2.io | INSTALL_RKE2_VERSION="${rke2_version}" sh -
%{ else ~}
curl -sfL https://get.rke2.io | sh -
%{ endif ~}

# -------------------------------------------------------------------
# Write RKE2 Configuration (single write, no appending)
# -------------------------------------------------------------------
mkdir -p /etc/rancher/rke2

cat > /etc/rancher/rke2/config.yaml <<EOF
token: ${rke2_token}
tls-san:
  - ${tls_san}
cloud-provider-name: external
disable-cloud-controller: true
node-label:
  - "cluster-name=${cluster_name}"
kubelet-arg:
  - "cloud-provider=external"
EOF

# -------------------------------------------------------------------
# Enable and Start RKE2 Server
# -------------------------------------------------------------------
systemctl enable rke2-server.service
systemctl start rke2-server.service

# -------------------------------------------------------------------
# Wait for node to be ready
# -------------------------------------------------------------------
KUBECTL="/var/lib/rancher/rke2/bin/kubectl"
KUBECONFIG="/etc/rancher/rke2/rke2.yaml"

for i in $(seq 1 60); do
  if [[ -f "$KUBECONFIG" ]] && $KUBECTL --kubeconfig "$KUBECONFIG" get nodes &>/dev/null; then
    NODE_STATUS=$($KUBECTL --kubeconfig "$KUBECONFIG" get nodes -o jsonpath='{.items[*].status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo "")
    if echo "$NODE_STATUS" | grep -q "True"; then
      echo "Node is ready!"
      break
    fi
  fi
  echo "Waiting for node... ($i/60)"
  sleep 10
done

# -------------------------------------------------------------------
# Setup kubectl access
# -------------------------------------------------------------------
ln -sf /var/lib/rancher/rke2/bin/kubectl /usr/local/bin/kubectl

mkdir -p /root/.kube
cp /etc/rancher/rke2/rke2.yaml /root/.kube/config

if id "ubuntu" &>/dev/null; then
  mkdir -p /home/ubuntu/.kube
  cp /etc/rancher/rke2/rke2.yaml /home/ubuntu/.kube/config
  chown -R ubuntu:ubuntu /home/ubuntu/.kube
  if ! grep -q "KUBECONFIG" /home/ubuntu/.bashrc 2>/dev/null; then
    cat >> /home/ubuntu/.bashrc <<'BASHEOF'
export KUBECONFIG=/home/ubuntu/.kube/config
export PATH=$PATH:/var/lib/rancher/rke2/bin
alias k=kubectl
BASHEOF
  fi
fi

echo "========== RKE2 Control Plane Init Complete: $(date) =========="
