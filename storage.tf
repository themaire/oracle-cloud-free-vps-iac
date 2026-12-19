# Sauvegardes nocturnes de Hermes : bucket Object Storage Always Free (10 Go Standard en
# compte payant, 50 000 requêtes/mois). ~10 Mo par nuit x 30 jours = ~300 Mo.
# La VM s'y authentifie par « instance principal » : aucune clé API stockée sur la VM.

data "oci_objectstorage_namespace" "ns" {
  compartment_id = var.compartment_id
}

resource "oci_objectstorage_bucket" "hermes_backups" {
  compartment_id = var.compartment_id
  namespace      = data.oci_objectstorage_namespace.ns.namespace
  name           = var.backup_bucket_name
  storage_tier   = "Standard"
  access_type    = "NoPublicAccess"
  versioning     = "Disabled" # pas de copies cachées qui grossiraient en silence
}

# Object Storage doit être autorisé à supprimer lui-même les objets (règles de cycle de vie)
resource "oci_identity_policy" "objectstorage_lifecycle" {
  compartment_id = var.compartment_id
  name           = "objectstorage-lifecycle"
  description    = "Autorise Object Storage à appliquer les règles de cycle de vie (suppression des vieilles sauvegardes)"
  statements = [
    "Allow service objectstorage-${data.oci_identity_regions.home.regions[0].name} to manage object-family in tenancy",
  ]
}

resource "oci_objectstorage_object_lifecycle_policy" "hermes_backups" {
  namespace = data.oci_objectstorage_namespace.ns.namespace
  bucket    = oci_objectstorage_bucket.hermes_backups.name

  rules {
    name        = "supprimer-apres-${var.backup_retention_days}-jours"
    action      = "DELETE"
    is_enabled  = true
    time_amount = var.backup_retention_days
    time_unit   = "DAYS"
    target      = "objects"
  }

  depends_on = [oci_identity_policy.objectstorage_lifecycle]
}

data "oci_identity_regions" "home" {
  filter {
    name   = "key"
    values = [data.oci_identity_tenancy.this.home_region_key]
  }
}

data "oci_identity_tenancy" "this" {
  tenancy_id = var.compartment_id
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
