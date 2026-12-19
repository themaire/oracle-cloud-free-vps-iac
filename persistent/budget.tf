# Filet de sécurité financier : tout ce projet doit rester dans les limites Always Free.
# Un compte « Pay As You Go » facture ce qui dépasse : on veut le savoir au premier centime.

resource "oci_budget_budget" "safety_net" {
  compartment_id = var.compartment_id
  display_name   = "always-free-safety-net"
  description    = "Tout doit rester Always Free : alerte au premier centime"
  amount         = var.budget_amount
  reset_period   = "MONTHLY"
  target_type    = "COMPARTMENT"
  targets        = [var.compartment_id]
}

# Dépense réelle : dès 1 % du budget (soit 0,01 pour un budget de 1)
resource "oci_budget_alert_rule" "actual_spend" {
  budget_id      = oci_budget_budget.safety_net.id
  display_name   = "depense-reelle"
  type           = "ACTUAL"
  threshold_type = "PERCENTAGE"
  threshold      = 1
  recipients     = var.budget_alert_email
  message        = "Oracle Cloud facture quelque chose sur le compte : une ressource dépasse les limites Always Free."
}

# Prévision : Oracle estime que le budget sera dépassé d'ici la fin du mois
resource "oci_budget_alert_rule" "forecast_spend" {
  budget_id      = oci_budget_budget.safety_net.id
  display_name   = "depassement-prevu"
  type           = "FORECAST"
  threshold_type = "PERCENTAGE"
  threshold      = 100
  recipients     = var.budget_alert_email
  message        = "Oracle prévoit un dépassement du budget ce mois-ci : vérifier les ressources hors Always Free."
}
