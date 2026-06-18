# =============================================================================
# outputs.tf — Conditional outputs for both demo use cases
# Values are null when a use case is not active (count = 0 resources).
# =============================================================================

# ── Ephemeral Secrets Demo Outputs ────────────────────────────────────────────

output "web_server_public_ip" {
  description = "Public IP of the ephemeral-secrets demo web server."
  value       = local.run_ephemeral ? aws_instance.web_server[0].public_ip : null
}

output "web_server_public_dns" {
  description = "Public DNS of the ephemeral-secrets demo web server."
  value       = local.run_ephemeral ? aws_instance.web_server[0].public_dns : null
}

output "web_server_instance_id" {
  description = "Instance ID of the ephemeral-secrets demo web server."
  value       = local.run_ephemeral ? aws_instance.web_server[0].id : null
}

# ── SSH CA Demo Outputs ───────────────────────────────────────────────────────

output "ssh_ca_public_key" {
  description = "Vault-generated CA public key. Display to the customer to show the CA lives in Vault."
  value       = local.run_ssh_ca ? vault_ssh_secret_backend_ca.demo_ca[0].public_key : null
}

output "ssh_ca_target_ip" {
  description = "Public IP of the SSH CA demo target instance."
  value       = local.run_ssh_ca ? aws_instance.demo_target[0].public_ip : null
}

output "ssh_ca_sign_endpoint" {
  description = "Full Vault path for signing SSH public keys."
  value       = local.run_ssh_ca ? "${var.mount_path}/sign/${var.role_name}" : null
}

output "ssh_ca_demo_token" {
  description = "Scoped Vault token for the SSH CA demo operator. Set as VAULT_TOKEN before running demo scripts."
  value       = local.run_ssh_ca ? vault_token.demo_operator[0].client_token : null
  sensitive   = true
}

output "ssh_ca_export_env" {
  description = "Run this after terraform apply to set env vars for the demo scripts."
  value = local.run_ssh_ca ? join("\n", [
    "export VAULT_TOKEN=\"$(terraform output -raw ssh_ca_demo_token)\"",
    "export TARGET_IP=\"$(terraform output -raw ssh_ca_target_ip)\"",
    "export DEMO_PRINCIPAL=\"${var.demo_principal}\"",
    "export MOUNT_PATH=\"${var.mount_path}\"",
    "export ROLE_NAME=\"${var.role_name}\"",
  ]) : null
}

# ── Active Use Case ───────────────────────────────────────────────────────────

output "active_use_case" {
  description = "Which demo use case is currently deployed."
  value       = var.use_case
}
