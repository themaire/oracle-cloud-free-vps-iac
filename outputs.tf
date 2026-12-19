output "image" {
  value = data.oci_core_images.ubuntu.images[0].display_name
}

output "public_ip" {
  value = oci_core_instance.vps.public_ip
}

output "ssh_command" {
  value = "ssh -i ~/.ssh/id_ed25519 ubuntu@${oci_core_instance.vps.public_ip}"
}

output "budget" {
  value = "${oci_budget_budget.safety_net.display_name} : ${oci_budget_budget.safety_net.amount} / mois"
}

output "backup_bucket" {
  value = "${data.oci_objectstorage_namespace.ns.namespace}/${oci_objectstorage_bucket.hermes_backups.name}"
}

output "objectstorage_namespace" {
  value = data.oci_objectstorage_namespace.ns.namespace
}
