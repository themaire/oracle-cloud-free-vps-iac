terraform {
  required_version = ">= 1.5"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6.0"
    }
  }
}

# Lit les identifiants dans ~/.oci/config (profil DEFAULT)
provider "oci" {
  config_file_profile = "DEFAULT"
}
