#!/usr/bin/env bash
# Sauvegarde du POSTE D'ADMINISTRATION : les fichiers que git ignore volontairement (secrets,
# états Terraform, description du setup) n'existent qu'ici. Ce script les rassemble dans une
# archive chiffrée avec age (même clé publique que les sauvegardes de la VM) et la copie dans
# chaque destination joignable. Règle 3-2-1 : le poste + Time Machine + copies hors du poste.
#
#   ./sauvegarde-poste.sh            # sauvegarde, vérifie, copie, garde les GARDER dernières
#
# Destinations : poste_backup_destinations dans ansible/group_vars/vps/home.yml, le fichier
# personnel du setup (ignoré par git, modèle : ansible/group_vars/home.yml.example). Une
# destination est un dossier local (path) ou distant (ssh: alias + path), testée avant la copie.
# La clé PRIVÉE age n'est jamais dans l'archive (elle sert à l'ouvrir) : gestionnaire de mots
# de passe. Restauration : age -d -i <clé privée> <archive>.tar.gz.age | tar -xzf - -C <dépôt>
set -euo pipefail

cd "$(dirname "$0")"
HOME_VARS=${HOME_VARS:-ansible/group_vars/vps/home.yml}
[[ -f $HOME_VARS ]] || { echo "❌ $HOME_VARS absent : cp ansible/group_vars/home.yml.example $HOME_VARS, puis y décrire les destinations." >&2; exit 1; }
# YAML lu avec le Python d'Ansible (prérequis du projet, il embarque PyYAML) : une ligne par
# destination « nom|alias ssh ou vide|chemin », puis « keep|N ».
ANSIBLE_PY=$(sed -n '1s/^#! *//p' "$(command -v ansible-playbook)")
LIGNES=$("$ANSIBLE_PY" - "$HOME_VARS" <<'PY'
import os, sys, yaml
v = yaml.safe_load(open(sys.argv[1])) or {}
for d in v.get("poste_backup_destinations") or []:
    path = d["path"] if d.get("ssh") else os.path.expanduser(d["path"])
    print(f"{d.get('name', d['path'])}|{d.get('ssh', '')}|{path}")
print(f"keep|{v.get('poste_backup_keep', 10)}")
PY
)
GARDER=$(sed -n 's/^keep|//p' <<<"$LIGNES")
DESTS=$(grep -v '^keep|' <<<"$LIGNES" || true)
[[ -n $DESTS ]] || { echo "❌ poste_backup_destinations vide dans $HOME_VARS" >&2; exit 1; }
AGE_IDENTITY=${AGE_IDENTITY:-$HOME/.config/age/hermes-backups.key}

# Ce qui est ignoré par git mais indispensable (les absents sont signalés, pas bloquants)
FICHIERS=(
  ansible/group_vars/vps/vault.yml      # secrets (chiffré ansible-vault)
  vault_pass.txt                        # mot de passe du vault
  ansible/group_vars/vps/home.yml       # description du setup pour l'agent
  terraform.tfvars persistent/terraform.tfvars
  terraform.tfstate persistent/terraform.tfstate
  CLAUDE.local.md                       # notes de travail locales
  backups                               # sauvegardes manuelles de Hermes
)

RECIPIENT=$(sed -n 's/^vps_backup_age_recipient: *"\{0,1\}\(age1[a-z0-9]*\)"\{0,1\}.*/\1/p' ansible/group_vars/vps/vps.yml)
[[ $RECIPIENT == age1* ]] || { echo "❌ clé publique age introuvable dans group_vars/vps/vps.yml" >&2; exit 1; }
command -v age >/dev/null || { echo "❌ age absent : brew install age" >&2; exit 1; }
# Clé X25519 classique, voulue : l'age d'Ubuntu 24.04 (1.1.1) ne gère pas les clés post-quantiques
# et la VM chiffre avec la même. On masque donc l'avertissement « pq-warning » d'age récent.
age() { command age "$@" 2> >(grep -v -e pq-warning >&2); }

presents=()
for f in "${FICHIERS[@]}"; do
  if [[ -e $f ]]; then presents+=("$f"); else echo "⚠️  absent, ignoré : $f"; fi
done

NOM="poste-iac_oracle_free-$(date +%Y%m%d-%H%M%S).tar.gz.age"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# --no-mac-metadata : pas de fichiers ._* d'Apple dans l'archive
tar --no-mac-metadata --exclude .DS_Store -czf - "${presents[@]}" | age -r "$RECIPIENT" -o "$TMP/$NOM"
echo "🔒 Archive chiffrée : $NOM ($(awk -v o="$(wc -c <"$TMP/$NOM")" 'BEGIN{printf "%.1f Mo", o/1e6}'), ${#presents[@]} éléments)"

# Vérification : l'archive s'ouvre et contient bien tout (si la clé privée est sur ce poste)
if [[ -r $AGE_IDENTITY ]]; then
  n=$(age -d -i "$AGE_IDENTITY" "$TMP/$NOM" | tar -tzf - | grep -c -v '/$' || true)
  echo "✅ Relue et déchiffrée : $n fichiers"
else
  echo "⚠️  clé privée absente ($AGE_IDENTITY) : archive non vérifiée"
fi

# ssh sans question (BatchMode) ; les vieux NAS déclenchent un avertissement « post-quantum »
# d'OpenSSH 10 sur chaque connexion : filtré, il ne concerne pas le contenu (déjà chiffré par age).
rssh() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$@" 2> >(grep -v -e '^\*\* ' >&2); }
# Rotation (exécutée dans le dossier de destination, localement ou sur la machine distante)
ROTATION="ls -1t poste-iac_oracle_free-*.tar.gz.age 2>/dev/null | tail -n +$((GARDER + 1)) | while read -r f; do rm -f \"\$f\"; done; ls -1 poste-iac_oracle_free-*.tar.gz.age | wc -l"
TAILLE=$(wc -c <"$TMP/$NOM" | tr -d ' ')

ok=0; total=0
while IFS='|' read -r nom alias chemin; do  # | et pas tabulation : read fusionne les tabulations vides
  total=$((total + 1))
  if [[ -z $alias ]]; then
    # Test d'abord : dossier présent (volume monté) et inscriptible ?
    if [[ ! -d $chemin ]] || ! touch "$chemin/.test-ecriture" 2>/dev/null; then
      echo "⏭️  $nom : injoignable ou en lecture seule, ignorée ($chemin)"; continue
    fi
    rm -f "$chemin/.test-ecriture"
    cp "$TMP/$NOM" "$chemin/$NOM.part" && mv "$chemin/$NOM.part" "$chemin/$NOM"
    n=$(cd "$chemin" && sh -c "$ROTATION" | tr -d ' ')
  else
    q=$(printf %q "$chemin")
    # Test d'abord : la machine répond-elle, le dossier est-il inscriptible ?
    if ! rssh "$alias" "test -d $q -a -w $q" </dev/null; then
      echo "⏭️  $nom : $alias injoignable ou dossier absent, ignorée"; continue
    fi
    # cat par ssh plutôt que scp/rsync : marche aussi sur un vieux DSM sans SFTP
    rssh "$alias" "cat > $q/$NOM.part" <"$TMP/$NOM"
    distante=$(rssh "$alias" "wc -c < $q/$NOM.part" </dev/null | tr -d ' ')
    if [[ $distante != "$TAILLE" ]]; then
      echo "❌ $nom : taille différente ($distante / $TAILLE octets), copie abandonnée" >&2
      rssh "$alias" "rm -f $q/$NOM.part" </dev/null; continue
    fi
    n=$(rssh "$alias" "cd $q && mv $NOM.part $NOM && $ROTATION" </dev/null | tr -d ' ')
  fi
  echo "📦 $nom : copiée ($n gardées)"
  ok=$((ok + 1))
done <<<"$DESTS"

if (( ok == 0 )); then echo "❌ Aucune destination joignable : rien n'a été copié." >&2; exit 1; fi
echo "🎉 Sauvegarde du poste : $ok/$total destination(s)"
