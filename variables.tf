variable "compartment_id" {
  description = "OCID du compartiment (ici la racine du compte / tenancy)"
  type        = string
}

variable "ssh_public_key_path" {
  description = "Chemin de la clé SSH publique autorisée sur la VM"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "instance_name" {
  type    = string
  default = "vps-free"
}

# Always Free Ampere A1 : limite de CE compte = 2 OCPU / 12 Go (vérifiée via oci_limits)
variable "ocpus" {
  type    = number
  default = 4
}

variable "memory_gb" {
  type    = number
  default = 24
}

# Always Free : 200 Go de stockage bloc au total (minimum 47 Go par boot volume)
variable "boot_volume_gb" {
  type    = number
  default = 50
}

variable "ssh_allowed_cidr" {
  description = "Adresses autorisées en SSH (resserre sur ton IP si possible, ex. 1.2.3.4/32)"
  type        = string
  default     = "0.0.0.0/0"
}

# === Budget (budget.tf) ===
variable "budget_alert_email" {
  description = "Adresse qui reçoit les alertes de budget"
  type        = string
}

variable "budget_amount" {
  description = "Budget mensuel du compte, dans la devise du compte (1 = filet de sécurité : tout doit rester Always Free)"
  type        = number
  default     = 1
}

# === Sauvegardes (storage.tf) ===
variable "backup_bucket_name" {
  type    = string
  default = "hermes-backups"
}

variable "backup_retention_days" {
  description = "Les sauvegardes plus anciennes sont supprimées par Object Storage (reste loin des 10 Go Always Free)"
  type        = number
  default     = 30
}
