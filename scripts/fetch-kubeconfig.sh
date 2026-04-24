#!/usr/bin/env bash
################################################################################
# Fetch Kubeconfig Script
#
# Downloads the kubeconfig from the first RKE2 server node and updates
# the server URL to the node's public IP so it can be used locally.
#
# Usage:
#   ./fetch-kubeconfig.sh <SERVER_PUBLIC_IP> <SSH_KEY_PATH> [OUTPUT_FILE]
#
# Example:
#   ./fetch-kubeconfig.sh 54.123.45.67 ~/.ssh/id_rsa ./kubeconfig.yaml
################################################################################

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <SERVER_PUBLIC_IP> <SSH_KEY_PATH> [OUTPUT_FILE]"
  exit 1
fi

SERVER_IP="$1"
SSH_KEY="$2"
OUTPUT="${3:-./kubeconfig.yaml}"

log_info "Fetching kubeconfig from ${SERVER_IP}..."

# Copy the kubeconfig
scp -o StrictHostKeyChecking=no \
    -i "$SSH_KEY" \
    "ubuntu@${SERVER_IP}:/etc/rancher/rke2/rke2.yaml" \
    "$OUTPUT" 2>/dev/null || {
  # Try with sudo
  ssh -o StrictHostKeyChecking=no -i "$SSH_KEY" "ubuntu@${SERVER_IP}" \
    "sudo cat /etc/rancher/rke2/rke2.yaml" > "$OUTPUT"
}

# Replace the internal 127.0.0.1 with the public IP
sed -i "s|https://127.0.0.1:6443|https://${SERVER_IP}:6443|g" "$OUTPUT"

log_ok "Kubeconfig saved to: ${OUTPUT}"
log_info "Usage: export KUBECONFIG=${OUTPUT}"
log_info "Test:  kubectl --kubeconfig ${OUTPUT} get nodes"
