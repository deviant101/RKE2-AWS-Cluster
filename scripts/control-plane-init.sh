#!/usr/bin/env bash
################################################################################
# RKE2 Control Plane (Master) Node Init Script
# This script is rendered via Terraform templatefile() and passed as user_data.
# All variables are injected at plan/apply time — no CLI argument parsing needed.
#
# CNI:        Cilium (replaces default Canal)
# kube-proxy: Disabled (Cilium eBPF kube-proxy replacement)
# CCM:        AWS external cloud-controller-manager (via Helm AddOn)
# Ingress:    Native RKE2 Traefik with AWS NLB annotations
################################################################################
set -euo pipefail

exec > >(tee /var/log/rke2-init.log) 2>&1
echo "========== RKE2 Control Plane Init Started: $(date) =========="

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
# Step 3: Write RKE2 Configuration (BEFORE install)
# -------------------------------------------------------------------
echo "[INFO] Writing RKE2 server configuration..."

mkdir -p /etc/rancher/rke2

# Auto-discover instance IPs from EC2 metadata (IMDSv2)
IMDS_TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
PRIVATE_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/local-ipv4)
PUBLIC_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/public-ipv4 || echo "")
INSTANCE_ID=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)
PROVIDER_ID="aws:///$AZ/$INSTANCE_ID"

CONTROL_PLANE_EIP="${control_plane_public_ip}"
if [[ -n "$CONTROL_PLANE_EIP" ]]; then
  PUBLIC_IP="$CONTROL_PLANE_EIP"
fi

echo "[INFO] Private IP: $PRIVATE_IP"
echo "[INFO] Public IP:  $PUBLIC_IP"
echo "[INFO] ProviderID: $PROVIDER_ID"

cat > /etc/rancher/rke2/config.yaml <<EOF
token: ${rke2_token}
tls-san:
  - $PRIVATE_IP
  - $PUBLIC_IP
%{ if tls_san != "" ~}
  - ${tls_san}
%{ endif ~}
cni: cilium
disable-kube-proxy: true
cloud-provider-name: external
disable-cloud-controller: true
ingress-controller: traefik
disable:
  - rke2-ingress-nginx
node-label:
  - "cluster-name=${cluster_name}"
kubelet-arg:
  - "cloud-provider=external"
  - "provider-id=$PROVIDER_ID"
EOF

echo "[INFO] RKE2 config written:"
cat /etc/rancher/rke2/config.yaml

# -------------------------------------------------------------------
# Step 4: Write Cilium HelmChartConfig (kube-proxy replacement)
# Ref: https://docs.rke2.io/networking/basic_network_options
# -------------------------------------------------------------------
echo "[INFO] Writing Cilium HelmChartConfig..."

mkdir -p /var/lib/rancher/rke2/server/manifests

cat > /var/lib/rancher/rke2/server/manifests/rke2-cilium-config.yaml <<EOF
---
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: rke2-cilium
  namespace: kube-system
spec:
  valuesContent: |-
    kubeProxyReplacement: true
    k8sServiceHost: "$PRIVATE_IP"
    k8sServicePort: "6443"
    hubble:
      enabled: true
      relay:
        enabled: true
EOF

echo "[INFO] Cilium HelmChartConfig written"

# -------------------------------------------------------------------
# Step 5: Write AWS CCM Helm AddOns
# Ref:
# - https://cloud-provider-aws.sigs.k8s.io/getting_started/
# - https://cloud-provider-aws.sigs.k8s.io/prerequisites/
# - https://github.com/kubernetes/cloud-provider-aws/tree/master/charts/aws-cloud-controller-manager
# -------------------------------------------------------------------
%{ if aws_ccm_enabled ~}
echo "[INFO] Writing AWS Cloud Controller Manager Helm AddOns..."

cat > /var/lib/rancher/rke2/server/manifests/aws-cloud-controller-manager-chart.yaml <<'EOF'
---
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata:
  name: aws-cloud-controller-manager
  namespace: kube-system
spec:
  bootstrap: true
  repo: https://kubernetes.github.io/cloud-provider-aws
  chart: aws-cloud-controller-manager
  targetNamespace: kube-system
EOF

cat > /var/lib/rancher/rke2/server/manifests/aws-cloud-controller-manager-config.yaml <<EOF
---
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: aws-cloud-controller-manager
  namespace: kube-system
spec:
  valuesContent: |-
    hostNetworking: true
    nodeSelector:
      node-role.kubernetes.io/control-plane: "true"
    tolerations:
      - key: node.cloudprovider.kubernetes.io/uninitialized
        value: "true"
        effect: NoSchedule
      - key: node-role.kubernetes.io/control-plane
        effect: NoSchedule
      - key: node-role.kubernetes.io/master
        effect: NoSchedule
    args:
      - --configure-cloud-routes=false
      - --cluster-name=${cluster_name}
      - --leader-elect=true
      - --v=2
      - --cloud-provider=aws
    image:
      tag: ${aws_ccm_version}
EOF

echo "[INFO] AWS CCM Helm AddOns written (image tag: ${aws_ccm_version})"
%{ else ~}
echo "[INFO] AWS CCM deployment is disabled (aws_ccm_enabled=false)"
%{ endif ~}

# -------------------------------------------------------------------
# Step 5.5: Write AWS EBS CSI Driver Helm AddOns
# Ref:
# - https://github.com/kubernetes-sigs/aws-ebs-csi-driver/blob/master/docs/install.md
# - https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html (IAM policy reference)
#
# This installs the CSI driver so `StorageClass` using `ebs.csi.aws.com` can
# dynamically provision EBS volumes.
# -------------------------------------------------------------------
echo "[INFO] Writing AWS EBS CSI Driver Helm AddOns..."

cat > /var/lib/rancher/rke2/server/manifests/aws-ebs-csi-driver-chart.yaml <<'EOF'
---
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata:
  name: aws-ebs-csi-driver
  namespace: kube-system
spec:
  bootstrap: true
  repo: https://kubernetes-sigs.github.io/aws-ebs-csi-driver
  chart: aws-ebs-csi-driver
  targetNamespace: kube-system
EOF

cat > /var/lib/rancher/rke2/server/manifests/aws-ebs-csi-driver-config.yaml <<'EOF'
---
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: aws-ebs-csi-driver
  namespace: kube-system
spec:
  valuesContent: |-
    node:
      enableWindows: false
    controller:
      affinity:
        nodeAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            nodeSelectorTerms:
              - matchExpressions:
                  - key: node-role.kubernetes.io/control-plane
                    operator: DoesNotExist
                  - key: node-role.kubernetes.io/master
                    operator: DoesNotExist
EOF

# cat > /var/lib/rancher/rke2/server/manifests/storageclass-ebs-gp3.yaml <<'EOF'
# ---
# apiVersion: storage.k8s.io/v1
# kind: StorageClass
# metadata:
#   name: ebs-gp3
# provisioner: ebs.csi.aws.com
# volumeBindingMode: WaitForFirstConsumer
# reclaimPolicy: Delete
# allowVolumeExpansion: true
# parameters:
#   type: gp3
#   encrypted: "true"
#   csi.storage.k8s.io/fstype: ext4
# EOF

# echo "[INFO] AWS EBS CSI Driver Helm AddOns written"

# -------------------------------------------------------------------
# Step 6: Configure Native Traefik Ingress Controller
# -------------------------------------------------------------------
echo "[INFO] Writing native Traefik HelmChartConfig..."

cat > /var/lib/rancher/rke2/server/manifests/rke2-traefik-config.yaml <<'EOF'
---
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: rke2-traefik
  namespace: kube-system
spec:
  valuesContent: |-
    service:
      type: LoadBalancer
      annotations:
        # Instructs the AWS CCM to provision a Network Load Balancer (NLB)
        service.beta.kubernetes.io/aws-load-balancer-type: "nlb"
        # Set to 'internal' if you want a private load balancer
        service.beta.kubernetes.io/aws-load-balancer-scheme: "internet-facing"
    # Automatically redirect HTTP to HTTPS at the ingress level
    ports:
      web:
        redirectTo:
          port: websecure
EOF

# -------------------------------------------------------------------
# Step 7: Install RKE2 Server
# -------------------------------------------------------------------
echo "[INFO] Installing RKE2 server..."

%{ if rke2_version != "" ~}
curl -sfL https://get.rke2.io | INSTALL_RKE2_VERSION="${rke2_version}" sh -
%{ else ~}
curl -sfL https://get.rke2.io | sh -
%{ endif ~}

echo "[OK] RKE2 server installed"

# -------------------------------------------------------------------
# Step 8: Enable and Start RKE2 Server
# -------------------------------------------------------------------
echo "[INFO] Enabling and starting RKE2 server..."

systemctl enable rke2-server.service
systemctl start rke2-server.service

# -------------------------------------------------------------------
# Step 9: Wait for node to be ready
# -------------------------------------------------------------------
echo "[INFO] Waiting for RKE2 to initialize (this may take 2-5 minutes)..."

KUBECTL="/var/lib/rancher/rke2/bin/kubectl"
KUBECONFIG="/etc/rancher/rke2/rke2.yaml"

for i in $(seq 1 60); do
  if [[ -f "$KUBECONFIG" ]] && $KUBECTL --kubeconfig "$KUBECONFIG" get nodes &>/dev/null; then
    NODE_STATUS=$($KUBECTL --kubeconfig "$KUBECONFIG" get nodes -o jsonpath='{.items[*].status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo "")
    if echo "$NODE_STATUS" | grep -q "True"; then
      echo "[OK] Control plane node is ready!"
      break
    fi
  fi
  if [[ $i -eq 60 ]]; then
    echo "[WARN] Timed out waiting for node. Check: journalctl -u rke2-server -f"
    break
  fi
  echo "Waiting for node... ($i/60)"
  sleep 10
done

# -------------------------------------------------------------------
# Step 10: Setup kubectl access
# -------------------------------------------------------------------
echo "[INFO] Setting up kubectl access..."

ln -sf /var/lib/rancher/rke2/bin/kubectl /usr/local/bin/kubectl

# Setup kubeconfig for root
mkdir -p /root/.kube
cp /etc/rancher/rke2/rke2.yaml /root/.kube/config

# Setup kubeconfig for ubuntu user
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

echo "[OK] kubectl configured"
echo "========== RKE2 Control Plane Init Complete: $(date) =========="