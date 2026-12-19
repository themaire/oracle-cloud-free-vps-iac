# Bucket Object Storage Always Free (10 Go Standard en compte payant, 50 000 requêtes/mois)
# pour les sauvegardes nocturnes de Hermes. ~2,5 Mo par nuit x 30 jours.

data "oci_objectstorage_namespace" "ns" {
  compartment_id = var.compartment_id
}

data "oci_identity_tenancy" "this" {
  tenancy_id = var.compartment_id
}

data "oci_identity_regions" "home" {
  filter {
    name   = "key"
    values = [data.oci_identity_tenancy.this.home_region_key]
  }
}

resource "oci_objectstorage_bucket" "hermes_backups" {
  compartment_id = var.compartment_id
  namespace      = data.oci_objectstorage_namespace.ns.namespace
  name           = var.backup_bucket_name
  storage_tier   = "Standard"
  access_type    = "NoPublicAccess"
  versioning     = "Disabled" # pas de copies cachées qui grossiraient en silence

  # Les sauvegardes ne doivent jamais disparaître avec un destroy
  lifecycle {
    prevent_destroy = true
  }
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
