variable "cluster_name" {
  description = "Name of the RKE2 cluster"
  type        = string
}
variable "tags" {
  description = "Additional tags for all resources"
  type        = map(string)
  default     = {}
}
