# Managed by Ansible (vps_configurator). Lancé par la tâche Hermes « vps-health-alert » en mode
# --no-agent : AUCUN appel au modèle. Sortie vide = rien n'est envoyé.
# N'écrit que quand la liste des problèmes CHANGE (nouveau problème, ou tout est résolu) :
# pas de répétition toutes les 10 minutes tant qu'un même problème dure.
import json, os, time
from datetime import datetime

PATH = "/var/lib/vps-health/state.json"
MEMO = os.path.expanduser("~/.hermes/scripts/.vps_health_alert_state.json")
STALE_MIN = 30  # données plus vieilles = la collecte est en panne

try:
    with open(PATH) as f:
        state = json.load(f)
    problems = sorted(state.get("problems", []))
    age_min = (time.time() - datetime.fromisoformat(state["collected_at"]).timestamp()) / 60
    if age_min > STALE_MIN:
        problems.append(f"Collecte vps-health arrêtée : données vieilles de {round(age_min)} min")
except (OSError, ValueError, KeyError) as exc:
    problems = [f"Collecte vps-health illisible ({exc.__class__.__name__})"]

try:
    with open(MEMO) as f:
        previous = json.load(f)
except (OSError, ValueError):
    previous = []

if problems != previous:
    new = [p for p in problems if p not in previous]
    if problems:
        lines = ["🚨 VPS : problème détecté" if new else "⚠️ VPS : problème toujours en cours"]
        lines += [f"• {p}" for p in problems]
    else:
        lines = ["✅ VPS : tout est rentré dans l'ordre"] + [f"• résolu : {p}" for p in previous]
    print("\n".join(lines))
    with open(MEMO, "w") as f:
        json.dump(problems, f, ensure_ascii=False)
