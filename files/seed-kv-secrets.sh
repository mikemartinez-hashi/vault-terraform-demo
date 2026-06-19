#!/usr/bin/env bash
# =============================================================================
# seed-kv-secrets.sh — Pre-seed Vault KV secrets for the Ephemeral Secrets Demo
#
# Run this ONCE before the first `terraform apply` with use_case = "ephemeral-secrets".
# Subsequent Terraform runs will find the secrets already in place.
#
# Usage:
#   export VAULT_TOKEN=<your-token>
#   ./files/seed-kv-secrets.sh <customer_name>
#
# Example:
#   ./files/seed-kv-secrets.sh allen
#
# Why this script exists:
#   Terraform ephemeral resources open during the PLAN phase — before any
#   managed resources are applied. This means Terraform cannot create a KV
#   secret and then read it ephemerally in the same run. The secret must
#   already exist when `terraform plan` runs.
# =============================================================================

set -euo pipefail

CUSTOMER_NAME="${1:-demo}"

export VAULT_ADDR="https://vault-demo-cluster-public-vault-b71960ee.491753e4.z1.hashicorp.cloud:8200"
export VAULT_NAMESPACE="admin"

if [[ -z "${VAULT_TOKEN:-}" ]]; then
  echo "ERROR: VAULT_TOKEN is not set. Export a valid Vault token before running this script."
  exit 1
fi

echo "Seeding KV secrets for customer: ${CUSTOMER_NAME}"
echo "  Vault: ${VAULT_ADDR}"
echo "  Namespace: ${VAULT_NAMESPACE}"
echo ""

# Seed the 'leaky' secret — this one will be read via data source and appear in Terraform state
vault kv put "kv/${CUSTOMER_NAME}_web_api" \
  web_api_key="dummy_web_api_key_for_${CUSTOMER_NAME}"

echo "  ✓ kv/${CUSTOMER_NAME}_web_api"

# Seed the 'secure' secret — this one will be read via ephemeral block and NOT appear in state
vault kv put "kv/${CUSTOMER_NAME}_backend_api" \
  backend_api_key="dummy_backend_api_key_for_${CUSTOMER_NAME}"

echo "  ✓ kv/${CUSTOMER_NAME}_backend_api"

echo ""
echo "Done. Both secrets seeded at:"
echo "  kv/data/${CUSTOMER_NAME}_web_api"
echo "  kv/data/${CUSTOMER_NAME}_backend_api"
echo ""
echo "Now set the following in your HCP TF workspace:"
echo "  customer_name = \"${CUSTOMER_NAME}\""
echo "  use_case      = \"ephemeral-secrets\""
echo ""
echo "Then trigger a Terraform run. The ephemeral block will read backend_api"
echo "without writing it to state — check the state file in HCP TF UI to verify."
