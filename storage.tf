# Accès de la VM au bucket de sauvegardes. Le bucket lui-même, sa règle de cycle de vie et le
# budget sont dans la couche persistante (persistent/) : ils survivent à un terraform destroy.
# La VM s'y authentifie par « instance principal » : aucune clé API stockée sur la VM.

data "oci_objectstorage_namespace" "ns" {
  compartment_id = var.compartment_id
}

# Identité de la VM : le groupe ne contient QUE cette instance (l'OCID suit si la VM est recréée)
resource "oci_identity_dynamic_group" "vps" {
  compartment_id = var.compartment_id
  name           = "vps-free-instance"
  description    = "La VM vps-free (instance principal pour les sauvegardes)"
  matching_rule  = "instance.id = '${oci_core_instance.vps.id}'"
}

# Moindre privilège : la VM peut déposer et lire des sauvegardes dans CE bucket,
# mais pas les supprimer ni les écraser (seul le cycle de vie supprime).
resource "oci_identity_policy" "vps_backups" {
  compartment_id = var.compartment_id
  name           = "vps-free-backups"
  description    = "La VM dépose ses sauvegardes chiffrées dans le bucket ${var.backup_bucket_name}"
  statements = [
    "Allow dynamic-group ${oci_identity_dynamic_group.vps.name} to read buckets in tenancy where target.bucket.name = '${var.backup_bucket_name}'",
    "Allow dynamic-group ${oci_identity_dynamic_group.vps.name} to manage objects in tenancy where all {target.bucket.name = '${var.backup_bucket_name}', any {request.permission = 'OBJECT_CREATE', request.permission = 'OBJECT_INSPECT', request.permission = 'OBJECT_READ'}}",
  ]
}
