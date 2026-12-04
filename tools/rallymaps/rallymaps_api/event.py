"""Carpeta de evento para Earth.Raid: /settings/earthRaid/import/<evento>/
    <slug>.kmz   ruta (tramos, salida/meta, zonas)
    logo.jpg     imagen del evento (la de la ficha de rally-maps)
    event.json   ficha: nombre, país, campeonato, superficie, fechas...

Los nombres de las claves de event.json se pueden cambiar sin tocar código con
RALLYMAPS_EVENT_KEYS=ruta/a/event_keys.json  ({"campo_interno": "clave_del_mod" | null}).
"""
from __future__ import annotations

import json
import math
import os
import re
import shutil
from pathlib import Path

from .kmz import build_kmz, safe_name

# campo interno -> clave en event.json (null = no escribir). Formato de Earth.Raid (4-dic-2026): el mismo que lee
# importer.lua y el formulario «Importar» del mod (dates "AAAA-MM-DD/AAAA-MM-DD", source, superficie y tipo en inglés,
# país ISO de 2 letras en minúscula).
DEFAULT_KEYS = {
    "name": "name", "short": "short", "country": "country", "city": "city", "region": "region",
    "championship": "championship", "organizer": "organizer", "type": "type",
    "surface": "surface", "link": "link", "dataSource": "source",
    "description": "description", "dates": "dates",
}

SURFACES = [  # (superficie del mod, palabras en etiquetas / nombres de tramos)
    ("snow", r"\b(nieve|snow|schnee|neige|winter|ice)\b"),
    ("gravel", r"\b(tierra|gravel|schotter|terre|sterrato|szuter|terra|dirt)\b"),
    ("asphalt", r"\b(asfalto|asphalt|tarmac|asfalt|bitume)\b"),
]
SS = re.compile(r"^S?SS\s*([\d+\s]+)")


def load_keys() -> dict:
    keys = dict(DEFAULT_KEYS)
    f = os.getenv("RALLYMAPS_EVENT_KEYS")
    if f and Path(f).exists():
        keys.update(json.loads(Path(f).read_text(encoding="utf-8")))
    return keys


def _km(coords) -> float:
    p, d = math.pi / 180, 0.0
    for (x1, y1), (x2, y2) in zip(coords, coords[1:]):
        a = (math.sin((y2 - y1) * p / 2) ** 2
             + math.cos(y1 * p) * math.cos(y2 * p) * math.sin((x2 - x1) * p / 2) ** 2)
        d += 12742 * math.asin(math.sqrt(a))
    return d


def stage_stats(stages) -> dict:
    """Tramos cronometrados, pasadas y km (cada 'SS 1+5' cuenta 2 pasadas)."""
    n = passes = 0
    km = 0.0
    for s in stages:
        m = SS.match(s.get("name") or "")
        line = next((g for g in s["geoms"] if g["type"] == "line"), None)
        if not m or not line:
            continue
        p = len([x for x in m.group(1).split("+") if x.strip()]) or 1
        n += 1
        passes += p
        km += _km(line["coords"]) * p
    return {"stages": n, "passes": passes, "km": round(km, 2)}


def guess_surface(meta, stages) -> str | None:
    text = " ".join((meta.get("tags") or []) + [s.get("name") or "" for s in stages]).lower()
    for name, pat in SURFACES:
        if re.search(pat, text):
            return name
    return None  # el mod la deduce "por los nombres"


def build_event(meta: dict, stages: list, row: dict | None = None, keys: dict | None = None) -> dict:
    keys = keys or load_keys()
    st = stage_stats(stages)
    champs = meta.get("championships") or []
    name = (row or {}).get("name") or re.sub(r"\s+\d{4}$", "", meta.get("name") or "")
    year = meta.get("year") or (row or {}).get("year")
    km = f"{st['km']:.2f}".replace(".", ",")
    desc = f"{st['stages']} tramo{'s' if st['stages'] != 1 else ''} cronometrado{'s' if st['stages'] != 1 else ''}"
    if st["passes"] != st["stages"]:
        desc += f" ({st['passes']} pasadas)"
    desc += f", {km} km."
    if meta.get("date_text"):
        desc += f" Fechas: {meta['date_text']}."
    if champs:
        desc += " Puntúa para: " + ", ".join(c["name"] for c in champs) + "."

    full = f"{name} {year}".strip() if year and str(year) not in name else name
    short = re.sub(r"^\d+\s*[ºª°.]?\s*", "", re.sub(r"\s+\d{4}$", "", name)).strip()[:28] or None
    d0, d1 = meta.get("date_start"), meta.get("date_end") or meta.get("date_start")
    data = {
        "name": full, "short": short,
        "country": ((row or {}).get("country_code") or "").lower() or meta.get("country"),
        "city": None, "region": None,  # rally-maps no los publica
        "championship": ", ".join(c["code"] for c in champs) or meta.get("title_tag"),
        "organizer": meta.get("host"),
        "type": "rally",
        "surface": guess_surface(meta, stages),
        "link": meta.get("website") or f"https://www.rally-maps.com/{meta.get('slug')}",
        "dataSource": f"rally-maps.com (https://www.rally-maps.com/{meta.get('slug')})",
        "description": desc,
        "dates": f"{d0}/{d1}" if d0 else None,
    }
    return {keys[k]: v for k, v in data.items() if keys.get(k) and v not in (None, "")}


def write_event_folder(export_dir: str | Path, slug: str, bundle: dict, row: dict | None = None,
                       spectators=False, zones=True) -> dict:
    folder = Path(export_dir) / safe_name(slug)  # nombre saneado: nunca sale de export_dir
    folder.mkdir(parents=True, exist_ok=True)
    event = build_event(bundle["meta"], bundle["stages"], row)
    title = event.get(load_keys()["name"]) or slug
    kmz, counts = build_kmz(bundle["stages"], title, spectators, zones)
    (folder / f"{safe_name(slug)}.kmz").write_bytes(kmz)
    (folder / "event.json").write_text(json.dumps(event, ensure_ascii=False, indent=2), encoding="utf-8")
    logo = bundle.get("logo")
    if logo:
        shutil.copyfile(logo, folder / ("logo" + Path(logo).suffix))
    return {"folder": str(folder.resolve()), "files": sorted(p.name for p in folder.iterdir()),
            "event": event, **counts}
