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
# Ephemeral Secrets Demo Resources
# Active when: use_case = "ephemeral-secrets" or "all"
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
# The KV secrets are always seeded (no count in vault.tf) so the path always
# exists — the value is only injected into the EC2 instance when run_ephemeral=true.
# namespace must be set explicitly: ephemeral resources open their own client
# lifecycle and do not always inherit TFC_VAULT_NAMESPACE from the provider config.
ephemeral "vault_kv_secret_v2" "backend_api" {
  mount      = "kv"
  name       = "${var.customer_name}_backend_api"
  depends_on = [vault_kv_secret_v2.backend_api]
}

# Get AMI ID — gated to empty set when not running the ephemeral demo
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

# Create a Security Group to allow SSH and HTTP traffic
resource "aws_security_group" "allow_ssh_and_http" {
  count = local.run_ephemeral ? 1 : 0
  name  = "allow_ssh_and_http-${var.environment}"

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Allow HTTPS from anywhere (demo only — restrict in production)
  }

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"] # Allow HTTP from anywhere (demo only — restrict in production)
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Create an EC2 Instance
resource "aws_instance" "web_server" {
  count         = local.run_ephemeral ? 1 : 0
  ami           = data.aws_ami.hc-base-ubuntu-2404["amd64"].id
  instance_type = var.instance_type

  key_name = var.key_name
  security_groups = [
    aws_security_group.allow_ssh_and_http[0].name
  ]

  tags = {
    Name        = "${var.server}-${var.environment}"
    Type        = var.demo
    Environment = var.environment
    Owner       = var.owner
  }

  user_data = templatefile("${path.module}/user_data.sh", {
    environment    = var.environment
    region         = var.region
    instance_type  = var.instance_type
    web_api_secret = data.vault_kv_secret_v2.web_api[0].data["web_api_key"]
  })
}

