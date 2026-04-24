################################################################################
# Outputs
################################################################################

# -------------------------------------------------------------------
# Cluster Info
# -------------------------------------------------------------------
output "cluster_name" {
  description = "Name of the RKE2 cluster"
  value       = var.cluster_name
}
output "rke2_token" {
  description = "RKE2 cluster join token"
  value       = local.rke2_token
  sensitive   = true
}

# -------------------------------------------------------------------
# Network
# -------------------------------------------------------------------
output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}
output "public_subnet_ids" {
  description = "Public subnet IDs"
  value       = module.vpc.public_subnet_ids
}

# -------------------------------------------------------------------
# Control Plane
# -------------------------------------------------------------------
output "control_plane_public_ip" {
  description = "Public IP of the RKE2 control plane node"
  value       = module.compute.control_plane_public_ip
}
output "control_plane_private_ip" {
  description = "Private IP of the RKE2 control plane node"
  value       = module.compute.control_plane_private_ip
}
output "control_plane_instance_id" {
  description = "Instance ID of the RKE2 control plane node"
  value       = module.compute.control_plane_instance_id
}

# -------------------------------------------------------------------
# Worker Nodes
# -------------------------------------------------------------------
output "worker_public_ips" {
  description = "Public IPs of RKE2 worker nodes"
  value       = module.compute.worker_public_ips
}
output "worker_private_ips" {
  description = "Private IPs of RKE2 worker nodes"
  value       = module.compute.worker_private_ips
}
output "worker_instance_ids" {
  description = "Instance IDs of RKE2 worker nodes"
  value       = module.compute.worker_instance_ids
}

# -------------------------------------------------------------------
# IAM
# -------------------------------------------------------------------
output "control_plane_role_arn" {
  description = "ARN of the control plane IAM role"
  value       = module.iam.control_plane_role_arn
}
output "worker_role_arn" {
  description = "ARN of the worker IAM role"
  value       = module.iam.worker_role_arn
}

# -------------------------------------------------------------------
# SSH Connection Helper
# -------------------------------------------------------------------
output "ssh_command_control_plane" {
  description = "SSH command to connect to the control plane node"
  value       = "ssh -i ${var.ssh_public_key_path} ubuntu@${module.compute.control_plane_public_ip}"
}

# -------------------------------------------------------------------
# Kubeconfig Helper
# -------------------------------------------------------------------
output "fetch_kubeconfig" {
  description = "Command to fetch kubeconfig locally"
  value       = "./scripts/fetch-kubeconfig.sh ${module.compute.control_plane_public_ip} ${var.ssh_public_key_path} ./kubeconfig.yaml"
}
