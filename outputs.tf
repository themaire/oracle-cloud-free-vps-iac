output "image" {
  value = data.oci_core_images.ubuntu.images[0].display_name
}

output "public_ip" {
  value = oci_core_instance.vps.public_ip
}

output "ssh_command" {
  value = "ssh -i ~/.ssh/id_ed25519 ubuntu@${oci_core_instance.vps.public_ip}"
}


output "backup_bucket" {
  value = "${data.oci_objectstorage_namespace.ns.namespace}/${var.backup_bucket_name}"
}

output "objectstorage_namespace" {
  value = data.oci_objectstorage_namespace.ns.namespace
}
