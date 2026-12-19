# Managed by Ansible (vps_configurator). Synchronise les tâches planifiées Hermes déclarées par
# Ansible (fichier JSON en argument) avec `hermes cron` : crée les manquantes, recrée celles dont
# la définition a changé, supprime celles qu'Ansible ne gère plus. Ne touche jamais aux tâches
# créées à la main ou par Hermes. Affiche CHANGED si quelque chose a été modifié.
import hashlib, json, os, subprocess, sys

HERMES = os.path.expanduser("~/.local/bin/hermes")
JOBS = os.path.expanduser("~/.hermes/cron/jobs.json")
STATE = os.path.expanduser("~/.hermes/scripts/.ansible_cron_state.json")


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


desired = {job["name"]: job for job in load(sys.argv[1], [])}
managed = load(STATE, {})            # nom -> empreinte de la définition appliquée
existing = {}                         # nom -> [ids]
for job in load(JOBS, {}).get("jobs", []):
    existing.setdefault(job.get("name"), []).append(job["id"])

changed = False
for name in set(managed) - set(desired):          # retirées de l'inventaire
    for job_id in existing.get(name, []):
        subprocess.run([HERMES, "cron", "remove", job_id], check=True, capture_output=True)
    managed.pop(name)
    changed = True

for name, job in desired.items():
    digest = hashlib.sha256(json.dumps(job, sort_keys=True).encode()).hexdigest()
    ids = existing.get(name, [])
    if managed.get(name) == digest and len(ids) == 1:
        continue
    for job_id in ids:
        subprocess.run([HERMES, "cron", "remove", job_id], check=True, capture_output=True)
    cmd = [HERMES, "cron", "create", "--name", name] + job.get("args", []) + [job["schedule"]]
    if job.get("prompt"):
        cmd.append(job["prompt"])
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(f"Échec de création de {name} : {result.stdout} {result.stderr}")
    managed[name] = digest
    changed = True

with open(STATE, "w") as f:
    json.dump(managed, f, indent=2)
print("CHANGED" if changed else "OK")
