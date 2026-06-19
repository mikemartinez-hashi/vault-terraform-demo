# -----------------------------------------------------------------------------
# locals.tf — vault-terraform-demo
# Derives which use case(s) are active from var.use_case.
# Pre-computes instance-level config so the unified aws_instance.web_server
# can reference clean locals instead of conditional count[0] expressions.
# try() safely returns a fallback when count = 0 resources don't exist yet.
# -----------------------------------------------------------------------------

locals {
  # ── Use-case gates ───────────────────────────────────────────────────────────
  run_ephemeral = contains(["ephemeral-secrets", "all"], var.use_case)
  run_ssh_ca    = contains(["ssh-ca", "all"], var.use_case)

  # ── Safe attribute reads ─────────────────────────────────────────────────────
  # try() returns the fallback value when the resource has count = 0 (index error).

  # Web API secret for the ephemeral-secrets demo (empty when not active)
  web_api_secret = try(data.vault_kv_secret_v2.web_api[0].data["web_api_key"], "")

  # Vault CA public key for the SSH CA demo (empty when not active)
  ca_public_key = try(vault_ssh_secret_backend_ca.demo_ca[0].public_key, "")

  # ── Unified EC2 instance config ───────────────────────────────────────────────
  # SSH CA use case takes priority when use_case = "all".

  # Key pair: Vault-generated CA backup key when ssh-ca is active, static key otherwise
  instance_key_name = local.run_ssh_ca ? try(aws_key_pair.operator_backup[0].key_name, var.key_name) : var.key_name

  # Security group IDs: SSH CA SG (port 22 from operator IP) vs web SG (80/443)
  ssh_ca_sg_id = try(aws_security_group.demo_target[0].id, null)
  web_sg_id    = try(aws_security_group.allow_ssh_and_http[0].id, null)
  instance_sg_id = local.run_ssh_ca ? local.ssh_ca_sg_id : local.web_sg_id

  # AMI: Amazon Linux 2023 for SSH CA, Ubuntu 24.04 for ephemeral-secrets
  instance_ami = local.run_ssh_ca ? data.aws_ami.amazon_linux_2023.id : try(data.aws_ami.hc-base-ubuntu-2404["amd64"].id, "")

  # user_data: cloud-init (CA trust setup) for SSH CA, Apache bootstrap for web demo
  instance_user_data = local.run_ssh_ca ? templatefile("${path.module}/templates/cloud-init.sh.tpl", {
    demo_principal = var.demo_principal
    ca_public_key  = local.ca_public_key
  }) : templatefile("${path.module}/user_data.sh", {
    environment    = var.environment
    region         = var.region
    instance_type  = var.instance_type
    web_api_secret = local.web_api_secret
  })

  # Tags: SSH CA tags vs ephemeral-secrets tags
  instance_tags = local.run_ssh_ca ? merge(var.ssh_ca_tags, {
    Name = "vault-demo-server"
    Role = "ssh-ca-demo-target"
  }) : {
    Name        = "${var.server}-${var.environment}"
    Type        = var.demo
    Environment = var.environment
    Owner       = var.owner
  }
}
