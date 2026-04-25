# RKE2 Cluster on AWS EC2

Simple 3-node RKE2 Kubernetes cluster on AWS EC2 — 1 control plane (master) + 2 workers — with modular Terraform infrastructure.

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
│  │ │ Control Plane│ │ │ │   Worker 1   │ │ │ │   Worker 2   │ │    │
│  │ │   (master)   │ │ │ │              │ │ │ │              │ │    │
│  │ └──────────────┘ │ │ └──────────────┘ │ │ └──────────────┘ │    │
│  └──────────────────┘ └──────────────────┘ └──────────────────┘    │
│                                                                     │
│  ┌──────────────────┐ ┌──────────────────┐ ┌──────────────────┐    │
│  │ Private Subnet 1 │ │ Private Subnet 2 │ │ Private Subnet 3 │    │
│  └──────────────────┘ └──────────────────┘ └──────────────────┘    │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
```

## Module Structure
```
.
├── main.tf                      # Root module - wires everything together
├── variables.tf                 # Root variables
├── outputs.tf                   # Root outputs
├── providers.tf                 # Provider and backend configuration
├── terraform.tfvars.example     # Example variable values
├── modules/
│   ├── vpc/                     # VPC, subnets, IGW, NAT, route tables
│   ├── security-groups/         # Cluster, server, agent security groups
│   ├── iam/                     # IAM roles, policies, instance profiles
│   └── compute/                 # EC2 instances with templatefile user_data
└── scripts/
    ├── control-plane-init.sh    # Control plane bootstrap (templatefile)
    ├── worker-init.sh           # Worker node bootstrap (templatefile)
    └── fetch-kubeconfig.sh      # Download kubeconfig locally
```

## How It Works

The cluster setup is **fully automated via user_data**:

1. `terraform apply` creates all infrastructure (VPC, SGs, IAM, EC2)
2. Control plane node boots and runs `control-plane-init.sh` via user_data
3. Worker nodes boot and run `worker-init.sh` via user_data, joining the master automatically
4. All variables (token, version, IPs) are injected via `templatefile()` — no manual SSH needed

The RKE2 native cloud controller is disabled (`cloud-provider-name: external` + `disable-cloud-controller: true`) and this project deploys **AWS external CCM** automatically via server manifest AddOns.

## Cilium + kube-proxy Replacement

This cluster is configured to run **Cilium as the primary CNI** and replace kube-proxy with Cilium eBPF service handling:

- Control plane `config.yaml` sets:
  - `cni: cilium`
  - `disable-kube-proxy: true`
- Control plane writes `/var/lib/rancher/rke2/server/manifests/rke2-cilium-config.yaml` with:
  - `kubeProxyReplacement: true`
  - `k8sServiceHost: "localhost"`
  - `k8sServicePort: "6443"`

Worker nodes intentionally do **not** set server-only flags such as `cni` or `disable-kube-proxy`; they inherit cluster networking behavior from the server.

For kube-proxy replacement mode, RKE2 recommends kernel `>= 5.8`.

Networking note:
- Inter-node traffic is allowed via the shared cluster security group, which covers Cilium-required node-to-node ports (for example ICMP health checks, TCP 4240, UDP 8472/51871).
- Optional external NodePort ingress is controlled with `nodeport_access_cidrs` (TCP+UDP 30000-32767).

## AWS Cloud Controller Manager

AWS CCM is deployed automatically during control-plane bootstrap using RKE2 manifest AddOns in:
- `/var/lib/rancher/rke2/server/manifests/aws-cloud-controller-manager-chart.yaml`
- `/var/lib/rancher/rke2/server/manifests/aws-cloud-controller-manager-config.yaml`

Default behavior:
- `aws_ccm_enabled = true`
- `aws_ccm_version = "v1.34.0"` (for your current `rke2_version` in Kubernetes `v1.34.x`)
- Uses Helm chart `aws-cloud-controller-manager` from `https://kubernetes.github.io/cloud-provider-aws`
- Uses args:
  - `--configure-cloud-routes=false`
  - `--v=2`
  - `--cloud-provider=aws`

Verify after bootstrap:
```bash
kubectl -n kube-system get ds aws-cloud-controller-manager
kubectl get nodes -o custom-columns=NAME:.metadata.name,TAINTS:.spec.taints
```

## IAM Policies Included

| Component | Role | Source |
|---|---|---|
| **AWS Cloud Controller Manager** | Control Plane | [cloud-provider-aws prerequisites](https://cloud-provider-aws.sigs.k8s.io/prerequisites/) |
| **AWS Cloud Controller Manager** | Worker (node policy) | [cloud-provider-aws prerequisites](https://cloud-provider-aws.sigs.k8s.io/prerequisites/) |
| **AWS Load Balancer Controller** | Control Plane | [kubernetes-sigs/aws-load-balancer-controller](https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/main/docs/install/iam_policy.json) |
| **ECR Access** | Worker | Allows pulling images from ECR |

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

That's it! The cluster bootstraps automatically via user_data. No SSH required.

### 3. Get Kubeconfig Locally
```bash
# Wait ~3-5 minutes for the control plane to initialize, then:
CONTROL_PLANE_IP=$(terraform output -raw control_plane_public_ip)
./scripts/fetch-kubeconfig.sh $CONTROL_PLANE_IP ~/.ssh/id_rsa ./kubeconfig.yaml
export KUBECONFIG=./kubeconfig.yaml
kubectl get nodes
```

### 4. Check Init Logs (if needed)
```bash
ssh -i ~/.ssh/id_rsa ubuntu@$CONTROL_PLANE_IP
sudo cat /var/log/rke2-init.log
```

## Scaling Workers

Change `worker_count` in your `terraform.tfvars` and re-apply:
```hcl
worker_count = 4  # scale from 2 to 4 workers
```
```bash
terraform apply
```

## AWS CCM Tuning

You can tune or disable AWS CCM in `terraform.tfvars`:
```hcl
aws_ccm_enabled = true
aws_ccm_version = "v1.34.0"
```

## Enabling AWS Load Balancer Controller (Future)

The control plane IAM role already includes the full AWS LB Controller policy. Subnets are already tagged:
- `kubernetes.io/role/elb=1` (public subnets)
- `kubernetes.io/role/internal-elb=1` (private subnets)

Just install cert-manager + deploy the AWS LB Controller via Helm.

## Restricting Access (Production)
```hcl
ssh_access_cidrs = ["<YOUR_IP>/32"]
api_access_cidrs = ["<YOUR_IP>/32"]
```

## Cleanup
```bash
terraform destroy
```
