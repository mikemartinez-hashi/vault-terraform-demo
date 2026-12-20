# Vault + Terraform: Multi-Demo Deployment

## Overview

This workspace hosts multiple HashiCorp Vault demo use cases in a **single HCP Terraform deployment**. A single workspace variable — `use_case` — controls which demo deploys during each run.

```
use_case = "ephemeral-secrets"   →  KV / Ephemeral Secrets demo  (default)
use_case = "ssh-ca"              →  Vault SSH Certificate Authority demo
use_case = "all"                 →  both demos in one apply
```

Change `use_case` in the HCP TF workspace variables, trigger a run, and the correct infrastructure appears. No code changes, no branching.

---

## Use Cases

### 1. Ephemeral Secrets & State Leakage (`ephemeral-secrets`)

Demonstrates the critical difference between fetching Vault secrets the legacy way vs. the modern ephemeral way:

1. **Legacy (`data "vault_kv_secret_v2"`)** — fetches `web_api` key and intentionally leaks it into Terraform JSON state in plain text.
2. **Modern (`ephemeral "vault_kv_secret_v2"`)** — fetches `backend_api` key memory-scoped; never written to state (requires Terraform ≥ 1.10).

**What deploys**: Vault KV secrets + AWS EC2 web server with rendered HTML output.

### 2. SSH Certificate Authority (`ssh-ca`)

Proves Vault as a centralized SSH CA for field device access — centralized credential lineage with immediate revocation, zero changes to the target device.

**What deploys**: Vault SSH secrets engine + EC2 target instance (Amazon Linux 2023) pre-configured to trust the Vault CA + scoped demo operator token.

**5-step live demo**: configure CA → issue cert → connect via cert → revoke CA → connection denied → show audit log.

---

## File Structure

```
vault-terraform-demo/
├── main.tf              ← Providers, ephemeral-secrets EC2 + SG (gated)
├── vault.tf             ← Ephemeral-secrets KV resources (gated)
├── ssh-ca.tf            ← SSH CA all resources (gated)
├── locals.tf            ← use_case → run_ephemeral / run_ssh_ca booleans
├── variables.tf         ← All variables (use_case selector + per-demo vars)
├── outputs.tf           ← Conditional outputs (null when use case inactive)
├── user_data.sh         ← EC2 bootstrap for ephemeral-secrets demo
├── templates/
│   └── cloud-init.sh.tpl ← EC2 bootstrap for SSH CA target (injects CA key)
├── scripts/
│   ├── issue-and-connect.sh  ← SSH CA demo step 2
│   ├── revoke-and-test.sh    ← SSH CA demo step 3
│   └── teardown.sh
└── files/
    ├── tfc-kv-policy.hcl     ← Vault OIDC policy (covers both use cases)
    ├── vault_oidc_setup.sh   ← Bootstrap script for OIDC auth
    └── role.json             ← JWT role definition
```

---

## Prerequisites

- HCP Terraform configured with a VCS-driven or CLI-driven workflow on this directory.
- HCP Vault Cluster with:
  - KV engine enabled at `admin/kv` (for ephemeral-secrets)
  - JWT auth configured via `vault_oidc_setup.sh` (one-time setup)
- Terraform version `>= 1.10` (required for `ephemeral` block).

---

## Setup

### 1. Vault OIDC Authentication (one-time)

Run the bootstrap script locally while authenticated to your Vault cluster:

```bash
./files/vault_oidc_setup.sh
```

This writes the `tfc-kv-policy` (covering both use cases) and creates the `tfc-kv-demo` JWT role.

### 2. HCP Terraform Workspace Environment Variables

| Variable | Value | Notes |
|---|---|---|
| `TFC_VAULT_PROVIDER_AUTH` | `true` | Enables OIDC auth |
| `TFC_VAULT_ADDR` | `https://<your-vault-url>:8200` | HCP Vault public address |
| `TFC_VAULT_NAMESPACE` | `admin` | |
| `TFC_VAULT_RUN_ROLE` | `tfc-kv-demo` | JWT role created by setup script |
| `AWS_ACCESS_KEY_ID` | `AKIA...` | AWS credentials |
| `AWS_SECRET_ACCESS_KEY` | `...` | Mark **Sensitive** |

### 3. HCP Terraform Workspace Terraform Variables

| Variable | Required For | Value |
|---|---|---|
| `use_case` | always | `ephemeral-secrets` \| `ssh-ca` \| `all` |
| `region` | always | e.g. `us-east-1` |
| `environment` | ephemeral-secrets | e.g. `demo` |
| `customer_name` | ephemeral-secrets | e.g. `premier` |
| `operator_ip` | ssh-ca | Your public IP — `curl -s https://checkip.amazonaws.com` |

### 4. Deploy

Trigger a standard Terraform run from HCP Terraform.

---

## SSH CA Demo — Running the Scripts

After `terraform apply` with `use_case = "ssh-ca"`:

```bash
# Export environment variables for the demo scripts
eval "$(terraform output -raw ssh_ca_export_env)"

# Step 2 — Issue a cert and connect
./scripts/issue-and-connect.sh

# Step 3 — Revoke and verify denial
./scripts/revoke-and-test.sh

# Teardown
./scripts/teardown.sh
```

---

## Verification Tips

**Ephemeral secrets**: Expand the **State** file in HCP TF UI after apply — `backend_api_key` should **not** appear anywhere in the JSON.

**SSH CA**: After `issue-and-connect.sh`, run `ssh-keygen -L -f ~/.ssh/demo_key-cert.pub` — the `Signing CA` field will show Vault's CA fingerprint, proving the cert was Vault-issued.
