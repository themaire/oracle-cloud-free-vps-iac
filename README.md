# VPS Oracle Cloud Always Free — Terraform + Ansible + Hermes Agent

[![lint](../../actions/workflows/lint.yml/badge.svg)](../../actions/workflows/lint.yml)

Ce projet crée un VPS ARM **gratuit** sur Oracle Cloud avec **Terraform**. Il le configure ensuite avec **Ansible** et y déploie un agent IA, [Hermes Agent](https://github.com/NousResearch/hermes-agent) (Nous Research), qu'on pilote depuis Telegram. Un modèle de langage **local** (Ollama, Gemma 4) tourne à côté, sur le processeur ARM, pour les tâches de fond qui ne doivent rien coûter.

Une seule commande va du compte cloud vide à l'agent en service. Elle reste dans les limites gratuites d'Oracle et peut être relancée sans risque.

```mermaid
flowchart LR
    dev["Poste admin<br/>(Terraform, Ansible)<br/>🔑 clé privée age"] -- "terraform apply" --> oci
    dev -- "ansible-playbook (SSH)" --> vm
    subgraph oci["Oracle Cloud · eu-paris-1 (Always Free)"]
        subgraph vcn["VCN 10.0.0.0/16"]
            subgraph sn["Sous-réseau public 10.0.1.0/24 · security list : SSH seul"]
                vm["VM.Standard.A1.Flex · 2 OCPU / 12 Go<br/>Ampere ARM · Ubuntu 24.04<br/>Hermes Agent<br/>Ollama (127.0.0.1 seulement)"]
            end
        end
        igw["Internet Gateway"]
        bucket[("Object Storage<br/>hermes-backups<br/>suppression à 30 j")]
        budget["Budget 1 €/mois<br/>alertes email"]
    end
    vm --- igw
    vm -- "API LLM (sortant)" --> llm["OpenRouter"]
    vm -- "long polling (sortant)<br/>rapport de santé, alertes" --> tg["Telegram"]
    vm -- "chaque nuit 3 h · chiffré age<br/>instance principal : créer/lire seulement" --> bucket
    vm <-- "WireGuard (UDP sortant)<br/>liste blanche" --> home["Maison<br/>Freebox · Raspberry Pi"]
    bucket -. "restauration<br/>(déchiffrée sur le poste)" .-> dev
```

Aucun port n'est ouvert pour l'agent : Hermes contacte lui-même Telegram et le fournisseur de modèle, et Ollama n'écoute que sur `127.0.0.1`. Seul SSH entre sur la VM depuis Internet. La VM ouvre elle-même un tunnel WireGuard vers la Freebox de la maison : depuis chez soi, on joint SSH et l'interface web de Hermes par le tunnel, et la VM ne voit de la maison que les machines d'une liste blanche. Chaque nuit, la VM dépose une sauvegarde chiffrée de l'agent dans un bucket qu'elle ne peut ni relire en clair, ni vider.

## Ce que montre le projet

| Domaine | Mise en œuvre |
|---|---|
| **Infrastructure as Code** | Terraform, provider `oracle/oci` : VCN, sous-réseau, passerelle Internet, routage, security list, instance *flex*. Image Ubuntu trouvée automatiquement (data source), versions des providers figées (`.terraform.lock.hcl`). |
| **Contraintes réelles du cloud** | Limites du compte lues par l'API (`oci_limits`), différentes des limites gratuites annoncées. Gestion de l'erreur `Out of host capacity` par un script de relance (`retry-apply.sh`). |
| **Infra jetable / données durables** | Deux couches Terraform à états séparés : `terraform destroy` supprime réseau et VM, jamais le bucket des sauvegardes ni le budget (`persistent/`, bucket protégé par `prevent_destroy`). Migration de l'état existant par blocs `import` / `removed` sans aucune recréation. |
| **Maîtrise des coûts (FinOps)** | Budget Oracle de 1 €/mois géré en Terraform (`budget.tf`), avec deux alertes email : dépense réelle dès le premier centime, et dépassement prévu sur le mois. Filet de sécurité d'un compte « Pay As You Go » qui doit rester à 0 €. |
| **Gestion de configuration** | Rôle Ansible `vps_configurator` organisé en catégories de tâches activables (`mandatory` / `optional` / `experimental`). Il vient de mon rôle [raspberry_pi_configurator](https://github.com/themaire/ansible-role-raspberry_pi_configurator), adapté à un serveur cloud. |
| **Sécurité** | Connexion SSH par clé uniquement, root interdit, compte par défaut `ubuntu` verrouillé, fail2ban, mises à jour de sécurité automatiques, `sudoers.d` validé par `visudo`. L'agent tourne dans un compte sans sudo, sous un service systemd durci. Secrets stockés dans Ansible Vault. |
| **Système Linux** | Fichier de swap avec **zswap** (compression en RAM), locale et fuseau horaire, zsh avec oh-my-zsh et fzf, Docker installé depuis le dépôt officiel (format deb822, clé signée). |
| **Supervision** | Collecte de l'état de la VM sans IA (script Python lancé par une minuterie systemd toutes les 10 min) : disque, mémoire, swap/zswap, services, sauvegarde de la nuit, fail2ban, mises à jour, redémarrage en attente. Alerte Telegram **seulement quand la liste des problèmes change** (aucun appel de modèle), puis rapport quotidien rédigé par le modèle local : 0 € d'API. Elle a trouvé dès son premier passage une vraie panne : fail2ban ne voyait aucune tentative SSH (nom du service différent sur Ubuntu 24.04), corrigé. |
| **IA locale sur CPU ARM** | Ollama installé par le rôle, limité à `127.0.0.1` (vérifié par une assertion et par `ss` au déploiement). Gemma 4 *e4b* QAT (Q4_0, profite des optimisations ARM de llama.cpp), gardé en RAM et préchargé au démarrage, flash attention, cache de contexte en q8_0, priorité basse (`Nice`) pour ne pas gêner l'agent. Branché sur Hermes comme fournisseur secondaire, et appelable en direct par l'agent (`~/.hermes/scripts/ollama_demande.py "consigne" "message"`, skill `ollama-demande`) : sans la surcouche de l'agent, un résumé prend 1 min 30 au lieu de 21 min. |
| **Réseau privé (VPN)** | Tunnel WireGuard du VPS vers le serveur WireGuard de la Freebox, sans port ouvert chez Oracle (le VPS appelle). Tunnel limité au réseau de la maison (une assertion refuse `0.0.0.0/0`), pare-feu en liste blanche posé et retiré avec l'interface (`PostUp`/`PreDown`) : entrée seulement vers SSH et la Webapp, sortie seulement vers les hôtes du vault, conteneurs Docker exclus (`DOCKER-USER`), accès de l'agent IA réglable hôte par hôte. Testé compte par compte. |
| **Sauvegarde / PRA** | Sauvegarde **nocturne automatique** (minuterie systemd) vers un bucket Object Storage Always Free, chiffrée avec **age** vers une clé publique : la VM ne peut ni relire, ni supprimer, ni écraser ses sauvegardes (*instance principal* + politique IAM au moindre privilège, testées). Suppression après 30 jours par règle de cycle de vie. Sauvegarde manuelle chiffrée (ansible-vault) sur le poste, restauration depuis le poste ou le bucket vérifiée par empreintes ; `RESTORE=1 deploy.sh` reconstruit une VM neuve avec la mémoire de l'agent. |
| **Qualité** | Tâches qui ne changent rien quand elles sont relancées, `ansible-lint` au niveau *production*, `terraform fmt/validate`, `shellcheck`, le tout vérifié en CI par GitHub Actions. |

## Arborescence

```
.
├── versions.tf · variables.tf · network.tf · compute.tf · storage.tf · outputs.tf   # couche jetable : réseau, VM, accès au bucket
├── persistent/                     # couche durable (état séparé) : bucket + cycle de vie, budget
├── terraform.tfvars.example
├── retry-apply.sh                  # relance apply tant que la capacité A1 manque
├── ansible/
│   ├── deploy.sh                   # procédure complète : VM -> SSH -> playbook
│   ├── play_vps.yml · backup_hermes.yml · restore_hermes.yml
│   ├── inventory.yml · ansible.cfg · requirements.yml
│   ├── group_vars/vps/vps.yml      # (+ vault.yml chiffré, non versionné)
│   ├── roles/vps_configurator/tasks/vps_health.yml · ollama.yml · hermes_ollama.yml   # supervision, IA locale
│   ├── group_vars/vault.yml.example
│   └── roles/vps_configurator/     # defaults, tasks, handlers, templates, files
└── .github/workflows/lint.yml
```

## Utilisation

**Prérequis** : un compte Oracle Cloud (Free Tier), Terraform 1.5 ou plus, Ansible 2.19 ou plus, une clé SSH ed25519.

1. **Accès API Oracle** : créer une clé API dans la console (*My profile → API keys*) et la déclarer dans `~/.oci/config`, profil `DEFAULT`.
2. **Variables Terraform et couche persistante** (une seule fois) :
   ```bash
   cp terraform.tfvars.example terraform.tfvars              # OCID du compte, taille de la VM
   cp terraform.tfvars.example persistent/terraform.tfvars   # OCID du compte, email des alertes
   (cd persistent && terraform init && terraform apply)       # bucket de sauvegardes + budget
   terraform init
   ```
3. **Secrets** :
   ```bash
   cd ansible
   cp group_vars/vault.yml.example group_vars/vps/vault.yml
   ansible-vault encrypt group_vars/vps/vault.yml
   cp ~/.ssh/id_ed25519.pub files/nico.key.pub     # files/<admin>.key.pub
   ```
   **Ton setup** (facultatif) : un seul fichier de variables à part, **ignoré par git** et non chiffré, puisqu'il n'y a rien de secret dedans. Il décrit ce que l'agent doit savoir de chez toi (machines, partages, ce qui lui est interdit), qu'Ansible ajoute à la skill `mon-vps` de l'agent, et les destinations de la sauvegarde du poste :
   ```bash
   cp group_vars/home.yml.example group_vars/vps/home.yml   # puis décrire sa maison
   ```
   Où va quoi : **le code** (rôle, templates) est générique et versionné ; **les secrets** (clés API, clés WireGuard, liste blanche) dans le vault chiffré ; **la description de son setup** dans `home.yml`. Les deux derniers ne quittent jamais le poste : Ansible ne les assemble que sur la VM, au déploiement.
4. **Déploiement** :
   ```bash
   VAULT_PASS_FILE=vault_pass.txt ./ansible/deploy.sh
   ```
   Le script crée la VM (en réessayant si Oracle manque de capacité) et attend qu'elle réponde en SSH. Sur une VM neuve, il fait un premier passage en `ubuntu`, puis un second en `nico`, qui verrouille le compte `ubuntu`. Sur une VM existante, Terraform ne change rien et le playbook passe directement en `nico`.

   Paramètres (variables d'environnement, toutes facultatives) :

   | Variable | Effet | Par défaut |
   |---|---|---|
   | `VAULT_PASS_FILE` | fichier du mot de passe du vault | demandé au clavier |
   | `RESTORE=1` | restaure ensuite la dernière sauvegarde de Hermes (VM neuve) | `0` |
   | `TRIES` | tentatives si Oracle manque de capacité A1 | `24` |
   | `PAUSE` | secondes entre deux tentatives | `300` |

   Pour ne relancer que la configuration (sans Terraform), avec le détail des changements :
   ```bash
   cd ansible
   ansible-playbook play_vps.yml --vault-password-file ../vault_pass.txt --check --diff   # simulation : ce qui changerait, sans rien modifier
   ansible-playbook play_vps.yml --vault-password-file ../vault_pass.txt --diff          # pour de vrai, fichiers modifiés affichés
   ```
   Ajouter `-v` pour plus de détails. Sur une VM à jour, le résultat attendu est `changed=0`. En simulation, quelques téléchargements apparaissent « changed » : Ansible ne peut pas comparer un fichier sans le télécharger.

**Sauvegarde du poste d'administration** : ce que git ignore volontairement (vault et son mot de passe, `tfvars`, états Terraform, `home.yml`, sauvegardes Hermes) n'existe que sur le poste. `./sauvegarde-poste.sh` l'archive, la chiffre avec la clé publique age des sauvegardes de la VM, vérifie qu'elle se déchiffre, puis la copie dans chaque destination de `poste_backup_destinations` (dans `home.yml`) : dossier local ou machine distante par un alias SSH (`cat` par ssh, compatible avec un vieux NAS sans SFTP, taille comparée après copie). Chaque destination est testée d'abord : un NAS éteint est ignoré, les autres reçoivent l'archive ; 10 gardées par destination. La clé privée age n'est jamais dans l'archive (gestionnaire de mots de passe).

```bash
./sauvegarde-poste.sh
```

**Sauvegarde et restauration de Hermes** (la VM est jetable, la mémoire de l'agent ne l'est pas) :
```bash
cd ansible
ansible-playbook backup_hermes.yml  --vault-password-file ../vault_pass.txt   # -> backups/*.zip chiffré (ansible-vault)
ansible-playbook restore_hermes.yml --vault-password-file ../vault_pass.txt   # dernière sauvegarde, ou -e vps_hermes_restore_file=...
RESTORE=1 ./ansible/deploy.sh                                                  # VM neuve + mémoire restaurée
ansible-playbook restore_hermes.yml --vault-password-file ../vault_pass.txt -e vps_hermes_restore_from=bucket  # dernière sauvegarde nocturne
```

Chaque nuit vers 3 h, la VM sauvegarde elle-même Hermes dans le bucket `hermes-backups` (`storage.tf`), chiffré avec la clé publique age ; seule la clé privée, restée sur le poste, peut déchiffrer.
La sauvegarde utilise `hermes backup` / `hermes import` (config, identité, mémoire, compétences, sessions), est chiffrée sur le poste car elle contient les clés API et l'historique, et les 7 dernières sont conservées. Testée : une modification de `SOUL.md` est bien annulée par la restauration (empreinte MD5 identique à l'origine).

**Cycle « infra jetable »** : les sauvegardes et le budget sont dans `persistent/`, qu'un `destroy` de la couche principale ne touche pas.
```bash
terraform destroy                 # VM + réseau supprimés ; bucket, sauvegardes et budget intacts
RESTORE=1 ./ansible/deploy.sh     # nouvelle VM, Hermes restauré avec sa mémoire
```

**Supervision et IA locale** (activées dans `inventory.yml` par `vps_health_enabled` et `vps_ollama_enabled`) :
- `/var/lib/vps-health/state.json` : l'état collecté toutes les 10 min (`systemctl list-timers vps-health.timer`) ;
- tâches planifiées de Hermes : `sudo -iu hermes hermes cron list` (`vps-health-daily` à 8 h, `vps-health-alert` toutes les 10 min, toutes deux en mode `--no-agent`) ;
- modèle local : `OLLAMA_HOST=127.0.0.1:11434 ollama ps`.
- L'agent connaît son propre setup : Ansible installe une skill Hermes `mon-vps` (ce README + ce que l'agent a le droit de faire, générés à chaque déploiement). Sa mémoire (deux fichiers de 2 200 et 1 375 caractères, lus à chaque session) ne garde que l'essentiel et renvoie vers la skill, lue seulement quand le sujet l'exige. Sur les machines de la maison, il passe par des alias SSH (`ssh piserve`) au compte dédié, sans jamais deviner de compte.
- Webapp Hermes (`vps_hermes_webapp_enabled`) : servie par la passerelle sur l'adresse du VPS **dans le tunnel** (`http://<adresse-tunnel>:9120`, depuis la maison seulement). Hermes refuse cette adresse tant qu'aucun mot de passe n'existe : le définir une fois avec `ssh -t <admin>@<vps> sudo -iu hermes hermes webapp password` (seule son empreinte est stockée). Hermes exige 64 000 tokens de contexte pour faire tourner son agent : le modèle local ne remplace pas le modèle de l'agent : il sert en appel direct (voir ci-dessous) et aux tâches annexes.

Le playbook se relance sans risque pour appliquer une modification. Pour mettre Hermes à jour : `ansible-playbook play_vps.yml -e vps_hermes_update=true`.

## Le modèle local en direct (et il a de la conversation)

Sur un processeur ARM sans carte graphique, faire travailler le modèle local **à travers
l'agent** est un piège : l'agent lui fait d'abord lire son prompt système et la liste de
ses outils, des dizaines de milliers de tokens. Mesuré pour le même résumé de 6 articles
avec Gemma 4 : **21 min 27 via l'agent, 1 min 29 en appel direct.**

Ansible installe donc un petit outil que l'agent (et tout script) peut appeler :

```bash
# question unique : une consigne, un texte
ollama_demande.py "Résume en 3 points, en français." "$(cat article.txt)"

# conversation suivie : le script garde l'historique entre deux appels
ollama_demande.py --conversation louis "Parle comme Louis XIV." "Cher roi, ce soir grand banquet…"
ollama_demande.py --conversation louis "Je viens de l'an 2026, du tur-fu comme disent les jeunes."
ollama_demande.py --conversation louis --historique     # relire la scène
```

Exemple réel (extrait), au deuxième tour d'une conversation où un visiteur avait formulé
une demande de banquet un peu trop familière :

> *(Le Roi, qui était en train de contempler un point invisible dans le lointain, tourne
> lentement son regard vers vous. Un léger sourire, à la fois amusé et souverain, étire ses
> lèvres.)*
>
> **Le futur ?** *Ah !* Quel récit fascinant ! Vous venez d'un temps où les mots se sont
> déchaînés en une telle cascade de jargon... *« Tur-fu »*... Ces termes sont étranges, mon
> ami. Ils manquent de la noblesse du français que nous chérissons ici, sous le règne de la
> Lumière. […] Montrez-moi donc la noblesse de votre cœur, même si votre époque est étrange.
> Je vous observe.

2 min 16 sur le VPS gratuit, 0 € d'API, et rien n'a quitté la machine. Le roi se souvient du
premier échange parce que c'est le **script** qui garde l'historique, pas l'agent : quand
l'agent (un modèle gratuit) devait le faire lui-même, il a fini par écrire la réplique du
roi à sa place. D'où la règle donnée à l'agent dans la skill `ollama-demande` et dans
`SOUL.md` : il transmet les messages mot pour mot, il ne joue jamais le personnage.

Le même outil rédige le résumé matinal d'une veille de site (flux RSS des dernières 24 h →
résumé par thème → Telegram), en tâche planifiée sans agent.

## Bon à savoir sur l'offre Always Free

- **Les limites d'un compte peuvent être plus basses que celles annoncées.** Oracle annonce 4 cœurs et 24 Go de RAM sur Ampere A1, mais certains comptes sont limités plus bas. Sur celui-ci : 2 cœurs et 12 Go. Dépasser sa limite donne l'erreur `400-LimitExceeded`.
- **Les machines A1 sont souvent en rupture de stock.** Oracle répond alors `500-InternalError, Out of host capacity` : c'est temporaire, il suffit de relancer plus tard.
- **Oracle peut récupérer une VM gratuite inactive.** Il le fait quand le processeur, le réseau et la mémoire restent très peu utilisés pendant 7 jours (sur un compte gratuit ; plus le cas après un passage en *Pay As You Go*).
- **Agrandir une VM *flex* se fait sur place** : `ocpus` et `memory_gb` modifiés, `terraform apply` redémarre la VM en 2 minutes sans la recréer (disque et données conservés).

## Statut

- [x] Réseau Oracle Cloud créé par Terraform
- [x] Budget et alertes de coût en place
- [x] Rôle et playbook Ansible validés (lint, syntaxe)
- [x] VM A1 créée (1 OCPU / 6 Go, Ubuntu 24.04 arm64), puis agrandie à 2 OCPU / 12 Go (limite Always Free du compte)
- [x] Premier déploiement de Hermes Agent : passerelle Telegram connectée
- [x] Playbook idempotent vérifié : second passage complet à `changed=0`
- [x] Sauvegarde / restauration de Hermes testées
- [x] Sauvegarde automatique nocturne vers Object Storage (Always Free), restauration testée
- [x] Supervision et rapport de santé quotidien sur Telegram, alertes sans appel de modèle
- [x] Ollama local (Gemma 4 e4b) : rapport quotidien rédigé sur la VM, 0 € d'API
- [x] Tunnel WireGuard vers la Freebox, pare-feu en liste blanche testé

## Licence

MIT — Nicolas ELIE
