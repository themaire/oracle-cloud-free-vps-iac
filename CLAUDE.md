# iac_oracle_free

VPS gratuit (Always Free) sur Oracle Cloud, géré avec Terraform.

## Règle n°1 : zéro euro
Nico ne veut rien payer pour le moment : le compte sert à se faire la main, tout doit rester dans les limites **Always Free**.
- Avant de créer ou d'agrandir une ressource (VM, disque, IP réservée, base de données, load balancer…), vérifier qu'elle est « Always Free-eligible » et que le total du compte reste dans les limites gratuites. En cas de doute, ne pas créer et demander.
- Ne jamais se fier aux limites du compte (`oci_limits`) comme preuve de gratuité : en Pay As You Go, elles dépassent la partie gratuite.
- Toute option payante (taille supérieure, services hors Always Free) se propose seulement en la signalant comme payante, avec une estimation du coût, et ne se crée qu'avec l'accord explicite de Nico.
- Le budget `always-free-safety-net` (1 €/mois, `budget.tf`) doit rester en place.

## Compte et accès
- Région d'origine : `eu-paris-1` (une seule zone de disponibilité : `EU-PARIS-1-AD-1`).
- Authentification : clé API dans `~/.oci/config` (profil `DEFAULT`), clé privée `~/.oci/oci_api_key.pem`.
- Provider : `oracle/oci` ; ressources créées dans le compartiment racine (tenancy), OCID dans `terraform.tfvars` (non versionné).

## Limites réelles du compte (vérifiées le 2026-12-17)
- Ampere A1 : **2 OCPU / 12 Go** maximum (pas 4 / 24 comme les règles Free Tier habituelles). Dépasser donne `400-LimitExceeded`.
- Stockage bloc Always Free : 200 Go au total (boot volume actuel : 50 Go).
- `500-InternalError, Out of host capacity` = pas de stock A1 à Paris : relancer avec `./retry-apply.sh [tentatives] [pause_s]`.
- Compte passé en **Pay As You Go** le 2026-12-19 (carte bancaire enregistrée) : les ressources Always Free restent gratuites, tout dépassement est facturé. Plus de récupération des VM inactives (règle réservée aux comptes gratuits).
- Les limites du compte peuvent augmenter après le passage : elles ne sont PAS la limite gratuite. Rester à 2 OCPU / 12 Go max et 200 Go de stockage au total.

## Infrastructure
- `network.tf` : VCN 10.0.0.0/16, sous-réseau public 10.0.1.0/24, Internet Gateway, security list (SSH 22 + ICMP 3/4 seulement).
- `compute.tf` : VM `vps-free`, `VM.Standard.A1.Flex`, Ubuntu 24.04 aarch64, clé SSH `~/.ssh/id_ed25519.pub`, utilisateur `ubuntu`.
- `budget.tf` : budget `always-free-safety-net` de 1 €/mois sur la tenancy, alertes ACTUAL ≥ 1 % et FORECAST ≥ 100 % vers `budget_alert_email` (dans `terraform.tfvars`, non versionné). Créé le 2026-12-19.
- Ne jamais passer `ocpus` / `memory_gb` au-delà des limites ci-dessus sans vérifier d'abord la limite du compte.

## Usage prévu de la VM
Le but est d'y faire tourner un agent IA. Deux pistes envisagées :

1. **Hermes Agent (Nous Research)**, branché sur un modèle distant via API (OpenRouter, Nous Portal, Anthropic…).
   **C'est l'option recommandée.** L'agent lui-même est léger : 2 OCPU et 12 Go suffisent largement pour lui, ses outils, Docker et un accès via Telegram ou Discord.
   - Le coût est celui de l'API, pas celui de la VM.
   - Points d'attention :
     - mettre les clés API dans un fichier `.env` avec les droits `chmod 600`, jamais dans Terraform ;
     - ne pas exposer de port public (passer par un tunnel ou par SSH) ;
     - limiter ce que l'agent a le droit d'exécuter.
2. **Ollama en mode tout CPU (ARM, sans GPU).** À réserver aux petits modèles quantifiés.
   - Modèles de 1 à 4 milliards de paramètres (Q4) : utilisables, quelques tokens par seconde à une dizaine.
   - Modèles de 7 à 8 milliards de paramètres (Q4) : environ 2 à 5 tokens/s, lent. Un contexte long devient pénible.
   - Avec 12 Go de RAM, on est plafonné vers 8 milliards de paramètres en Q4 (avec de la marge pour le système).
   - La qualité de ces petits modèles est insuffisante pour un agent fiable qui doit appeler des outils.
3. **Mix possible :** Hermes Agent sur un modèle distant, et Ollama local pour des tâches simples ou privées (résumés, classement, embeddings).

## Ansible (dossier `ansible/`)
- Rôle `roles/vps_configurator` : adapté du rôle Pi de Nico
  ([ansible-role-raspberry_pi_configurator](https://github.com/themaire/ansible-role-raspberry_pi_configurator),
  playbook [raspberry_pi_configurator](https://github.com/themaire/raspberry_pi_configurator)).
  Il reprend le même système de catégories (`intro` / `mandatory` / `optional` / `experimental`), avec `users_admin` et un vault.
  Les variables sont préfixées `vps_`.
- Retiré (spécifique au Raspberry Pi) : log2ram, gpu_mem, HDMI, ventilateurs, eeprom, dphys-swapfile, samba, clavier.
- Ajouté pour le VPS :
  - SSH par clé uniquement (fichier drop-in dans `sshd_config.d`) ;
  - fichier de swap de 2 Go, avec zswap devant ;
  - mises à jour de sécurité automatiques (`unattended-upgrades`) ;
  - fail2ban ;
  - Docker installé depuis le dépôt Ubuntu ;
  - `hermes_agent.yml`.
- Pas de ufw : les images Oracle ont leurs propres règles iptables. Le pare-feu, ce sont la security list Terraform et ces règles iptables.
- Hermes Agent :
  - installé dans le compte `hermes` (sans sudo), via `install.sh --non-interactive` ;
  - secrets dans le vault (`vault_hermes_env`), qui génèrent `~hermes/.hermes/.env` ;
  - passerelle de messagerie lancée par le service systemd `hermes-gateway`.
- L'inventaire lit l'IP avec `terraform output -raw public_ip`.
- Procédure complète : `ansible/deploy.sh`. Elle relance la création de la VM, attend que SSH réponde, puis lance le playbook. Le premier passage se fait en `ubuntu`, les suivants en `nico`.
- Vault : `ansible/group_vars/vps/vault.yml` (exclu de git), à créer depuis `group_vars/vault.yml.example`.

## Relance de la création de la VM (relancée le 2026-12-19 17:11 après passage en Pay As You Go)
- Processus indépendant de Claude Code (nohup + caffeinate -i, le Mac ne se met pas en veille) : `retry-apply.sh 288 300`, une tentative toutes les 5 min pendant 24 h, journal dans `retry.log` (non versionné).
- Taille demandée depuis le 2026-12-17 ~23:58 : 1 OCPU / 6 Go (plus facile à obtenir) ; remonter à 2 / 12 dans `terraform.tfvars` une fois la VM créée si la capacité le permet.
- À la fin, notification macOS « Oracle VPS » : VM créée (avec l'IP), pas de capacité, ou erreur.
- Suivre : `tail -f retry.log` ; voir s'il tourne : `pgrep -fl retry-apply` ; l'arrêter : `pkill -f retry-apply.sh`.
- Une fois la VM créée : `./ansible/deploy.sh` (le vault `ansible/group_vars/vps/vault.yml` est prêt et chiffré).
