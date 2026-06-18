# =============================================================================
# tfc-kv-policy.hcl — Vault policy for the TFC OIDC role (tfc-kv-demo)
# Updated to support both demo use cases:
#   - ephemeral-secrets: read KV secrets
#   - ssh-ca: manage SSH engine, audit device, issue demo tokens
#
# Apply with: vault policy write tfc-kv-policy files/tfc-kv-policy.hcl
# =============================================================================

# ── Ephemeral Secrets Demo ─────────────────────────────────────────────────────
path "kv/data/*" {
  capabilities = ["read"]
}

# ── SSH CA Demo ────────────────────────────────────────────────────────────────

# Mount and configure the SSH secrets engine
path "sys/mounts/ssh-client-signer" {
  capabilities = ["create", "read", "update", "delete"]
}
path "sys/mounts/ssh-client-signer/tune" {
  capabilities = ["read", "update"]
}
path "ssh-client-signer/*" {
  capabilities = ["create", "read", "update", "delete", "list"]
}

# Enable and manage the audit device
path "sys/audit" {
  capabilities = ["read", "sudo"]
}
path "sys/audit/*" {
  capabilities = ["create", "read", "update", "delete", "sudo"]
}

# Create and manage Vault policies
path "sys/policies/acl/*" {
  capabilities = ["create", "read", "update", "delete", "list"]
}

# Create token roles and issue demo operator tokens
path "auth/token/roles/*" {
  capabilities = ["create", "read", "update", "delete", "list"]
}
path "auth/token/create/*" {
  capabilities = ["create", "update"]
}
path "auth/token/create" {
  capabilities = ["create", "update"]
}
path "auth/token/lookup-self" {
  capabilities = ["read"]
}
