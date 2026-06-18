# -----------------------------------------------------------------------------
# locals.tf — vault-terraform-demo
# Derives which use case(s) are active from var.use_case.
# All resource files read these locals to gate their count.
# -----------------------------------------------------------------------------

locals {
  # true when the ephemeral-secrets demo resources should be created
  run_ephemeral = contains(["ephemeral-secrets", "all"], var.use_case)

  # true when the SSH CA demo resources should be created
  run_ssh_ca = contains(["ssh-ca", "all"], var.use_case)
}
