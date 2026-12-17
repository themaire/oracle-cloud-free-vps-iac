#!/usr/bin/env bash
# Relance terraform apply tant qu'Oracle répond "Out of host capacity"
# (les instances Ampere A1 Always Free sont souvent en rupture de stock).
# Usage : ./retry-apply.sh [nb_tentatives] [pause_en_secondes]
set -u
cd "$(dirname "$0")" || exit 1
MAX=${1:-24}
PAUSE=${2:-300}
for i in $(seq 1 "$MAX"); do
  echo "[$(date '+%H:%M:%S')] Tentative $i/$MAX"
  if OUT=$(terraform apply -auto-approve -no-color 2>&1); then
    echo "$OUT" | sed -n '/Outputs:/,$p'
    echo "VM créée."
    exit 0
  fi
  if echo "$OUT" | grep -q "Out of host capacity"; then
    echo "  -> Out of host capacity, nouvel essai dans ${PAUSE}s"
    sleep "$PAUSE"
  else
    echo "$OUT" | grep -A3 "Error"
    echo "Erreur différente, arrêt."
    exit 1
  fi
done
echo "Pas de capacité après $MAX tentatives."
exit 2
