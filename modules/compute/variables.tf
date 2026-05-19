variable "cluster_name" {
  description = "Name of the RKE2 cluster"
  type        = string
}
variable "ami_id" {
  description = "AMI ID for the EC2 instances"
  type        = string
}
variable "server_instance_type" {
  description = "Instance type for the control plane (master) node"
  type        = string
  default     = "t3.medium"
}
variable "worker_instance_type" {
  description = "Instance type for worker nodes"
  type        = string
  default     = "t3.medium"
}
variable "worker_count" {
  description = "Number of worker nodes"
  type        = number
  default     = 2
}
variable "server_subnet_id" {
  description = "Subnet ID for the control plane (master) node"
  type        = string
}
variable "worker_subnet_ids" {
  description = "List of subnet IDs to distribute worker nodes across"
  type        = list(string)
}
variable "control_plane_public_ip" {
  description = "Stable public IP to inject into the control plane RKE2 config (for TLS SAN)"
  type        = string
  default     = ""
}
variable "server_security_group_ids" {
  description = "Security group IDs for the control plane node"
  type        = list(string)
}
variable "worker_security_group_ids" {
  description = "Security group IDs for worker nodes"
  type        = list(string)
}
variable "server_instance_profile_name" {
  description = "IAM instance profile name for the control plane node"
  type        = string
}
variable "worker_instance_profile_name" {
  description = "IAM instance profile name for worker nodes"
  type        = string
}
variable "ssh_public_key" {
  description = "SSH public key content. If empty, existing_key_name must be set."
  type        = string
  default     = ""
}
variable "existing_key_name" {
  description = "Name of an existing EC2 key pair. Used if ssh_public_key is empty."
  type        = string
  default     = ""
}
variable "server_volume_size" {
  description = "Root volume size in GB for the control plane node"
  type        = number
  default     = 50
}
variable "worker_volume_size" {
  description = "Root volume size in GB for worker nodes"
  type        = number
  default     = 50
}
variable "rke2_version" {
  description = "RKE2 version to install. Empty = latest stable."
  type        = string
  default     = ""
}
variable "rke2_token" {
  description = "Pre-shared token for RKE2 cluster join"
  type        = string
  sensitive   = true
}
variable "tls_san" {
  description = "Additional TLS SAN for the control plane (typically the public IP or DNS)"
  type        = string
}
variable "aws_ccm_enabled" {
  description = "Enable deployment of AWS Cloud Controller Manager (external CCM)."
  type        = bool
  default     = true
}
variable "aws_ccm_version" {
  description = "Image tag for aws-cloud-controller-manager."
  type        = string
  default     = "v1.34.0"
}
variable "tags" {
  description = "Additional tags for all resources"
  type        = map(string)
  default     = {}
}
