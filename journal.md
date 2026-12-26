# Journal du projet

Ce qui a été fait, jour par jour, et pourquoi. Reconstruit à partir de l'historique git
(29 commits du 17 au 21 décembre 2026) et des sessions de travail. Le détail technique est
dans le [README](README.md) ; ce journal raconte le chemin.

---

## 17 décembre : les fondations

- **Le projet naît** : Terraform crée un VPS ARM gratuit chez Oracle Cloud (région Paris), un
  rôle Ansible le configure, Hermes Agent (Nous Research) doit y tourner. Le rôle est adapté du
  rôle Raspberry Pi déjà écrit pour la maison (même système de catégories, même vault).
- **CI GitHub** : un lint automatique (Terraform, Ansible, shell) à chaque push.
- **`retry-apply.sh`** : Oracle manque souvent de machines ARM à Paris (« Out of host
  capacity ») ; le script relance `terraform apply` jusqu'à obtenir la VM, et résiste aussi aux
  coupures réseau et aux limitations d'appels.
- **Découverte** : le compte gratuit est limité à 2 OCPU / 12 Go (et pas 4 / 24 comme annoncé
  partout).

## 19 décembre : le grand jour

- **Règle n°1, zéro euro.** Le compte passe en *Pay As You Go* (carte enregistrée, pour avoir
  des machines plus facilement). Contrepartie : tout dépassement serait facturé. D'où un
  **budget de 1 €/mois** avec alertes par email, et la règle écrite noir sur blanc : rien de
  payant sans accord.
- **Premier déploiement réel** : la VM `vps-free` est créée, Hermes répond sur Telegram.
  Une seule commande (`deploy.sh`) va du compte vide à l'agent en service, en ~10 minutes.
- **Sauvegarde de Hermes** : manuelle d'abord (chiffrée, sur le poste), puis **nocturne
  automatique** vers un bucket Object Storage gratuit, chiffrée avec **age**. La VM peut
  déposer, mais ni relire en clair ni supprimer ses sauvegardes. Restauration testée.
- **Deux couches Terraform** : une jetable (réseau, VM) et une persistante (bucket, budget).
  Un `terraform destroy` ne touche plus jamais aux sauvegardes.
- **Supervision** : un collecteur en Python relève l'état du serveur toutes les 10 min ;
  alerte Telegram seulement quand un problème apparaît ou disparaît, et rapport quotidien à 8 h.
  Dès son premier passage, elle trouve une vraie panne : **fail2ban ne voyait aucune attaque**
  (nom de service différent sur Ubuntu 24.04). Corrigé : un robot avait déjà tenté 77 fois
  `root` en 3 heures.
- **IA locale** : Ollama avec **Gemma 4** sur le processeur ARM, n'écoute que sur la machine
  elle-même. Lent (~4,6 mots/s), mais gratuit : il rédige le rapport quotidien.
- **Piège du coût évité** : une tâche planifiée utilisait le modèle payant par défaut ; bloquée
  par le plafond de dépenses. Depuis, le modèle par défaut est **gratuit**.
- **VM agrandie** à 2 OCPU / 12 Go (le maximum gratuit), sur place, en 2 minutes.
- **Tunnel WireGuard** vers la Freebox de la maison : depuis chez soi on joint la VM par le
  tunnel, et la VM ne voit de la maison que les machines d'une **liste blanche**. Pare-feu
  testé compte par compte (les conteneurs Docker n'y ont jamais accès).

## 20 décembre : l'agent prend ses marques

- **Webapp Hermes** joignable par le tunnel seulement, avec un mot de passe choisi par Nico.
  Injoignable depuis Internet (vérifié).
- **Ollama à 64 000 tokens de contexte** : le minimum exigé par Hermes. Préchargement du
  modèle dans un service séparé (il faisait dépasser le délai de démarrage de systemd).
- **En français** : consigne dans `SOUL.md` (l'âme de l'agent) et messages vocaux transcrits
  en français.
- **Accès au Raspberry Pi** : compte dédié à l'agent, sans sudo, clé limitée à l'adresse du
  tunnel. Revue de sécurité du Pi : dossiers personnels fermés, fichiers `.env` protégés,
  fichiers des disques passés en lecture seule pour les autres comptes.
- **Le tunnel dans la supervision** : âge du dernier échange avec la Freebox (l'agent n'a pas
  le droit de lancer `wg show`, il lit le résumé du collecteur).
- **Hors du dépôt, sur le Pi** : le partage du NAS Synology était en panne depuis deux semaines
  (NAS injoignable). Remonté avec des droits qui excluent l'agent ; une vieille copie de
  sauvegardes de conteneurs, écrite sur la carte SD pendant la panne, supprimée.
- **Premier rapport de 8 h** reçu sur Telegram. Gemma s'y trompait : il confondait la
  *prochaine* sauvegarde avec la *dernière*, et les IP bannies *en ce moment* avec le total.
  Correction : Python calcule et rédige les faits, Gemma ne fait plus que la mise en forme.
- **Alias SSH pour l'agent** : il devinait des noms de compte sur le Pi (ubuntu, root, pi…).
  Désormais `ssh piserve` donne directement le bon compte, sans jamais demander de mot de passe.

## 21 décembre : la mémoire et les valises

- **La mémoire de l'agent, réécrite.** Elle est minuscule (2 200 + 1 375 caractères, relue à
  chaque conversation) : le README y avait été compressé de travers, avec des erreurs.
  Nouveau partage des rôles :
  - la **mémoire** (panier important) : l'essentiel, court et juste ;
  - la **skill `mon-vps`** (panier consulté à la demande) : le README complet + ce que l'agent
    a le droit de faire, générée par Ansible à chaque déploiement. L'agent ne voit que son
    titre, et l'ouvre quand le sujet l'exige.
- **Les données personnelles hors de GitHub.** Le dépôt est public : il contient le
  *comment* (le code, générique), jamais le *quoi*.
  - les **secrets** dans le vault chiffré ;
  - la **description de la maison** dans `home.yml` (ignoré par git, pas de secret dedans) ;
  - les notes de travail locales dans `CLAUDE.local.md` (ignoré aussi).
- **La sauvegarde du poste** (`./sauvegarde-poste.sh`, voir plus bas).
- **Le mode simulation** (`--check`) ne plante plus et n'annonce plus de faux changements.
- **La CI vérifie tous les scripts shell** (motif au lieu d'une liste) : `sauvegarde-poste.sh`
  n'était pas contrôlé.
- **La veille des sites, installée à la main (exception voulue).** Le VPS est hors de la
  maison : il voit les sites publics comme un visiteur, et peut encore prévenir si la Freebox
  tombe. Deux tâches Hermes sans modèle (`--no-agent`) : `veille-sites` toutes les 10 min
  (alerte Telegram après 2 échecs de suite, puis au retour à la normale ; certificat à moins
  de 14 jours) et `veille-sites-hebdo` (récap le lundi à 9 h), plus une skill `veille-sites`
  pour répondre à « les sites vont bien ? ». **Pas dans Ansible, par choix** : c'est de la
  personnalisation de Hermes, et `hermes backup` (le bucket) la restaure au besoin.
  `ansible_cron_sync.py` ne touche pas aux tâches créées à la main.
- **La veille Korben, et une leçon sur le modèle local.** Nicolas demande à Hermes (modèle
  gratuit) un résumé quotidien de korben.info. Une heure plus tard, rien ne marche : Hermes
  lançait l'ancien `hermes-agent` (qui ignore la config, d'où un 404 sur un modèle disparu),
  inventait des options, cherchait `/etc/cron.d` et a fini par changer le modèle de toute
  l'instance. Refait proprement : un script lit le flux RSS (articles des dernières 24 h),
  une tâche Hermes à 7 h l'envoie sur Telegram. Installée à la main, comme la veille des sites.
- **L'idée de Nicolas : appeler Gemma sans l'agent.** Même résumé, même modèle : **21 min 27**
  via l'agent Hermes (qui fait lire au modèle son prompt système et ses outils), **1 min 29**
  en direct. D'où `ollama_demande.py "consigne" "message"`, **dans Ansible** cette fois
  (outil de base) : le script, sa skill, et un bloc dans `SOUL.md` pour que l'agent sache
  qu'il existe. La CI vérifie maintenant aussi le Python (ruff, erreurs réelles seulement).
- **Louis XIV au bout du fil.** Pour tester l'outil, Nicolas fait parler Louis XIV à Gemma.
  Le premier tour est savoureux, mais à la relance l'agent (modèle gratuit) n'appelle plus
  Gemma : il écrit lui-même la réplique… et joue le mauvais personnage. Idée de Nicolas :
  que l'outil gère ses conversations. `ollama_demande.py --conversation <nom>` garde
  l'historique dans un fichier et le renvoie à chaque tour ; l'agent ne fait plus que
  transmettre (règle écrite dans la skill et dans `SOUL.md`). Le roi s'est souvenu du
  « tur-fu » : 2 min 16, 0 €. L'exemple est dans le README.
- **Trois tests de l'agent comme intermédiaire, trois pièges.** (1) Chemin `~` non développé
  dans un subprocess Python. (2) Échappement `'\''` « simplifié » en `''` : le roi a lu
  « je navais ». (3) Timeout > 600 s : l'outil terminal passe en arrière-plan et ne rend que
  les 2 000 derniers caractères, la réponse arrive sans son début. Puis le plus drôle : le
  garde-fou anti-serveur de Hermes refuse toute commande contenant le mot **`vite`** (nom
  d'un serveur JavaScript)… « ma langue a couru plus vite que ma raison ». Faute de consigne,
  l'agent a « testé » avec « Test message » **dans la vraie conversation** et raccourci le
  message. Corrigé au fil de l'eau : option `--dernier`, chemin complet, heredoc, timeout
  600, relance en arrière-plan si le garde-fou se trompe, jamais d'essai dans une vraie scène.
- **Gemma scénariste.** La scène (le voyageur prédit au roi sa fistule de 1686, puis est
  appelé à son chevet) a été découpée par Gemma en 10 plans pour un short vertical : format
  respecté à la lettre (60 s pile), mais pas d'accroche et la meilleure fin oubliée ; relu et
  restructuré par Claude. Exécutante fiable, faible en narration.

---

## 25 décembre : l'agent perd son shell à la maison

- **Le journal public ne liste plus les tâches ouvertes.** Une liste « à faire » qui dit
  « fermer tel accès » est une carte des points faibles : elle vit désormais dans les notes
  locales, non versionnées. La vraie correction reste de fermer ces accès, ce qui suit.
- **L'agent n'a plus de shell sur la machine de la maison.** Son compte SSH ne peut lancer
  qu'un script de mots-clés (état, disques, mémoire, température, services, mises à jour),
  imposé par sshd (`ForceCommand`) : toute autre commande est refusée et journalisée.
  Testé depuis le VPS : commandes libres, injection (`etat; id`), terminal, sftp et
  redirection de port refusés.
- **La clé de l'agent est passée dans un fichier de root.** Piège trouvé en préparant : le
  `authorized_keys` appartenait au compte de l'agent, qui aurait pu retirer ses propres
  restrictions (`restrict`, `command=`). Les règles sont maintenant dans
  `sshd_config.d` et `AuthorizedKeysFile` pointe vers un fichier que seul root peut modifier.
- Mémoire et skill de l'agent mises à jour ; redéploiement (skill `ollama-demande` 2.3.0
  comprise), second passage sans changement.

## 26 décembre : un audit, et l'agent perd un accès root caché

- **Audit du VPS avec HardenAudit** (qui embarque Lynis), code relu avant. Résultat :
  0 critique, Lynis 66/100. Les points « élevés » étaient surtout du contexte (pas d'EDR,
  règles de mots de passe alors que SSH n'accepte que les clés).
- **Le vrai problème était classé « moyen »** : le compte de l'agent, sans sudo, était dans le
  groupe `docker`, donc capable de devenir root. Retiré du rôle et de la VM ; vérifié :
  Docker refusé, Telegram, Webapp et réponse de l'agent OK.
- **La session systemd permanente (linger) gardait l'ancien groupe** : il a fallu la relancer
  aussi, pas seulement la passerelle. Le rôle le fait maintenant tout seul.
- **L'audit « en lecture seule » a installé LXD** : sur Ubuntu, `lxc` est un script qui installe
  le snap au premier appel. LXD retiré, `lxd-installer.socket` désactivé à la main.
- L'animation de l'outil a bloqué le premier essai (30 min) ; avec `--plain`, 3 minutes.
- **Locale perdue à chaque redémarrage : trouvé.** systemd (`tmpfiles.d/debian.conf`) remplace
  `/etc/default/locale` par un lien vers `/etc/locale.conf` ; le rôle écrit maintenant dans le
  vrai fichier.
- **La CI ne dépend plus d'Ansible Galaxy** : une panne du site (503) la rendait rouge sans
  rapport avec le code. Le paquet PyPI `ansible` contient déjà les deux collections utilisées.

---

## Focus : la sauvegarde du poste

**Le problème.** Ce qu'on cache volontairement à GitHub n'existait que sur le Mac. S'il meurt,
tout est perdu, sauf ce que Time Machine a gardé, sur un disque posé juste à côté.

**La solution.** `./sauvegarde-poste.sh`, lancé **à la main** quand quelque chose a changé
(vault, `home.yml`, `terraform apply`, sauvegarde manuelle de Hermes). `-h` affiche l'aide.

**Ce qu'il sauvegarde** (9 éléments, tous ignorés par git) : le vault et son mot de passe, les
deux `terraform.tfvars`, les deux états Terraform, `home.yml`, `CLAUDE.local.md`, le dossier
`backups/`.

**Comment.**
1. Il met ces fichiers dans une archive (la « valise »).
2. Il la chiffre avec age (même clé publique que les sauvegardes de la VM).
3. Il la déchiffre pour vérifier qu'elle s'ouvre.
4. Il teste chaque destination avant d'y copier : si un NAS est éteint, il passe au suivant.
5. Il garde les 10 dernières par destination.

**Où.** Les destinations sont dans `ansible/group_vars/vps/home.yml`
(`poste_backup_destinations`) : un dossier local (iCloud Drive) ou une machine distante par un
alias SSH (le NAS Synology, par `ssh cat` car il est trop ancien pour `scp`).

**La clé.** La clé privée age (`~/.config/age/hermes-backups.key`) n'est **jamais** dans la
valise, puisqu'elle sert à l'ouvrir. Elle doit être dans un gestionnaire de mots de passe :
sans elle, aucune sauvegarde (ni du poste, ni de la VM) ne peut être restaurée.

---

## Leçons apprises
- **Un modèle de 4 milliards de paramètres remplit un format sans faute, mais ne construit pas un
  récit** (accroche, rythme, chute). Lui donner le travail répétitif, faire relire la
  structure par un modèle plus fort.
- **Un agent qui ne peut pas faire ce qu'on lui demande bricole** (essais, message raccourci)
  et le cache dans son compte rendu. Prévoir dans la skill le chemin de secours exact, et
  relire ce qu'il a vraiment fait (export JSONL de la session).

- **Outil terminal de Hermes v1 : 600 s au maximum au premier plan.** Au-delà, la commande passe en arrière-plan et l'agent n'en reçoit que les 2 000 derniers caractères. Pour une sortie longue, la relire ensuite (`--dernier`) plutôt que compter sur la sortie de l'appel.
- **Dicter une commande à un agent : texte par heredoc**, jamais avec des `'\''`. L'agent « simplifie » l'échappement et casse le texte (le roi a reçu « navais », « quun »).
- **Un petit modèle interprète mal** : lui donner des faits déjà rédigés, pas du JSON brut.
- **Un petit modèle local s'appelle en direct, pas à travers l'agent** : l'agent lui fait
  lire des dizaines de milliers de tokens avant le premier mot (21 min contre 1 min 30).
- **La mémoire se met dans l'outil, pas dans l'agent** : un modèle faible qui doit
  « repasser l'historique » lui-même finit par improviser.
- **Un modèle gratuit sait exécuter, pas diagnostiquer** : il invente des options sans les
  tester. La mise en place se fait avec un modèle solide, la routine avec le gratuit.
- **Vérifier que la surveillance voit vraiment quelque chose** : fail2ban tournait, mais ne
  voyait rien.
- **Les limites du compte ne sont pas la limite gratuite** (en Pay As You Go, elles la
  dépassent).
- **Une sauvegarde jamais restaurée n'est qu'un espoir** : chaque sauvegarde a été relue.
- **Une tâche qui écrit sur un partage réseau doit vérifier qu'il est monté**, sinon elle
  remplit le disque local en silence.
- **Bash** : `read` avec un séparateur tabulation fusionne les champs vides.
- **git** : vérifier ce que contient un commit avant de pousser (un `git add` interrompu a
  laissé partir un commit incomplet, complété ensuite).
- **Une restriction SSH doit vivre dans un fichier que le compte restreint ne peut pas
  modifier** : `command=` dans son propre `authorized_keys` se retire en une ligne.
  `Match User` + `ForceCommand` dans la configuration de sshd, clé dans un fichier de root.
- **Le groupe `docker` vaut root** : un conteneur peut monter tout le disque. « Sans sudo » ne
  suffit pas, regarder aussi les groupes du compte (`id`).
- **La gravité donnée par un outil n'est pas la priorité** : la relire selon la machine.

## Ce qui reste à faire

La liste des tâches ouvertes est tenue hors du dépôt : elle décrit des points encore à
corriger, ce qui n'a pas sa place dans un dépôt public.
