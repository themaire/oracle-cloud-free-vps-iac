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
- **Deux couches Terraform à états séparés (depuis le 2026-12-19)** : racine = jetable (réseau, VM, dynamic group + politique d'accès au bucket) ; `persistent/` = durable (bucket `hermes-backups` avec `prevent_destroy`, règle de cycle de vie et sa politique de service, budget). `terraform destroy` à la racine ne touche jamais aux sauvegardes ni au budget. Migration faite par blocs `import`/`removed` (retirés ensuite), aucune ressource recréée. `persistent/terraform.tfvars` : compartment_id + budget_alert_email.
- `persistent/budget.tf` : budget `always-free-safety-net` de 1 €/mois sur la tenancy, alertes ACTUAL ≥ 1 % et FORECAST ≥ 100 % vers `budget_alert_email` (dans `persistent/terraform.tfvars`, non versionné). Créé le 2026-12-19.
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

## État actuel (2026-12-19)
- VM `vps-free` créée le 2026-12-19 à 17:31 (juste après le passage en Pay As You Go) en 1 OCPU / 6 Go, **agrandie à 2 OCPU / 12 Go le 2026-12-19 à 20:41** (modification sur place, redémarrage de 2 min). C'est la limite Always Free du compte : ne plus agrandir. IP publique : `terraform output -raw public_ip`.
- Déployée avec `ansible/deploy.sh` : Hermes Agent v1.0.7 installé (arm64 OK), service `hermes-gateway` actif (`hermes gateway run`), Telegram connecté en polling.
- Compte `ubuntu` verrouillé ; connexion : `ssh nico@$(terraform output -raw public_ip)` (clé `~/.ssh/id_ed25519`).
- Mot de passe du vault : `vault_pass.txt` à la racine (ignoré par git) → `ansible-playbook play_vps.yml --vault-password-file ../vault_pass.txt` depuis `ansible/`.
- Pièges rencontrés au premier déploiement : `-u ubuntu` ne prime pas sur `ansible_user` de l'inventaire (utiliser `-e ansible_user=ubuntu`) ; `fastfetch` absent d'Ubuntu 24.04 ; shell bash/zsh qui se contredisaient (corrigé, passage à vide = `changed=0`).
- Sauvegarde/restauration (testées le 2026-12-19) : `ansible/backup_hermes.yml` (`hermes backup` → `backups/*.zip` chiffré ansible-vault, 7 gardées, ~10 s) et `ansible/restore_hermes.yml` (`hermes import --force`, puis `.env` réécrit depuis le vault, ~16 s) ; `RESTORE=1 ./ansible/deploy.sh` pour une VM neuve. L'archive contient `.env` et `auth.json` : ne jamais la laisser en clair.
- Sauvegarde nocturne (en service depuis le 2026-12-19) : `persistent/storage.tf` (bucket `hermes-backups`, Standard, sans versioning, suppression après 30 jours ; dynamic group `vps-free-instance` + politique : la VM peut créer/lire/lister, PAS supprimer ni écraser — testé). Minuterie systemd `hermes-backup.timer` à 03:00 (+ jusqu'à 15 min), script `/usr/local/sbin/hermes-backup-to-bucket`, OCI CLI dans `/opt/oci-cli`. ~2,5 Mo par sauvegarde.
- Limite Always Free Object Storage en compte payant (doc Oracle) : 10 Go Standard (+10 Go IA, +10 Go Archive, interprétation prudente : 10 Go), 50 000 requêtes/mois.
- Chiffrement age : clé privée `~/.config/age/hermes-backups.key` sur le Mac (à garder aussi dans un gestionnaire de mots de passe : sans elle, les sauvegardes du bucket sont illisibles) ; clé publique dans `group_vars/vps/vps.yml`. Clé X25519 classique car l'`age` d'Ubuntu 24.04 (1.1.1) ne gère pas les clés post-quantiques.
- Restauration depuis le bucket : `-e vps_hermes_restore_from=bucket` (téléchargée par la VM, déchiffrée sur le Mac).
- Le script de relance est terminé ; `retry-apply.sh` reste utile pour recréer la VM.
- Supervision (`tasks/vps_health.yml`, en service depuis le 2026-12-19) : collecte root sans modèle toutes les 10 min → `/var/lib/vps-health/state.json` ; tâches Hermes `vps-health-alert` (toutes les 10 min, `--no-agent`, écrit seulement quand la liste des problèmes change) et `vps-health-daily` (8 h, `--no-agent`, le script appelle Ollama directement ; résumé brut si Ollama échoue). Les tâches planifiées de Hermes sont synchronisées par `ansible_cron_sync.py` (ne touche pas aux tâches créées à la main).
- **Piège coût** : une tâche `hermes cron` avec agent et sans `--model` utilise le modèle par défaut de `config.yaml`, pas celui choisi dans Telegram (`/model` ne vaut que pour la conversation). Le 2026-12-19, ce défaut était `anthropic/claude-sonnet-5.5` (payant) : le plafond OpenRouter a bloqué (HTTP 402). Depuis, le modèle par défaut est `nvidia/nemotron-3.5-lightning:free` (gratuit, 1M de contexte, outils), défini par `vault_hermes_model` dans le vault.
- Hermes refuse tout modèle d'agent sous 64 000 tokens de contexte : le modèle local ne peut pas remplacer le modèle de conversation (appel direct ou tâches annexes seulement ; `auxiliary.title_generation` est branché sur `ollama-local`).
- Ollama (`tasks/ollama.yml`) : 127.0.0.1:11434 uniquement (assertion + contrôle `ss`), modèle `gemma4:e4b-it-qat` (6,1 Go, dans `group_vars/vps/vps.yml`), `KEEP_ALIVE=-1`, flash attention, cache KV q8_0, `Nice=10`. Contexte 64K (`OLLAMA_CONTEXT_LENGTH=65536`, minimum de Hermes pour un modèle d'agent : à 8K, la Webapp échouait avec « request too large » sur un prompt Hermes de ~12 000 tokens) : 6,71 Go chargé, ~3,7 Go de RAM libre. Vitesse mesurée : lecture 32 tokens/s (≈ 6 min pour le premier message Hermes), écriture 4,6 tokens/s. Préchargement dans un service séparé `ollama-preload` (oneshot, RemainAfterExit) : fait dans `ExecStartPost`, il dépassait le délai de démarrage de systemd (90 s). Rapport quotidien : ~3 min 30, 8 lignes justes (`qwen2.5:1.5b` testé avant : trop mauvais, il inventait des valeurs). RAM avec Gemma chargé : ~4,3 Go encore disponibles.
- Appel direct du modèle local (`tasks/hermes_ollama.yml`, 2026-12-21, actif si Hermes + Ollama) : `~hermes/.hermes/scripts/ollama_demande.py "consigne" "message"` (message absent ou `-` = entrée standard ; code 1 + `ERREUR : …` sur stderr en cas d'échec ; `--conversation <nom>` garde l'historique dans `~hermes/.hermes/ollama_conversations/<nom>.json`, `--historique`, `--dernier` (réplique exacte, à réafficher plutôt que recopier), `--oublier`, `--conversations` ; skill : chemin complet, message par heredoc (l’agent a mangé les apostrophes en réécrivant `'\''` en `''`), terminal timeout 600 (au-delà, le terminal de Hermes passe en arrière-plan et ne rend que les 2 000 derniers caractères), réponse montrée via `--dernier` ; le garde-fou anti-serveur du terminal de Hermes (`tools/terminal_tool_guards.py`, motif `\bvite\s`) refuse un texte contenant le mot « vite » : relancer en `background=true` + `notify_on_complete=true` ; jamais d’essai dans une vraie conversation ; historique envoyé ≤ `vps_hermes_ollama_tool_history_chars`), skill `productivity/ollama-demande`, bloc « modèle local » dans SOUL.md (après le bloc langue). `think: false`, contexte laissé au serveur (pas de rechargement). Mesuré : même résumé Korben avec Gemma, 21 min 27 via l'agent (prompt système + outils à lire sur CPU) contre 1 min 29 en direct. La veille Korben qui l'utilise (`korben_veille.py`, tâche `veille-korben` à 7 h, `--no-agent`) est installée À LA MAIN, hors Ansible, comme la veille des sites.
- **Piège `hermes-agent`** : c'est l'ancien lanceur (« Legacy single-query runner ») ; il ne lit pas `config.yaml` (modèle vide → repli sur un modèle disparu d'OpenRouter, 404) et prend « run skill X » pour une question. Utiliser `hermes` (`hermes cron create --skill/--script`). Le 2026-12-21, l'agent (nemotron:free) s'y est perdu une heure et a changé `model.default` de toute l'instance (remis depuis).
- fail2ban : sur Ubuntu 24.04 le service est `ssh.service` ; le filtre par défaut (`sshd.service`) ne voyait AUCUNE tentative avant la correction du 2026-12-19 (`journalmatch` dans `jail.d/sshd.local`). Un robot a tenté 77 fois `root` dans les 3 premières heures.
- `/etc/hosts` : cloud-init (`manage_etc_hosts: localhost`) réécrit la ligne `127.0.1.1` à chaque démarrage ; la tâche du rôle utilise le même format (tabulation) pour éviter le doublon. Après le redémarrage du 2026-12-19, `/etc/default/locale` a aussi été repassé en `changed` : cause pas encore trouvée (cloud-init `locale` n'a pas tourné), à surveiller au prochain redémarrage.
- WireGuard (`tasks/wireguard.yml`, en service depuis le 2026-12-19) : le VPS est client du serveur WireGuard de la Freebox (IP full-stack fixe, port dans le vault), adresse tunnel 192.168.27.69, `AllowedIPs` = 192.168.0.0/24 + 192.168.27.64/27 (jamais 0.0.0.0/0 : assertion). Pare-feu `/usr/local/sbin/wg-guard` (chaînes WG-IN/WG-OUT + DOCKER-USER) : entrée par le tunnel vers 22 et 9120 seulement, sortie vers `vault_wireguard_whitelist` seulement (`agent_vps: true/false` = accès du compte hermes). Testé : nico et hermes → hôte autorisé:22 OK, autres ports / Freebox / Docker refusés, Internet toujours direct.
- Piège vault : `ansible-vault edit` n'écrit qu'à la fermeture de l'éditeur ; ne pas modifier le vault (même par script) pendant que Nico l'a ouvert, sa sauvegarde écrase.
- Webapp Hermes (`tasks/hermes_webapp.yml`, en service depuis le 2026-12-20) : `webapp.host` = 192.168.27.69 (tunnel), port 9120, interface construite par `hermes webapp --build-only` (~3 min sur ARM). Mot de passe défini par Nico lui-même (`hermes webapp password`, empreinte dans `dashboard.basic_auth`) ; sans lui, Hermes refuse de lier une adresse non locale et Ansible affiche « EN ATTENTE ». La passerelle démarre après `wg-quick@wg0` (drop-in). Testé : 302 vers la connexion depuis le Mac, API 401 sans identifiants, injoignable par l'IP publique.
- Machines de la maison (compte dédié de l'agent, montages, décisions en attente) : dans `CLAUDE.local.md`, non versionné. Ce que l'agent doit en savoir : `ansible/group_vars/vps/home.yml` (`vps_home_notes`, ignoré par git, modèle `group_vars/home.yml.example`), ajouté à la skill mon-vps.
- Langue (2026-12-20) : Hermes n'a pas de réglage global de langue de réponse ; bloc géré par Ansible (`blockinfile`, marqueurs HTML) en tête de `~hermes/.hermes/SOUL.md` (« Réponds toujours en français… », `vps_hermes_language_instruction`), le reste de SOUL.md (personnalité) intact. `stt.language` passé de `en` à `fr` (messages vocaux). SOUL.md n'est lu qu'au début d'une session : une conversation déjà ouverte garde l'ancien prompt.
- Surveillance du tunnel (2026-12-20) : le collecteur (root) ajoute `wireguard` à state.json (âge du dernier échange avec la Freebox, volumes, AllowedIPs ; ni clé ni endpoint), problème si pas d'échange depuis plus de `vps_health_wg_handshake_max_s` (300 s). Raison : `wg show` exige root (CAP_NET_ADMIN), l'agent hermes (sans sudo) lit ce résumé à la place. Gemma testé en agent dans la Webapp : retombe en anglais et s'obstine sur une commande refusée ; décision de Nico : Ollama pour les tâches simples de fond, nemotron:free par défaut.
- Alias SSH de l'agent (2026-12-20) : `wireguard.yml` écrit `~hermes/.ssh/config` (bloc géré, un `Host` par entrée `agent_vps: true` de la liste blanche, compte `vps_wireguard_agent_ssh_user` = hermes-vps sauf `ssh_user:` dans l'entrée, `BatchMode yes` = jamais d'invite de mot de passe) et un bloc « machines de la maison » dans SOUL.md (« utilise `ssh <alias>`, n'essaie jamais d'autre compte »). Testé le 2026-12-20.
- Mémoire de l'agent : `~hermes/.hermes/memories/MEMORY.md` (environnement, 2 200 caractères max) et `USER.md` (l'utilisateur, 1 375 max), injectés en entier à chaque session, entrées séparées par `\n§\n`. Le README (~14 000 caractères) n'y tient pas : l'agent l'avait compressé de travers dans USER.md. Réécrites à la main le 2026-12-21 (copies `*.avant-20261221`), PAS gérées par Ansible (l'agent les fait évoluer). Le détail est dans la skill `mon-vps` (`~hermes/.hermes/skills/devops/mon-vps/SKILL.md`, template `mon-vps-SKILL.md.j2` : partie agent générée depuis les variables + README du dépôt), réécrite à chaque déploiement. Testé : l'agent répond juste.
- Sauvegarde du poste (2026-12-21) : `./sauvegarde-poste.sh` (racine) archive les fichiers ignorés par git, chiffre avec `vps_backup_age_recipient`, relit l'archive, copie vers `poste_backup_destinations` de `ansible/group_vars/vps/home.yml` (lu avec le Python d'Ansible, qui a PyYAML ; `HOME_VARS=` pour tester un autre fichier). Destination distante = alias SSH, envoi par `ssh alias 'cat > …'` (vieux DSM), taille comparée. Testé : destinations injoignables ignorées, rotation, archive du NAS déchiffrée (9 fichiers). Piège bash : `IFS=$'\t' read` fusionne les tabulations vides → séparateur `|`.
