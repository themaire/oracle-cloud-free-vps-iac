variable "compartment_id" {
  description = "OCID du compartiment (ici la racine du compte / tenancy)"
  type        = string
}

variable "budget_alert_email" {
  description = "Adresse qui reçoit les alertes de budget"
  type        = string
}

variable "budget_amount" {
  description = "Budget mensuel du compte, dans la devise du compte (1 = filet de sécurité : tout doit rester Always Free)"
  type        = number
  default     = 1
}

variable "backup_bucket_name" {
  type    = string
  default = "hermes-backups"
}

variable "backup_retention_days" {
  description = "Les sauvegardes plus anciennes sont supprimées par Object Storage (reste loin des 10 Go Always Free)"
  type        = number
  default     = 30
}
