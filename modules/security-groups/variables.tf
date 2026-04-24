variable "cluster_name" {
  description = "Name of the RKE2 cluster"
  type        = string
}
variable "vpc_id" {
  description = "ID of the VPC"
  type        = string
}
variable "vpc_cidr" {
  description = "CIDR block of the VPC"
  type        = string
}
variable "api_access_cidrs" {
  description = "CIDRs allowed to access the Kubernetes API (port 6443)"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
variable "ssh_access_cidrs" {
  description = "CIDRs allowed to SSH into nodes"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
variable "nodeport_access_cidrs" {
  description = "CIDRs allowed to access NodePort services (30000-32767). Empty list disables the rule."
  type        = list(string)
  default     = []
}
variable "tags" {
  description = "Additional tags for all resources"
  type        = map(string)
  default     = {}
}
