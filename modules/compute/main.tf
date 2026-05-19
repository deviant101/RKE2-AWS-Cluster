################################################################################
# EC2 Compute Module
# Creates EC2 instances for RKE2 nodes with proper tagging for
# AWS Cloud Controller Manager discovery.
# User data is rendered via templatefile() — no CLI arg parsing in scripts.
################################################################################

# -------------------------------------------------------------------
# SSH Key Pair
# -------------------------------------------------------------------
resource "aws_key_pair" "this" {
  count           = var.ssh_public_key != "" ? 1 : 0
  key_name_prefix = "${var.cluster_name}-"
  public_key      = var.ssh_public_key
  tags = merge(var.tags, {
    Name = "${var.cluster_name}-keypair"
  })
}

# -------------------------------------------------------------------
# Control Plane (Master) Instance — always exactly 1
# -------------------------------------------------------------------
resource "aws_instance" "control_plane" {
  ami                    = var.ami_id
  instance_type          = var.server_instance_type
  key_name               = var.ssh_public_key != "" ? aws_key_pair.this[0].key_name : var.existing_key_name
  subnet_id              = var.server_subnet_id
  iam_instance_profile   = var.server_instance_profile_name
  vpc_security_group_ids = var.server_security_group_ids
  root_block_device {
    volume_size           = var.server_volume_size
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }
  tags = merge(var.tags, {
    Name                                        = "${var.cluster_name}-control-plane"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
    "Role"                                      = "control-plane"
  })
  volume_tags = merge(var.tags, {
    Name                                        = "${var.cluster_name}-control-plane"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })
  source_dest_check = false
  user_data = base64encode(templatefile("${path.module}/../../scripts/control-plane-init.sh", {
    rke2_version    = var.rke2_version
    rke2_token      = var.rke2_token
    cluster_name    = var.cluster_name
    control_plane_public_ip = var.control_plane_public_ip
    tls_san         = var.tls_san
    aws_ccm_enabled = var.aws_ccm_enabled
    aws_ccm_version = var.aws_ccm_version
  }))
  lifecycle {
    ignore_changes = [ami, user_data]
  }
}

# -------------------------------------------------------------------
# Worker (Agent) Instances — flexible count
# -------------------------------------------------------------------
resource "aws_instance" "worker" {
  count                  = var.worker_count
  ami                    = var.ami_id
  instance_type          = var.worker_instance_type
  key_name               = var.ssh_public_key != "" ? aws_key_pair.this[0].key_name : var.existing_key_name
  subnet_id              = element(var.worker_subnet_ids, count.index % length(var.worker_subnet_ids))
  iam_instance_profile   = var.worker_instance_profile_name
  vpc_security_group_ids = var.worker_security_group_ids
  root_block_device {
    volume_size           = var.worker_volume_size
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }
  tags = merge(var.tags, {
    Name                                        = "${var.cluster_name}-worker-${count.index + 1}"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
    "Role"                                      = "worker"
  })
  volume_tags = merge(var.tags, {
    Name                                        = "${var.cluster_name}-worker-${count.index + 1}"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })
  source_dest_check = false
  user_data = base64encode(templatefile("${path.module}/../../scripts/worker-init.sh", {
    rke2_version = var.rke2_version
    rke2_token   = var.rke2_token
    cluster_name = var.cluster_name
    server_ip    = aws_instance.control_plane.private_ip
  }))
  depends_on = [aws_instance.control_plane]
  lifecycle {
    ignore_changes = [ami, user_data]
  }
}
