# =============================================================================
# Use-Case Selector
# Set this variable in the HCP TF workspace to choose which demo deploys.
#   "ephemeral-secrets" → existing KV / ephemeral secrets demo (default)
#   "ssh-ca"            → Vault SSH Certificate Authority demo
#   "all"               → both demos in a single apply
# =============================================================================

variable "use_case" {
  type        = string
  description = "Which demo use case to deploy. Set as a Terraform variable in the HCP TF workspace."
  default     = "ephemeral-secrets"

  validation {
    condition     = contains(["ephemeral-secrets", "ssh-ca", "all"], var.use_case)
    error_message = "use_case must be one of: ephemeral-secrets | ssh-ca | all"
  }
}

# =============================================================================
# Existing Variables — Ephemeral Secrets Demo
# =============================================================================

variable "vault_namespace" {
  type        = string
  description = "Vault namespace. Must be set explicitly on ephemeral resources — they don't always inherit TFC_VAULT_NAMESPACE from the provider config. HCP Vault Dedicated default is 'admin'."
  default     = "admin"
}

variable "region" {
  type        = string
  description = "AWS Region"
}

variable "instance_type" {
  type        = string
  description = "EC2 Instance Type (used by both demos)"
  default     = "t3.medium"
  # default     = "t3.large"
  # default     = "t3.micro"
}

# variable "ami" {
#   type        = string
#   description = "AMI for EC2 Instance"
# }

# variable "allow_sg" {
#   type        = string
#   description = "AMI for EC2 Instance"
#   default     = "sg-001c64f56592ce4ee"
# }

variable "key_name" {
  type        = string
  description = "The name of the existing key pair for SSH access"
  default     = "linux-demo-kp"
}

variable "customer_name" {
  type        = string
  description = "Customer name used to namespace KV secrets (e.g. 'allen', 'premier'). Defaults to 'demo' when use_case = ssh-ca."
  default     = "demo"
}

variable "server" {
  type    = string
  default = "web-server"
}

variable "demo" {
  type    = string
  default = "tf-demo"
}

variable "environment" {
  type        = string
  description = "Environment Type"
}

variable "owner" {
  type    = string
  default = "SE Team"
}

# =============================================================================
# SSH CA Demo Variables
# Only required when use_case = "ssh-ca" or "all"
# =============================================================================

variable "mount_path" {
  description = "Vault path where the SSH secrets engine is mounted."
  type        = string
  default     = "ssh-client-signer"
}

variable "role_name" {
  description = "Name of the SSH signing role in Vault."
  type        = string
  default     = "technician-role"
}

variable "demo_principal" {
  description = "SSH principal (Linux username) that Vault-issued certificates will authenticate as."
  type        = string
  default     = "demo-tech"
}

variable "cert_ttl" {
  description = "Default TTL for issued SSH certificates, in seconds. 3600 = 1 hour."
  type        = number
  default     = 3600
}

variable "cert_max_ttl" {
  description = "Maximum TTL allowed for issued SSH certificates, in seconds. 86400 = 24 hours."
  type        = number
  default     = 86400
}

variable "operator_ip" {
  description = "Your public IP (e.g. 203.0.113.42). Scopes the EC2 security group so SSH is only reachable from the demo operator. Find yours: curl -s https://checkip.amazonaws.com. Required when use_case is ssh-ca or all."
  type        = string
  default     = "0.0.0.0" # Safe placeholder — overridden via HCP TF workspace variable

  validation {
    condition     = can(regex("^\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}$", var.operator_ip))
    error_message = "operator_ip must be a valid IPv4 address (no CIDR suffix). Example: 203.0.113.42"
  }
}

variable "demo_key_name" {
  description = "Name for the AWS EC2 key pair used as emergency backup access for the SSH CA demo."
  type        = string
  default     = "vault-ssh-ca-demo-operator"
}

variable "ssh_ca_tags" {
  description = "AWS resource tags for SSH CA demo resources."
  type        = map(string)
  default = {
    Project     = "vault-ssh-ca-demo"
    Environment = "demo"
    ManagedBy   = "terraform"
    Demo        = "ssh-ca"
  }
}
