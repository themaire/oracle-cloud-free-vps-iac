output "objectstorage_namespace" {
  value = data.oci_objectstorage_namespace.ns.namespace
}

output "backup_bucket" {
  value = "${data.oci_objectstorage_namespace.ns.namespace}/${oci_objectstorage_bucket.hermes_backups.name}"
}

output "budget" {
  value = "${oci_budget_budget.safety_net.display_name} : ${oci_budget_budget.safety_net.amount} / mois"
}
