#!/usr/bin/env bash
################################################################################
# RKE2 Worker (Agent) Node Init Script
# This script is rendered via Terraform templatefile() and passed as user_data.
# All variables are injected at plan/apply time — no CLI argument parsing needed.
################################################################################
set -euo pipefail

exec > >(tee /var/log/rke2-init.log) 2>&1
echo "========== RKE2 Worker Init Started: $(date) =========="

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
# Install RKE2 Agent
# -------------------------------------------------------------------
%{ if rke2_version != "" ~}
curl -sfL https://get.rke2.io | INSTALL_RKE2_TYPE="agent" INSTALL_RKE2_VERSION="${rke2_version}" sh -
%{ else ~}
curl -sfL https://get.rke2.io | INSTALL_RKE2_TYPE="agent" sh -
%{ endif ~}

# -------------------------------------------------------------------
# Write RKE2 Agent Configuration (single write, no appending)
# -------------------------------------------------------------------
mkdir -p /etc/rancher/rke2

cat > /etc/rancher/rke2/config.yaml <<EOF
server: https://${server_ip}:9345
token: ${rke2_token}
node-label:
  - "cluster-name=${cluster_name}"
kubelet-arg:
  - "cloud-provider=external"
EOF

# -------------------------------------------------------------------
# Enable and Start RKE2 Agent
# -------------------------------------------------------------------
systemctl enable rke2-agent.service
systemctl start rke2-agent.service

# -------------------------------------------------------------------
# Wait for agent service to be active
# -------------------------------------------------------------------
for i in $(seq 1 30); do
  if systemctl is-active --quiet rke2-agent.service; then
    echo "RKE2 agent service is running!"
    break
  fi
  echo "Waiting for agent service... ($i/30)"
  sleep 10
done

echo "========== RKE2 Worker Init Complete: $(date) =========="
