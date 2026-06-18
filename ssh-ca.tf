# =============================================================================
# ssh-ca.tf — Vault SSH Certificate Authority Demo
# Active when: use_case = "ssh-ca" or "all"
# All resources are gated with count = local.run_ssh_ca ? 1 : 0
#
# Demo narrative: Vault as an SSH CA for Allen Control Systems field devices.
# Proves: cert issuance, centralized revocation, zero target-side changes,
# full audit lineage — all in a 5-step live demo.
# =============================================================================

# ── Vault Audit Device ─────────────────────────────────────────────────────────
# Required for the revocation step: shows real issuance + revocation log entries.
# NOTE: Requires sys/audit write capability on the OIDC role (see files/tfc-kv-policy.hcl).

resource "vault_audit" "demo_file" {
  count = local.run_ssh_ca ? 1 : 0
  type  = "file"
  path  = "demo-file"

  options = {
    file_path = "/tmp/vault-audit.log"
  }
}

# ── SSH Secrets Engine Mount ───────────────────────────────────────────────────

resource "vault_mount" "ssh_client_signer" {
  count       = local.run_ssh_ca ? 1 : 0
  path        = var.mount_path
  type        = "ssh"
  description = "SSH Certificate Authority — technician access to field devices"
}

# ── CA Key Pair Generation ─────────────────────────────────────────────────────
# Vault generates and stores the CA key pair internally.
# The private key never leaves Vault — only the public key is distributed
# to the target instance's TrustedUserCAKeys.

resource "vault_ssh_secret_backend_ca" "demo_ca" {
  count                = local.run_ssh_ca ? 1 : 0
  backend              = vault_mount.ssh_client_signer[0].path
  generate_signing_key = true
}

# ── Technician Signing Role ────────────────────────────────────────────────────

resource "vault_ssh_secret_backend_role" "technician" {
  count    = local.run_ssh_ca ? 1 : 0
  backend  = vault_mount.ssh_client_signer[0].path
  name     = var.role_name
  key_type = "ca"

  default_user  = var.demo_principal
  allowed_users = var.demo_principal

  ttl     = tostring(var.cert_ttl)
  max_ttl = tostring(var.cert_max_ttl)

  allow_user_certificates = true
  allow_host_certificates = false
  allow_subdomains        = false
  allow_bare_domains      = false

  default_extensions = {
    "permit-pty"              = ""
    "permit-agent-forwarding" = ""
  }
}

# ── Vault Policies ─────────────────────────────────────────────────────────────

resource "vault_policy" "ssh_cert_issuer" {
  count = local.run_ssh_ca ? 1 : 0
  name  = "ssh-cert-issuer"

  policy = <<-EOT
    path "${var.mount_path}/sign/${var.role_name}" {
      capabilities = ["create", "update"]
    }
    path "${var.mount_path}/config/ca" {
      capabilities = ["read"]
    }
    path "auth/token/lookup-self" {
      capabilities = ["read"]
    }
    path "auth/token/renew-self" {
      capabilities = ["update"]
    }
    path "auth/token/revoke-self" {
      capabilities = ["update"]
    }
  EOT
}

resource "vault_policy" "ssh_cert_auditor" {
  count = local.run_ssh_ca ? 1 : 0
  name  = "ssh-cert-auditor"

  policy = <<-EOT
    path "sys/audit" {
      capabilities = ["read"]
    }
    path "sys/audit/*" {
      capabilities = ["read"]
    }
    path "sys/policies/acl/*" {
      capabilities = ["read", "list"]
    }
    path "sys/capabilities-self" {
      capabilities = ["update"]
    }
  EOT
}

resource "vault_policy" "ssh_ca_rotator" {
  count = local.run_ssh_ca ? 1 : 0
  name  = "ssh-ca-rotator"

  policy = <<-EOT
    path "${var.mount_path}/config/ca" {
      capabilities = ["create", "update", "delete"]
    }
    path "sys/mounts/${var.mount_path}" {
      capabilities = ["read", "update", "delete"]
    }
    path "sys/mounts/${var.mount_path}/tune" {
      capabilities = ["read", "update"]
    }
  EOT
}

# ── Demo Operator Token ────────────────────────────────────────────────────────
# NOTE: Requires auth/token/create capability on the OIDC role
# (see files/tfc-kv-policy.hcl).

resource "vault_token_auth_backend_role" "demo_operator" {
  count     = local.run_ssh_ca ? 1 : 0
  role_name = "demo-operator"
  allowed_policies = [
    vault_policy.ssh_cert_issuer[0].name,
    vault_policy.ssh_cert_auditor[0].name,
    vault_policy.ssh_ca_rotator[0].name,
  ]
  orphan                 = true
  renewable              = true
  token_period           = 28800 # 8-hour demo session
  token_explicit_max_ttl = 86400 # Hard ceiling: 24 hours
}

resource "vault_token" "demo_operator" {
  count     = local.run_ssh_ca ? 1 : 0
  role_name = vault_token_auth_backend_role.demo_operator[0].role_name
  policies = [
    vault_policy.ssh_cert_issuer[0].name,
    vault_policy.ssh_cert_auditor[0].name,
    vault_policy.ssh_ca_rotator[0].name,
  ]
  renewable = true
  ttl       = "8h"

  metadata = {
    purpose   = "vault-ssh-ca-demo"
    demo      = "ssh-ca"
    issued_by = "terraform"
  }
}

# =============================================================================
# SSH CA Demo — AWS Target Instance
# =============================================================================

# ── Operator Backup Key Pair ───────────────────────────────────────────────────
# Emergency access key — the demo flow uses Vault-issued certs.
# In HCP TF remote execution mode, local_sensitive_file writes to the agent's
# ephemeral filesystem. The key is still recoverable from Terraform state.

resource "tls_private_key" "operator_backup" {
  count     = local.run_ssh_ca ? 1 : 0
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "operator_backup" {
  count      = local.run_ssh_ca ? 1 : 0
  key_name   = var.demo_key_name
  public_key = tls_private_key.operator_backup[0].public_key_openssh
  tags       = var.ssh_ca_tags
}

resource "local_sensitive_file" "operator_private_key" {
  count           = local.run_ssh_ca ? 1 : 0
  filename        = pathexpand("~/.ssh/${var.demo_key_name}.pem")
  content         = tls_private_key.operator_backup[0].private_key_pem
  file_permission = "0600"
}

# ── Amazon Linux 2023 AMI ─────────────────────────────────────────────────────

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

# ── VPC / Networking ──────────────────────────────────────────────────────────

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# ── Security Group ─────────────────────────────────────────────────────────────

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

# ── EC2 Demo Target Instance ───────────────────────────────────────────────────

resource "aws_instance" "demo_target" {
  count                       = local.run_ssh_ca ? 1 : 0
  ami                         = data.aws_ami.amazon_linux_2023.id
  instance_type               = var.instance_type
  key_name                    = aws_key_pair.operator_backup[0].key_name
  subnet_id                   = tolist(data.aws_subnets.default.ids)[0]
  vpc_security_group_ids      = [aws_security_group.demo_target[0].id]
  associate_public_ip_address = true

  # The CA public key is injected inline so cloud-init can write it to
  # TrustedUserCAKeys on first boot — no local-exec required.
  user_data = templatefile("${path.module}/templates/cloud-init.sh.tpl", {
    demo_principal = var.demo_principal
    ca_public_key  = vault_ssh_secret_backend_ca.demo_ca[0].public_key
  })
  user_data_replace_on_change = true

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 8
    delete_on_termination = true
    encrypted             = true

    tags = merge(var.ssh_ca_tags, {
      Name = "vault-ssh-ca-demo-target-root"
    })
  }

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 1
    http_endpoint               = "enabled"
  }

  tags = merge(var.ssh_ca_tags, {
    Name = "vault-ssh-ca-demo-target"
    Role = "ssh-ca-demo-target"
  })

  depends_on = [vault_ssh_secret_backend_ca.demo_ca]
}
