# RKE2 Cluster on AWS EC2

Production-ready 3-node RKE2 Kubernetes cluster on AWS EC2 with modular Terraform infrastructure.

## Architecture
```
┌─────────────────────────────────────────────────────────────────────┐
│                          VPC (10.0.0.0/16)                         │
│                                                                     │
│  ┌──────────────────┐ ┌──────────────────┐ ┌──────────────────┐    │
│  │  Public Subnet 1 │ │  Public Subnet 2 │ │  Public Subnet 3 │    │
│  │  (AZ-a)          │ │  (AZ-b)          │ │  (AZ-c)          │    │
│  │                  │ │                  │ │                  │    │
│  │ ┌──────────────┐ │ │ ┌──────────────┐ │ │ ┌──────────────┐ │    │
│  │ │  RKE2 Server │ │ │ │  RKE2 Server │ │ │ │  RKE2 Server │ │    │
│  │ │  Node 1      │ │ │ │  Node 2      │ │ │ │  Node 3      │ │    │
│  │ │  (etcd+cp)   │ │ │ │  (etcd+cp)   │ │ │ │  (etcd+cp)   │ │    │
│  │ └──────────────┘ │ │ └──────────────┘ │ │ └──────────────┘ │    │
│  └──────────────────┘ └──────────────────┘ └──────────────────┘    │
│                                                                     │
│  ┌──────────────────┐ ┌──────────────────┐ ┌──────────────────┐    │
│  │ Private Subnet 1 │ │ Private Subnet 2 │ │ Private Subnet 3 │    │
│  │  (AZ-a)          │ │  (AZ-b)          │ │  (AZ-c)          │    │
│  └──────────────────┘ └──────────────────┘ └──────────────────┘    │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
```

## Module Structure
```
.
├── main.tf                      # Root module - wires everything together
├── variables.tf                 # Root variables
├── outputs.tf                   # Root outputs with setup instructions
├── providers.tf                 # Provider and backend configuration
├── terraform.tfvars.example     # Example variable values
├── modules/
│   ├── vpc/                     # VPC, subnets, IGW, NAT, route tables
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── security-groups/         # Cluster, server, agent security groups
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── iam/                     # IAM roles, policies, instance profiles
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── compute/                 # EC2 instances, key pairs
│       ├── main.tf
│       ├── variables.tf
│       └── outputs.tf
└── scripts/
    ├── setup-rke2-server.sh     # Server node bootstrap script
    ├── setup-rke2-agent.sh      # Agent node bootstrap script
    └── fetch-kubeconfig.sh      # Download kubeconfig locally
```

## IAM Policies Included
The IAM module creates instance profiles with policies ready for:

| Component | Role | Source |
|---|---|---|
| **AWS Cloud Controller Manager** | Server (control plane policy) | [cloud-provider-aws docs](https://github.com/kubernetes/cloud-provider-aws/blob/master/docs/prerequisites.md) |
| **AWS Cloud Controller Manager** | Agent (node policy) | [cloud-provider-aws docs](https://github.com/kubernetes/cloud-provider-aws/blob/master/docs/prerequisites.md) |
| **AWS Load Balancer Controller** | Server | [kubernetes-sigs/aws-load-balancer-controller](https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/main/docs/install/iam_policy.json) |
| **ECR Access** | Agent | Allows pulling images from ECR |

## Prerequisites

- [Terraform](https://www.terraform.io/downloads) >= 1.5
- AWS CLI configured with appropriate credentials
- SSH key pair (`~/.ssh/id_rsa.pub` by default)

## Quick Start

### 1. Configure Variables

```bash
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your values
```

### 2. Deploy Infrastructure

```bash
terraform init
terraform plan
terraform apply
```

### 3. Setup RKE2 on Nodes

After `terraform apply`, copy the scripts to all server nodes:

```bash
# Get the IPs and token
SERVER_IPS=$(terraform output -json server_public_ips | jq -r '.[]')
TOKEN=$(terraform output -raw rke2_token)
FIRST_SERVER_PRIVATE_IP=$(terraform output -json server_private_ips | jq -r '.[0]')
FIRST_SERVER_PUBLIC_IP=$(terraform output -json server_public_ips | jq -r '.[0]')
# Copy script to all servers
for ip in $SERVER_IPS; do
  scp -o StrictHostKeyChecking=no -i ~/.ssh/id_rsa scripts/setup-rke2-server.sh ubuntu@$ip:~/
done
```

#### Initialize the first server:

```bash
ssh -i ~/.ssh/id_rsa ubuntu@$FIRST_SERVER_PUBLIC_IP
sudo ./setup-rke2-server.sh \
  --token "$TOKEN" \
  --type first-server \
  --tls-san "$FIRST_SERVER_PUBLIC_IP" \
  --cluster-name rke2-cluster
```

#### Join additional servers (run on each remaining server):

```bash
sudo ./setup-rke2-server.sh \
  --token "$TOKEN" \
  --type server \
  --server "https://$FIRST_SERVER_PRIVATE_IP:9345" \
  --tls-san "$FIRST_SERVER_PUBLIC_IP" \
  --cluster-name rke2-cluster
```

### 4. Get Kubeconfig Locally

```bash
./scripts/fetch-kubeconfig.sh $FIRST_SERVER_PUBLIC_IP ~/.ssh/id_rsa ./kubeconfig.yaml
export KUBECONFIG=./kubeconfig.yaml
kubectl get nodes
```

## Enabling AWS Cloud Provider (Future)

When ready to deploy the AWS Cloud Controller Manager:
1. Re-run the server setup scripts with `--cloud-provider` flag:
   ```bash
   sudo ./setup-rke2-server.sh \
     --token "$TOKEN" \
     --type first-server \
     --tls-san "$PUBLIC_IP" \
     --cluster-name rke2-cluster \
     --cloud-provider
   ```

2. Deploy the AWS Cloud Controller Manager as a DaemonSet on the cluster.
   The IAM instance profiles already have all the required permissions.

## Enabling AWS Load Balancer Controller (Future)

The server IAM role already includes the full AWS Load Balancer Controller policy.
When ready:
1. Install cert-manager (prerequsite for the LB controller)
2. Deploy the AWS Load Balancer Controller via Helm
3. The subnets are already tagged with:
   - `kubernetes.io/role/elb=1` (public subnets)
   - `kubernetes.io/role/internal-elb=1` (private subnets)

## Customization

### Adding Worker Nodes

Set `agent_count > 0` in your `terraform.tfvars`, then use `setup-rke2-agent.sh`:
```bash
sudo ./setup-rke2-agent.sh \
  --token "$TOKEN" \
  --server "https://$FIRST_SERVER_PRIVATE_IP:9345" \
  --cluster-name rke2-cluster
```

### Restricting Access

In production, restrict SSH and API access CIDRs:

```hcl
ssh_access_cidrs = ["<YOUR_IP>/32"]
api_access_cidrs = ["<YOUR_IP>/32"]
```

## Cleanup

```bash
terraform destroy
```
