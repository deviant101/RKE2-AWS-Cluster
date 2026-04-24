variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "cluster_name" {
  description = "Name of the RKE2 cluster, used for resource naming and Kubernetes tags"
  type        = string
}

variable "subnet_count" {
  description = "Number of public subnets to create"
  type        = number
  default     = 3
}

variable "tags" {
  description = "Additional tags for all resources"
  type        = map(string)
  default     = {}
}
