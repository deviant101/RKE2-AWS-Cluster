################################################################################
# Security Groups Module
# Creates security groups for RKE2 cluster nodes with all required ports
# Reference: https://docs.rke2.io/install/requirements#networking
################################################################################

# -------------------------------------------------------------------
# Shared security group for all RKE2 nodes (inter-node communication)
# -------------------------------------------------------------------
resource "aws_security_group" "rke2_cluster" {
  name_prefix = "${var.cluster_name}-cluster-"
  description = "Security group for RKE2 cluster inter-node communication"
  vpc_id      = var.vpc_id
  tags = merge(var.tags, {
    Name                                        = "${var.cluster_name}-cluster-sg"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })
  lifecycle {
    create_before_destroy = true
  }
}

# Allow all traffic between cluster nodes.
# This intentionally covers all RKE2 inter-node requirements and CNI-specific
# ports, including Cilium health/tunnel ports (ICMP 8/0, TCP 4240, UDP 8472,
# UDP 51871) as documented in RKE2 requirements.
resource "aws_security_group_rule" "cluster_internal" {
  type                     = "ingress"
  from_port                = 0
  to_port                  = 0
  protocol                 = "-1"
  source_security_group_id = aws_security_group.rke2_cluster.id
  security_group_id        = aws_security_group.rke2_cluster.id
  description              = "Allow all traffic between RKE2 cluster nodes"
}

# Allow all egress
resource "aws_security_group_rule" "cluster_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.rke2_cluster.id
  description       = "Allow all outbound traffic"
}

# -------------------------------------------------------------------
# Server (control plane) security group
# -------------------------------------------------------------------
resource "aws_security_group" "rke2_server" {
  name_prefix = "${var.cluster_name}-server-"
  description = "Security group for RKE2 server/control-plane nodes"
  vpc_id      = var.vpc_id
  tags = merge(var.tags, {
    Name                                        = "${var.cluster_name}-server-sg"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })
  lifecycle {
    create_before_destroy = true
  }
}

# Kubernetes API (6443)
resource "aws_security_group_rule" "server_api" {
  type              = "ingress"
  from_port         = 6443
  to_port           = 6443
  protocol          = "tcp"
  cidr_blocks       = var.api_access_cidrs
  security_group_id = aws_security_group.rke2_server.id
  description       = "Kubernetes API server"
}

# RKE2 supervisor/registration (9345)
resource "aws_security_group_rule" "server_supervisor" {
  type              = "ingress"
  from_port         = 9345
  to_port           = 9345
  protocol          = "tcp"
  cidr_blocks       = [var.vpc_cidr]
  security_group_id = aws_security_group.rke2_server.id
  description       = "RKE2 supervisor API for node registration"
}

# SSH access
resource "aws_security_group_rule" "server_ssh" {
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = var.ssh_access_cidrs
  security_group_id = aws_security_group.rke2_server.id
  description       = "SSH access to server nodes"
}

# etcd client port (2379) - from cluster nodes
resource "aws_security_group_rule" "server_etcd_client" {
  type                     = "ingress"
  from_port                = 2379
  to_port                  = 2380
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.rke2_cluster.id
  security_group_id        = aws_security_group.rke2_server.id
  description              = "etcd client and peer ports"
}

# Allow all egress for server
resource "aws_security_group_rule" "server_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.rke2_server.id
  description       = "Allow all outbound traffic"
}

# -------------------------------------------------------------------
# Agent (worker) security group
# -------------------------------------------------------------------
resource "aws_security_group" "rke2_agent" {
  name_prefix = "${var.cluster_name}-agent-"
  description = "Security group for RKE2 agent/worker nodes"
  vpc_id      = var.vpc_id
  tags = merge(var.tags, {
    Name                                        = "${var.cluster_name}-agent-sg"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })
  lifecycle {
    create_before_destroy = true
  }
}

# SSH access to agents
resource "aws_security_group_rule" "agent_ssh" {
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = var.ssh_access_cidrs
  security_group_id = aws_security_group.rke2_agent.id
  description       = "SSH access to agent nodes"
}

# NodePort services (30000-32767) - optional, from specified CIDRs
resource "aws_security_group_rule" "agent_nodeport" {
  count             = length(var.nodeport_access_cidrs) > 0 ? 1 : 0
  type              = "ingress"
  from_port         = 30000
  to_port           = 32767
  protocol          = "tcp"
  cidr_blocks       = var.nodeport_access_cidrs
  security_group_id = aws_security_group.rke2_agent.id
  description       = "NodePort services"
}

# NodePort UDP services (30000-32767) - optional, from specified CIDRs
resource "aws_security_group_rule" "agent_nodeport_udp" {
  count             = length(var.nodeport_access_cidrs) > 0 ? 1 : 0
  type              = "ingress"
  from_port         = 30000
  to_port           = 32767
  protocol          = "udp"
  cidr_blocks       = var.nodeport_access_cidrs
  security_group_id = aws_security_group.rke2_agent.id
  description       = "NodePort UDP services"
}

# Allow all egress for agents
resource "aws_security_group_rule" "agent_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.rke2_agent.id
  description       = "Allow all outbound traffic"
}
