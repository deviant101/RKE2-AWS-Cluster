# RKE2 Cluster (AWS, Terraform, Cilium CNI, Traefik Ingress & AWS CCM)

Deploys an RKE2 Kubernetes cluster on AWS with Terraform and automated user-data scripts. Includes Cilium CNI with eBPF kube-proxy replacement, external AWS Cloud Controller Manager for load balancers and node metadata, and Traefik ingress exposed through an AWS NLB.

## Core components

- **RKE2 (Kubernetes)**: single control-plane node plus N worker nodes on Ubuntu 22.04.
- **Cilium CNI**: installed via RKE2 HelmChartConfig with eBPF kube-proxy replacement enabled and Hubble enabled.
- **AWS Cloud Controller Manager (external)**: deployed on control-plane nodes to manage node metadata and AWS load balancers for `Service` type `LoadBalancer`.
- **Traefik Ingress**: RKE2 native Traefik configured with a `LoadBalancer` service and AWS NLB annotations.
- **AWS networking**: VPC, public subnets, route tables, internet gateway, and security groups.
- **IAM**: instance profiles and policies for CCM (and a full AWS Load Balancer Controller policy for future use).

## What it builds

- 1 control-plane (server) node and N worker nodes on Ubuntu 22.04
- VPC with 3 public subnets, IGW, and routing
- Security groups for API, SSH, inter-node traffic, and optional NodePort ingress
- IAM roles for AWS Cloud Controller Manager (CCM) and future AWS Load Balancer Controller usage
- RKE2 configured with:
  - Cilium CNI with eBPF kube-proxy replacement
  - External cloud provider mode + AWS CCM
  - RKE2 Traefik ingress with an AWS NLB-backed LoadBalancer service

## Architecture overview

- **Networking**: VPC + public subnets tagged for Kubernetes ELB discovery (`kubernetes.io/role/elb=1`).
- **Compute**: control plane is placed in subnet 1; workers are spread across subnets 2 and 3.
- **Security**:
  - One shared SG allows all inter-node traffic.
  - Control-plane SG exposes 6443 (API) and 9345 (RKE2 supervisor) with configurable CIDRs.
  - Worker SG exposes NodePort ranges only if configured.
- **Cloud provider**: external CCM runs on control-plane nodes and provisions Classic ELB or NLB for `Service` type `LoadBalancer`.

## Component details

**Cluster data plane**
- **Cilium CNI**: enabled with `kubeProxyReplacement: true` and `disable-kube-proxy: true` for eBPF-based service routing.
- **Hubble**: enabled to provide Cilium observability (relay enabled by default).

**Ingress and service exposure**
- **Traefik**: deployed by RKE2 and configured as a `LoadBalancer` service.
- **AWS NLB**: Traefik service includes NLB annotations so CCM provisions an internet-facing NLB by default.
- **Classic ELB**: other `Service` type `LoadBalancer` resources can also result in classic ELBs depending on annotations.

**Cloud provider integration**
- **External CCM mode**: RKE2 is configured with `cloud-provider-name: external` and `disable-cloud-controller: true`.
- **Provider IDs**: both control-plane and workers set `provider-id=aws:///<az>/<instance-id>` using EC2 IMDS metadata.
- **Bootstrap-safe CCM**: CCM HelmChart is marked `bootstrap: true` with tolerations to avoid uninitialized taint deadlocks.

## Bootstrap behavior (important details)

### Control plane script

The control-plane user-data script:
- sets OS prerequisites (swap, sysctl, packages)
- writes `/etc/rancher/rke2/config.yaml` with:
  - `cni: cilium`
  - `disable-kube-proxy: true`
  - `cloud-provider-name: external` and `disable-cloud-controller: true`
  - `provider-id` computed from EC2 IMDS metadata
  - `tls-san` populated with private/public IPs plus optional `tls_san`
- writes HelmChart manifests under `/var/lib/rancher/rke2/server/manifests` to:
  - enable Cilium eBPF kube-proxy replacement + Hubble
  - deploy AWS CCM (optional) with bootstrap, tolerations, and node selectors
  - configure Traefik service as a LoadBalancer with NLB annotations

### Worker script

The worker script:
- mirrors OS preparation
- writes `/etc/rancher/rke2/config.yaml` with the server IP and join token
- sets `provider-id` for AWS CCM discovery
- waits for the control plane before starting the agent

## Usage

### Prerequisites

- Terraform >= 1.5
- AWS credentials with permissions to create VPC, EC2, IAM, and ELB resources
- An SSH public key for node access

### Deploy

1. Copy the example config:

```bash
cp terraform.tfvars.example terraform.tfvars
```

2. Edit `terraform.tfvars` to match your environment.

3. Initialize and apply:

```bash
terraform init
terraform apply
```

### Fetch kubeconfig

After apply completes, use the output helper or script:

```bash
./scripts/fetch-kubeconfig.sh <CONTROL_PLANE_PUBLIC_IP> <SSH_KEY_PATH> ./kubeconfig.yaml
export KUBECONFIG=./kubeconfig.yaml
kubectl get nodes
```

## Key inputs

- `aws_region`, `cluster_name`, `environment`
- `worker_count`, `server_instance_type`, `worker_instance_type`
- `ssh_access_cidrs`, `api_access_cidrs`, `nodeport_access_cidrs`
- `rke2_version`, `rke2_token`, `tls_san`
- `aws_ccm_enabled`, `aws_ccm_version`
- `ami_id` (optional override)

## Outputs you may use

- `fetch_kubeconfig`: helper command to download kubeconfig
- `control_plane_public_ip`, `worker_public_ips`
- `rke2_token` (sensitive)

## Operational notes

- `modules/compute` ignores `ami` and `user_data` changes. If you update the bootstrap scripts or AMI, you must recreate the instances (for example, via `terraform taint` or `-replace`).
- Default CIDR inputs allow SSH and API access from `0.0.0.0/0`. Tighten these in production.
- All subnets are public. For private clusters, add NAT and private subnets and update the module.

## Troubleshooting

See `troubleshooting/issues-troubleshooting.md` for CCM and bootstrap edge cases and their fixes.
