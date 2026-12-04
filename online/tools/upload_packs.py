#!/usr/bin/env python3
"""Earth.Raid Online: sube los paquetes de eventos del mod (earthRaid/packs/*) al servidor, para que el juego pueda
buscarlos y descargarlos (fase F2). Solo biblioteca estándar.

    python upload_packs.py --server https://earth-raid-online.beamng-earth-raid.workers.dev
    python upload_packs.py --only imp-rally-sweden-2027 --dry-run

El token de administración se lee de la variable EARTH_RAID_ADMIN_TOKEN (nunca en el repositorio). Es el mismo que se
guardó en el Worker con `npx wrangler secret put ADMIN_TOKEN`.

Todo lo que sube esta herramienta es source = 'earthraid' (trazados de los organizadores o propios). Los datos de
rally-maps NO se suben hasta tener su permiso.
"""
import argparse
import base64
import glob
import json
import os
import sys
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
PACKS = os.path.normpath(os.path.join(HERE, "..", "..", "earthRaid", "packs"))
DEFAULT_SERVER = "https://earth-raid-online.beamng-earth-raid.workers.dev"
BATCH_BYTES = 6 * 1024 * 1024


def load_items(packs_dir, only):
    items = []
    for idx in sorted(glob.glob(os.path.join(packs_dir, "*", "index.json"))):
        base = os.path.dirname(idx)
        with open(idx, encoding="utf-8") as f:
            pack = json.load(f)
        for entry in pack.get("events", []):
            if only and entry.get("id") not in only:
                continue
            with open(os.path.join(base, entry["file"]), encoding="utf-8") as f:
                event = json.load(f)
            item = {"id": entry["id"], "source": "earthraid", "entry": entry, "event": event}
            logo = entry.get("logo")
            if logo and os.path.isfile(os.path.join(base, logo)):
                with open(os.path.join(base, logo), "rb") as f:
                    item["logo"] = {"name": logo, "b64": base64.b64encode(f.read()).decode("ascii")}
            items.append(item)
    return items


def post(server, token, items):
    body = json.dumps({"rallies": items}, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(server.rstrip("/") + "/v1/admin/rallies", data=body, method="POST", headers={
        "content-type": "application/json", "authorization": "Bearer " + token,
        "user-agent": "EarthRaidUploader/0.2"})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            return json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        return {"ok": False, "error": "HTTP %d %s" % (e.code, e.read().decode("utf-8", "replace")[:300])}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--server", default=os.environ.get("EARTH_RAID_ONLINE", DEFAULT_SERVER))
    ap.add_argument("--packs", default=PACKS)
    ap.add_argument("--only", nargs="*", help="ids de evento")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    items = load_items(a.packs, set(a.only or []))
    if not items:
        print("no hay eventos")
        return 1
    for it in items:
        size = len(json.dumps(it["event"])) + len(it.get("logo", {}).get("b64", ""))
        print("%-40s %7.0f KB  logo=%s" % (it["id"], size / 1024, "sí" if "logo" in it else "no"))
    if a.dry_run:
        return 0
    token = os.environ.get("EARTH_RAID_ADMIN_TOKEN", "")
    if len(token) < 24:
        print("falta EARTH_RAID_ADMIN_TOKEN (≥ 24 caracteres)")
        return 2
    batch, size, ok = [], 0, True
    for it in items + [None]:
        n = len(json.dumps(it)) if it else 0
        if batch and (it is None or size + n > BATCH_BYTES):
            r = post(a.server, token, batch)
            print(("subidos: " + ", ".join(r["upserted"])) if r.get("ok") else ("ERROR: " + str(r.get("error"))))
            ok = ok and bool(r.get("ok"))
            batch, size = [], 0
        if it:
            batch.append(it)
            size += n
    return 0 if ok else 3


if __name__ == "__main__":
    sys.exit(main())
