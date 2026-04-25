################################################################################
# Root Variables
################################################################################
variable "aws_region" {
  description = "AWS region to deploy resources"
  type        = string
  default     = "us-east-1"
}
variable "environment" {
  description = "Environment name (e.g., dev, staging, prod)"
  type        = string
  default     = "dev"
}
variable "cluster_name" {
  description = "Name of the RKE2 cluster. Used for resource naming and Kubernetes tags."
  type        = string
  default     = "rke2-cluster"
}
variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "172.31.0.0/16"
}
variable "server_instance_type" {
  description = "EC2 instance type for the RKE2 control plane (master) node"
  type        = string
  default     = "t3.medium"
}
variable "worker_count" {
  description = "Number of RKE2 worker nodes"
  type        = number
  default     = 2
}
variable "worker_instance_type" {
  description = "EC2 instance type for RKE2 worker nodes"
  type        = string
  default     = "t3.medium"
}
variable "ssh_public_key_path" {
  description = "Path to SSH public key file for EC2 access"
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}
variable "ami_id" {
  description = "AMI ID for EC2 instances. If empty, latest Ubuntu 22.04 is used."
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
variable "ssh_access_cidrs" {
  description = "CIDRs allowed to SSH into nodes"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
variable "api_access_cidrs" {
  description = "CIDRs allowed to access the Kubernetes API"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
variable "nodeport_access_cidrs" {
  description = "CIDRs allowed to access NodePort services (TCP/UDP 30000-32767). Empty list disables NodePort ingress rules."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
variable "aws_ccm_enabled" {
  description = "Enable deployment of AWS Cloud Controller Manager (external CCM) via RKE2 manifests."
  type        = bool
  default     = true
}
variable "aws_ccm_version" {
  description = "Image tag for aws-cloud-controller-manager. Should match your Kubernetes minor version (e.g. v1.34.0 for Kubernetes v1.34.x)."
  type        = string
  default     = "v1.34.0"
}
variable "rke2_token" {
  description = "Pre-shared token for RKE2 cluster. If empty, one will be generated."
  type        = string
  default     = ""
  sensitive   = true
}
variable "rke2_version" {
  description = "RKE2 version to install (e.g., v1.34.6+rke2r3). Empty = latest stable."
  type        = string
  default     = "v1.34.6+rke2r3"
}
variable "tls_san" {
  description = "Additional TLS SAN for the control plane API cert (public IP, DNS name, or LB address)"
  type        = string
  default     = ""
}
