#!/usr/bin/env bash
# Procédure complète : crée la VM (en réessayant tant qu'Oracle manque de capacité),
# attend que SSH réponde, puis configure la machine et installe Hermes Agent.
#
# Usage : ./ansible/deploy.sh            (depuis la racine du projet ou ailleurs)
#   VAULT_PASS_FILE=~/.ansible/vault_vps  pour éviter de taper le mot de passe du vault
#   RESTORE=1  restaure ensuite la dernière sauvegarde de Hermes (backups/, voir backup_hermes.yml)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# 1. VM (no-op si elle existe déjà)
"$ROOT/retry-apply.sh" "${TRIES:-24}" "${PAUSE:-300}"
IP=$(terraform output -raw public_ip)
echo "VM : $IP"

# 2. Attendre SSH (cloud-init peut prendre 1 à 3 minutes)
#    VM neuve : seul « ubuntu » existe ; VM déjà configurée : « ubuntu » est verrouillé, on teste nico.
for i in $(seq 1 30); do
  for u in nico ubuntu; do
    ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
        -i ~/.ssh/id_ed25519 "$u@$IP" true 2>/dev/null && break 2
  done
  echo "SSH pas encore prêt ($i/30)..."; sleep 10
done

cd "$ROOT/ansible"
ansible-galaxy collection install -r requirements.yml >/dev/null
VAULT_ARGS=(--ask-vault-pass)
[ -n "${VAULT_PASS_FILE:-}" ] && VAULT_ARGS=(--vault-password-file "$VAULT_PASS_FILE")

# 3. Premier passage en « ubuntu » si nico n'existe pas encore, sinon en nico
if ssh -o BatchMode=yes -o ConnectTimeout=5 -i ~/.ssh/id_ed25519 nico@"$IP" true 2>/dev/null; then
  USER_ARGS=()
else
  USER_ARGS=(-e ansible_user=ubuntu)  # -e : prioritaire sur ansible_user de l'inventaire (-u ne l'est pas)
fi
ansible-playbook play_vps.yml ${USER_ARGS[@]+"${USER_ARGS[@]}"} "${VAULT_ARGS[@]}"

# 4. Après un premier passage en ubuntu : second passage en nico, qui verrouille « ubuntu »
#    (le rôle refuse de le faire tant qu'Ansible est connecté avec ce compte)
if [ -n "${USER_ARGS[*]+x}" ]; then
  echo "Second passage en nico pour verrouiller le compte ubuntu..."
  ansible-playbook play_vps.yml "${VAULT_ARGS[@]}"
fi

# 5. Option : remettre la mémoire de Hermes (dernière sauvegarde de backups/)
if [ "${RESTORE:-0}" = "1" ]; then
  echo "Restauration de la dernière sauvegarde de Hermes..."
  ansible-playbook restore_hermes.yml "${VAULT_ARGS[@]}"
fi
