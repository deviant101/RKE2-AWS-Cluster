output "control_plane_instance_profile_name" {
  description = "Name of the control plane instance profile"
  value       = aws_iam_instance_profile.control_plane.name
}
output "control_plane_instance_profile_arn" {
  description = "ARN of the control plane instance profile"
  value       = aws_iam_instance_profile.control_plane.arn
}
output "control_plane_role_arn" {
  description = "ARN of the control plane IAM role"
  value       = aws_iam_role.control_plane.arn
}
output "control_plane_role_name" {
  description = "Name of the control plane IAM role"
  value       = aws_iam_role.control_plane.name
}
output "worker_instance_profile_name" {
  description = "Name of the worker instance profile"
  value       = aws_iam_instance_profile.worker.name
}
output "worker_instance_profile_arn" {
  description = "ARN of the worker instance profile"
  value       = aws_iam_instance_profile.worker.arn
}
output "worker_role_arn" {
  description = "ARN of the worker IAM role"
  value       = aws_iam_role.worker.arn
}
output "worker_role_name" {
  description = "Name of the worker IAM role"
  value       = aws_iam_role.worker.name
}
