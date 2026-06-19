# =============================================================================
# vault.tf — All Vault Resources for Both Demo Use Cases
# =============================================================================

# ── Ephemeral Secrets Demo: KV Seeding ───────────────────────────────────────
# No count — always run. The ephemeral block in main.tf cannot be count-gated
# and needs the KV paths to always exist in Vault.
# The data source read and EC2 injection are still gated by run_ephemeral.

resource "vault_kv_secret_v2" "web_api" {
  mount               = "kv"
  name                = "${var.customer_name}_web_api"
  delete_all_versions = true
  data_json = jsonencode({
    web_api_key = "dummy_web_api_key_for_${var.customer_name}"
  })
}

resource "vault_kv_secret_v2" "backend_api" {
  mount               = "kv"
  name                = "${var.customer_name}_backend_api"
  delete_all_versions = true
  data_json = jsonencode({
    backend_api_key = "dummy_backend_api_key_for_${var.customer_name}"
  })
}

# =============================================================================
# SSH CA Demo: Vault Resources
# Active when: use_case = "ssh-ca" or "all"
# =============================================================================

# ── Audit Device ──────────────────────────────────────────────────────────────
# Required for the revocation step: shows real issuance + revocation log entries.
# Requires sys/audit write capability on the OIDC role (see files/tfc-kv-policy.hcl).

resource "vault_audit" "demo_file" {
  count = local.run_ssh_ca ? 1 : 0
  type  = "file"
  path  = "demo-file"
  options = {
    file_path = "/tmp/vault-audit.log"
  }
}

# ── SSH Secrets Engine ────────────────────────────────────────────────────────

resource "vault_mount" "ssh_client_signer" {
  count       = local.run_ssh_ca ? 1 : 0
  path        = var.mount_path
  type        = "ssh"
  description = "SSH Certificate Authority — technician access to field devices"
}

# ── CA Key Pair (generated inside Vault) ─────────────────────────────────────
# Private key never leaves Vault. Public key is injected into the EC2 instance
# via cloud-init so sshd trusts certs signed by this CA.

resource "vault_ssh_secret_backend_ca" "demo_ca" {
  count                = local.run_ssh_ca ? 1 : 0
  backend              = vault_mount.ssh_client_signer[0].path
  generate_signing_key = true
}

# ── Signing Role ──────────────────────────────────────────────────────────────

resource "vault_ssh_secret_backend_role" "technician" {
  count    = local.run_ssh_ca ? 1 : 0
  backend  = vault_mount.ssh_client_signer[0].path
  name     = var.role_name
  key_type = "ca"

  default_user  = var.demo_principal
  allowed_users = var.demo_principal

  # Must be strings in provider v4.x+ (e.g. "3600", "86400")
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

# ── Vault Policies ────────────────────────────────────────────────────────────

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

# ── Demo Operator Token ───────────────────────────────────────────────────────
# Requires auth/token/create capability on the OIDC role (see files/tfc-kv-policy.hcl).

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
# SSH CA Demo: EC2 Key Pair
# Terraform-generated backup key — demo flow uses Vault-issued certs, not this.
# In HCP TF remote execution mode, local_sensitive_file writes to the agent's
# ephemeral filesystem; key is still recoverable from Terraform state (sensitive).
# =============================================================================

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
