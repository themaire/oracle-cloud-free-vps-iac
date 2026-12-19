# Couche persistante

Ce qui doit survivre à un `terraform destroy` de la couche principale (réseau + VM, jetables) :

- le bucket `hermes-backups` (sauvegardes nocturnes chiffrées de Hermes) et sa règle de suppression à 30 jours ;
- l'autorisation donnée au service Object Storage d'appliquer cette règle ;
- le budget de 1 €/mois et ses alertes.

État Terraform séparé. Le bucket est protégé par `prevent_destroy` : Terraform refuse de le détruire.

```bash
cd persistent
cp ../terraform.tfvars.example terraform.tfvars   # compartment_id, budget_alert_email
terraform init && terraform apply
```

À appliquer **avant** la couche principale, qui donne à la VM l'accès à ce bucket par son nom.
