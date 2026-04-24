output "control_plane_instance_id" {
  description = "Instance ID of the control plane node"
  value       = aws_instance.control_plane.id
}
output "control_plane_private_ip" {
  description = "Private IP of the control plane node"
  value       = aws_instance.control_plane.private_ip
}
output "control_plane_public_ip" {
  description = "Public IP of the control plane node"
  value       = aws_instance.control_plane.public_ip
}
output "worker_instance_ids" {
  description = "Instance IDs of worker nodes"
  value       = aws_instance.worker[*].id
}
output "worker_private_ips" {
  description = "Private IPs of worker nodes"
  value       = aws_instance.worker[*].private_ip
}
output "worker_public_ips" {
  description = "Public IPs of worker nodes"
  value       = aws_instance.worker[*].public_ip
}
output "key_pair_name" {
  description = "Name of the SSH key pair"
  value       = var.ssh_public_key != "" ? aws_key_pair.this[0].key_name : var.existing_key_name
}
