#!/usr/bin/env bash
################################################################################
# RKE2 Worker (Agent) Node Init Script
# This script is rendered via Terraform templatefile() and passed as user_data.
# All variables are injected at plan/apply time — no CLI argument parsing needed.
#
# CNI:        Cilium (managed by server, agent inherits)
# kube-proxy: Disabled on server side when using Cilium eBPF replacement
################################################################################
set -euo pipefail

exec > >(tee /var/log/rke2-init.log) 2>&1
echo "========== RKE2 Worker Init Started: $(date) =========="

# -------------------------------------------------------------------
# Step 1: System Preparation
# -------------------------------------------------------------------
echo "[INFO] Preparing system..."

# Disable swap
swapoff -a
sed -i '/swap/d' /etc/fstab

# Load required kernel modules
cat > /etc/modules-load.d/rke2.conf <<EOF
br_netfilter
overlay
EOF
modprobe br_netfilter
modprobe overlay

# Set required sysctl parameters
cat > /etc/sysctl.d/99-rke2.conf <<EOF
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sysctl --system > /dev/null 2>&1

# Disable firewall if present
if command -v ufw &> /dev/null; then
  ufw disable 2>/dev/null || true
fi

# -------------------------------------------------------------------
# Step 2: Update and Install System Packages
# -------------------------------------------------------------------
echo "[INFO] Updating system packages..."
export DEBIAN_FRONTEND=noninteractive

apt-get update -y
apt-get upgrade -y
apt-get install -y \
  curl \
  wget \
  apt-transport-https \
  ca-certificates \
  gnupg \
  lsb-release \
  jq \
  net-tools \
  nfs-common \
  open-iscsi \
  nvme-cli

# Enable and start iscsid (required for Longhorn and some CSI drivers)
systemctl enable iscsid
systemctl start iscsid

# -------------------------------------------------------------------
# Step 3: Write RKE2 Agent Configuration (BEFORE install)
# -------------------------------------------------------------------
echo "[INFO] Writing RKE2 agent configuration..."

mkdir -p /etc/rancher/rke2

# Auto-discover instance identity from EC2 metadata (IMDSv2)
IMDS_TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
INSTANCE_ID=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)
PROVIDER_ID="aws:///$AZ/$INSTANCE_ID"

echo "[INFO] ProviderID: $PROVIDER_ID"

cat > /etc/rancher/rke2/config.yaml <<EOF
server: https://${server_ip}:9345
token: ${rke2_token}
node-label:
  - "cluster-name=${cluster_name}"
kubelet-arg:
  - "cloud-provider=external"
  - "provider-id=$PROVIDER_ID"
EOF

echo "[INFO] RKE2 agent config written:"
cat /etc/rancher/rke2/config.yaml

# -------------------------------------------------------------------
# Step 4: Wait for Control Plane to be ready
# -------------------------------------------------------------------
echo "[INFO] Waiting for control plane (${server_ip}:9345) to be available..."

for i in $(seq 1 90); do
  if curl -sk --connect-timeout 5 "https://${server_ip}:9345/ping" &>/dev/null; then
    echo "[OK] Control plane is reachable!"
    break
  fi
  if [[ $i -eq 90 ]]; then
    echo "[WARN] Timed out waiting for control plane after 15 minutes."
    echo "[WARN] Will attempt to install and start agent anyway..."
    break
  fi
  echo "Waiting for control plane... ($i/90)"
  sleep 10
done

# -------------------------------------------------------------------
# Step 5: Install RKE2 Agent
# -------------------------------------------------------------------
echo "[INFO] Installing RKE2 agent..."

%{ if rke2_version != "" ~}
curl -sfL https://get.rke2.io | INSTALL_RKE2_TYPE="agent" INSTALL_RKE2_VERSION="${rke2_version}" sh -
%{ else ~}
curl -sfL https://get.rke2.io | INSTALL_RKE2_TYPE="agent" sh -
%{ endif ~}

echo "[OK] RKE2 agent installed"

# -------------------------------------------------------------------
# Step 6: Enable and Start RKE2 Agent
# -------------------------------------------------------------------
echo "[INFO] Enabling and starting RKE2 agent..."

systemctl enable rke2-agent.service
systemctl start rke2-agent.service

# -------------------------------------------------------------------
# Step 7: Wait for agent service to be active
# -------------------------------------------------------------------
echo "[INFO] Waiting for RKE2 agent service to be active..."

for i in $(seq 1 30); do
  if systemctl is-active --quiet rke2-agent.service; then
    echo "[OK] RKE2 agent service is running!"
    break
  fi
  if [[ $i -eq 30 ]]; then
    echo "[WARN] RKE2 agent service is not yet active. Check: journalctl -u rke2-agent -f"
    break
  fi
  echo "Waiting for agent service... ($i/30)"
  sleep 10
done

echo "========== RKE2 Worker Init Complete: $(date) =========="
