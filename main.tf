# =============================================================================
# main.tf — Providers + AWS Infrastructure (both demo use cases)
#
# File layout:
#   main.tf   → providers, data sources, networking, single unified EC2 instance
#   vault.tf  → ALL Vault resources (KV secrets + SSH CA engine + key pair)
#   locals.tf → use-case booleans + pre-computed EC2 config
# =============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0.0"
    }
    vault = {
      source  = "hashicorp/vault"
      version = ">= 4.4.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

provider "aws" {
  region = var.region
}

provider "vault" {
  # OIDC Authentication and Vault Namespace are handled dynamically via TFC Workspace variables
  # (TFC_VAULT_PROVIDER_AUTH, TFC_VAULT_NAMESPACE, TFC_VAULT_ADDR, TFC_VAULT_RUN_ROLE)
}

# =============================================================================
# Vault Data Sources — Ephemeral Secrets Demo
# =============================================================================

# LEAKY SECRET: Fetched conventionally — will appear in Terraform state.
# depends_on ensures Vault has written the secret before this data source reads it.
data "vault_kv_secret_v2" "web_api" {
  count      = local.run_ephemeral ? 1 : 0
  mount      = "kv"
  name       = "${var.customer_name}_web_api"
  depends_on = [vault_kv_secret_v2.web_api]
}

# SECURE SECRET: Fetched ephemerally — never written to Terraform state.
# NOTE: ephemeral resources do NOT support count. This block is always declared.
# The KV secrets are always seeded (no count in vault.tf) so the path always exists.
# depends_on ensures ordering: resource creates first, then this block reads.
ephemeral "vault_kv_secret_v2" "backend_api" {
  mount      = "kv"
  name       = "${var.customer_name}_backend_api"
  depends_on = [vault_kv_secret_v2.backend_api]
}

# =============================================================================
# AWS Data Sources — used by both demos
# =============================================================================

# Ubuntu 24.04 AMI (ephemeral-secrets demo web server)
# Gated to empty set when not needed to avoid querying an account-specific AMI.
data "aws_ami" "hc-base-ubuntu-2404" {
  for_each    = local.run_ephemeral ? toset(["amd64", "arm64"]) : toset([])
  most_recent = true
  owners      = ["888995627335"] # ami-prod account

  filter {
    name   = "name"
    values = [format("hc-base-ubuntu-2404-%s-*", each.value)]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}

# Amazon Linux 2023 AMI (SSH CA demo target — always fetch, ungated read)
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}

# Default VPC + subnets (used by both security groups and the unified instance)
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# =============================================================================
# Security Groups
# =============================================================================

# Ephemeral Secrets Demo — allows HTTP/HTTPS from anywhere
resource "aws_security_group" "allow_ssh_and_http" {
  count       = local.run_ephemeral ? 1 : 0
  name        = "allow_ssh_and_http-${var.environment}"
  description = "Allows HTTP/HTTPS traffic — Vault Ephemeral Secrets Demo"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Demo only — restrict in production
  }

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Demo only — restrict in production
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# SSH CA Demo — SSH access scoped to demo operator IP only
resource "aws_security_group" "demo_target" {
  count       = local.run_ssh_ca ? 1 : 0
  name        = "vault-ssh-ca-demo-target"
  description = "SSH from demo operator IP only — Vault SSH CA Demo"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH from demo operator"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["${var.operator_ip}/32"]
  }

  egress {
    description = "Allow all outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.ssh_ca_tags, {
    Name = "vault-ssh-ca-demo-target-sg"
  })
}

# =============================================================================
# Unified Demo EC2 Instance
# One instance serves both use cases — config comes from locals.tf.
# SSH CA takes priority when use_case = "all".
# =============================================================================

resource "aws_instance" "web_server" {
  count = (local.run_ephemeral || local.run_ssh_ca) ? 1 : 0

  ami           = local.instance_ami
  instance_type = var.instance_type
  key_name      = local.instance_key_name

  # vpc_security_group_ids works for both the web SG and the SSH CA SG
  vpc_security_group_ids      = compact([local.instance_sg_id])
  subnet_id                   = tolist(data.aws_subnets.default.ids)[0]
  associate_public_ip_address = true

  user_data                   = local.instance_user_data
  user_data_replace_on_change = true

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 8
    delete_on_termination = true
    encrypted             = true
  }

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
    http_endpoint               = "enabled"
  }

  tags = local.instance_tags

  # Ensures the Vault CA is ready before cloud-init embeds its public key
  depends_on = [vault_ssh_secret_backend_ca.demo_ca]
}
