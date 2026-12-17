#!/usr/bin/env bash
# Relance terraform apply tant que l'échec est passager :
#  - "Out of host capacity" : instances Ampere A1 Always Free en rupture de stock ;
#  - coupure réseau du poste (veille, Wi-Fi) ou limitation d'appels de l'API (429).
# Toute autre erreur arrête le script.
# Usage : ./retry-apply.sh [nb_tentatives] [pause_en_secondes]
set -u
cd "$(dirname "$0")" || exit 1
MAX=${1:-24}
PAUSE=${2:-300}
TRANSIENT='no such host|i/o timeout|connection reset|connection refused|TLS handshake timeout|network is unreachable|TooManyRequests|429'
for i in $(seq 1 "$MAX"); do
  echo "[$(date '+%H:%M:%S')] Tentative $i/$MAX"
  if OUT=$(terraform apply -auto-approve -no-color 2>&1); then
    echo "$OUT" | sed -n '/Outputs:/,$p'
    echo "VM créée."
    exit 0
  fi
  if echo "$OUT" | grep -q "Out of host capacity"; then
    echo "  -> Out of host capacity, nouvel essai dans ${PAUSE}s"
  elif echo "$OUT" | grep -qE "$TRANSIENT"; then
    echo "  -> Erreur réseau passagère ($(echo "$OUT" | grep -oE "$TRANSIENT" | head -1)), nouvel essai dans ${PAUSE}s"
  else
    echo "$OUT" | grep -A3 "Error"
    echo "Erreur différente, arrêt."
    exit 1
  fi
  sleep "$PAUSE"
done
echo "Pas de capacité après $MAX tentatives."
exit 2
