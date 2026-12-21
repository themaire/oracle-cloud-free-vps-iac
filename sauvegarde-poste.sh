#!/usr/bin/env bash
# Sauvegarde du POSTE D'ADMINISTRATION : les fichiers que git ignore volontairement (secrets,
# états Terraform, description du setup) n'existent qu'ici. Ce script les rassemble dans une
# archive chiffrée avec age (même clé publique que les sauvegardes de la VM) et la copie dans
# chaque destination joignable. Règle 3-2-1 : le poste + Time Machine + copies hors du poste.
#
#   ./sauvegarde-poste.sh            # sauvegarde, vérifie, copie, garde les GARDER dernières
#
# Destinations : sauvegarde-poste.conf (ignoré par git, modèle : sauvegarde-poste.conf.example).
# La clé PRIVÉE age n'est jamais dans l'archive (elle sert à l'ouvrir) : gestionnaire de mots
# de passe. Restauration : age -d -i <clé privée> <archive>.tar.gz.age | tar -xzf - -C <dépôt>
set -euo pipefail

cd "$(dirname "$0")"
CONF=sauvegarde-poste.conf
[[ -f $CONF ]] || { echo "❌ $CONF absent : cp $CONF.example $CONF, puis y indiquer les destinations." >&2; exit 1; }
# shellcheck source=/dev/null
source "$CONF"
: "${DESTINATIONS:?DESTINATIONS vide dans $CONF}"
GARDER=${GARDER:-10}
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
echo "🔒 Archive chiffrée : $NOM ($(du -h "$TMP/$NOM" | cut -f1 | tr -d ' '), ${#presents[@]} éléments)"

# Vérification : l'archive s'ouvre et contient bien tout (si la clé privée est sur ce poste)
if [[ -r $AGE_IDENTITY ]]; then
  n=$(age -d -i "$AGE_IDENTITY" "$TMP/$NOM" | tar -tzf - | grep -c -v '/$' || true)
  echo "✅ Relue et déchiffrée : $n fichiers"
else
  echo "⚠️  clé privée absente ($AGE_IDENTITY) : archive non vérifiée"
fi

ok=0
for dest in "${DESTINATIONS[@]}"; do
  # Test d'abord : la destination répond-elle (volume monté, dossier inscriptible) ?
  if [[ ! -d $dest ]]; then
    echo "⏭️  injoignable, ignorée : $dest (NAS éteint ou partage non monté ?)"; continue
  fi
  if ! touch "$dest/.test-ecriture" 2>/dev/null; then
    echo "⏭️  pas d'écriture possible, ignorée : $dest"; continue
  fi
  rm -f "$dest/.test-ecriture"
  cp "$TMP/$NOM" "$dest/$NOM.part" && mv "$dest/$NOM.part" "$dest/$NOM"
  # Rotation : on garde les GARDER plus récentes
  # shellcheck disable=SC2012
  ls -1t "$dest"/poste-iac_oracle_free-*.tar.gz.age 2>/dev/null | tail -n +"$((GARDER + 1))" | while read -r vieux; do rm -f "$vieux"; done
  echo "📦 Copiée : $dest ($(find "$dest" -maxdepth 1 -name 'poste-iac_oracle_free-*.tar.gz.age' | wc -l | tr -d ' ') gardées)"
  ok=$((ok + 1))
done

if (( ok == 0 )); then echo "❌ Aucune destination joignable : rien n'a été copié." >&2; exit 1; fi
echo "🎉 Sauvegarde du poste : $ok/${#DESTINATIONS[@]} destination(s)"
