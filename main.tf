################################################################################
# Root Module - RKE2 Cluster on AWS
# 1 Control Plane (master) + N Worker nodes
# Assembles all modules and passes outputs between them
################################################################################

# -------------------------------------------------------------------
# Lookup latest Ubuntu 22.04 AMI if not specified
# -------------------------------------------------------------------
data "aws_ami" "ubuntu" {
  count       = var.ami_id == "" ? 1 : 0
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

locals {
  ami_id     = var.ami_id != "" ? var.ami_id : data.aws_ami.ubuntu[0].id
  rke2_token = var.rke2_token != "" ? var.rke2_token : random_password.rke2_token[0].result
  common_tags = {
    Cluster     = var.cluster_name
    Environment = var.environment
  }
}

resource "random_password" "rke2_token" {
  count   = var.rke2_token == "" ? 1 : 0
  length  = 48
  special = false
}

# -------------------------------------------------------------------
# VPC Module
# -------------------------------------------------------------------
module "vpc" {
  source       = "./modules/vpc"
  cluster_name = var.cluster_name
  vpc_cidr     = var.vpc_cidr
  subnet_count = 3
  tags         = local.common_tags
}

# -------------------------------------------------------------------
# Security Groups Module
# -------------------------------------------------------------------
module "security_groups" {
  source                = "./modules/security-groups"
  cluster_name          = var.cluster_name
  vpc_id                = module.vpc.vpc_id
  vpc_cidr              = module.vpc.vpc_cidr_block
  api_access_cidrs      = var.api_access_cidrs
  ssh_access_cidrs      = var.ssh_access_cidrs
  nodeport_access_cidrs = var.nodeport_access_cidrs
  tags                  = local.common_tags
}

# -------------------------------------------------------------------
# IAM Module
# -------------------------------------------------------------------
module "iam" {
  source       = "./modules/iam"
  cluster_name = var.cluster_name
  tags         = local.common_tags
}

# -------------------------------------------------------------------
# Compute Module
# -------------------------------------------------------------------
module "compute" {
  source       = "./modules/compute"
  cluster_name = var.cluster_name
  ami_id       = local.ami_id

  # Control plane (master) configuration
  server_instance_type         = var.server_instance_type
  server_volume_size           = var.server_volume_size
  server_instance_profile_name = module.iam.control_plane_instance_profile_name
  server_security_group_ids = [
    module.security_groups.cluster_security_group_id,
    module.security_groups.server_security_group_id,
  ]

  # Worker configuration
  worker_count                 = var.worker_count
  worker_instance_type         = var.worker_instance_type
  worker_volume_size           = var.worker_volume_size
  worker_instance_profile_name = module.iam.worker_instance_profile_name
  worker_security_group_ids = [
    module.security_groups.cluster_security_group_id,
    module.security_groups.agent_security_group_id,
  ]

  # Networking — master gets its own subnet, workers share 2 subnets
  server_subnet_id  = module.vpc.public_subnet_ids[0]
  worker_subnet_ids = slice(module.vpc.public_subnet_ids, 1, 3)

  # RKE2 configuration (passed to templatefile in user_data)
  rke2_version    = var.rke2_version
  rke2_token      = local.rke2_token
  tls_san         = var.tls_san
  aws_ccm_enabled = var.aws_ccm_enabled
  aws_ccm_version = var.aws_ccm_version

  # SSH
  ssh_public_key = file(pathexpand(var.ssh_public_key_path))
  tags           = local.common_tags
}
