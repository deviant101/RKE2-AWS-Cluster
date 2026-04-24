output "cluster_security_group_id" {
  description = "ID of the shared cluster security group"
  value       = aws_security_group.rke2_cluster.id
}

output "server_security_group_id" {
  description = "ID of the server/control-plane security group"
  value       = aws_security_group.rke2_server.id
}

output "agent_security_group_id" {
  description = "ID of the agent/worker security group"
  value       = aws_security_group.rke2_agent.id
}

