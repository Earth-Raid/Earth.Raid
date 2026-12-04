"""Construye/actualiza la caché local de forma incremental y con límite de ritmo.

Ejemplos:
  python -m rallymaps_api.indexer --countries ES,PT            # lista + fichas + coordenadas
  python -m rallymaps_api.indexer --countries ES --years 2025,2026 --editions
  python -m rallymaps_api.indexer --countries ES --browser      # usar navegador real
"""
from __future__ import annotations

import argparse
import logging

from .client import PlaywrightClient, RallyMapsClient, WafChallenge
from .store import Store

log = logging.getLogger("indexer")


def index_list(client, store):
    rows = client.database()
    for r in rows:
        if not store.get(r["slug"]):
            store.upsert(r)
        else:
            store.upsert({k: r[k] for k in ("slug", "name", "country_code", "country", "editions")})
    log.info("database: %d rallies", len(rows))


def index_details(client, store, countries, years=None, editions=False):
    todo = store.pending(countries, "detail_ok", years if not editions else None)
    log.info("fichas pendientes: %d", len(todo))
    for i, r in enumerate(todo, 1):
        d = client.rally(r["slug"])
        store.upsert({**d, "name": r["name"] or d["name"], "detail_ok": 1,
                      "country_code": r["country_code"], "country": r["country"] or d["country"]})
        if editions:  # añade ediciones anteriores como filas propias
            for e in d["editions"]:
                if e["slug"] != r["slug"] and (not years or e["year"] in years) and not store.get(e["slug"]):
                    store.upsert({"slug": e["slug"], "name": r["name"], "year": e["year"],
                                  "country_code": r["country_code"], "country": r["country"]})
        if i % 25 == 0:
            log.info("  %d/%d", i, len(todo))
    if editions:  # segunda pasada para las ediciones recién añadidas
        index_details(client, store, countries, years, editions=False)


def index_geo(client, store, countries, years=None):
    todo = store.pending(countries, "geo_ok", years)
    log.info("coordenadas pendientes: %d", len(todo))
    for r in todo:
        hit = client.locate(r["slug"], r["name"], r["year"])
        if hit and hit.get("center"):
            store.upsert({"slug": r["slug"], "rm_id": hit["id"], "lat": hit["center"]["lat"],
                          "lon": hit["center"]["lon"], "bbox": hit["bounds"]["bbox"], "geo_ok": 1})
        else:
            store.upsert({"slug": r["slug"], "geo_ok": -1})  # no encontrado, no reintentar


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default="rallymaps.db")
    ap.add_argument("--countries", help="códigos ISO separados por coma (ES,PT,FR)")
    ap.add_argument("--years", help="años separados por coma")
    ap.add_argument("--editions", action="store_true", help="incluir ediciones anteriores")
    ap.add_argument("--skip-list", action="store_true")
    ap.add_argument("--interval", type=float, default=1.5, help="segundos entre peticiones")
    ap.add_argument("--browser", action="store_true", help="usar navegador real (Playwright)")
    a = ap.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(message)s")

    countries = [c.strip().upper() for c in a.countries.split(",")] if a.countries else None
    years = [int(y) for y in a.years.split(",")] if a.years else None
    if not countries:
        ap.error("indica --countries (indexar todo son ~6000 fichas; hazlo por partes)")

    store = Store(a.db)
    client = (PlaywrightClient if a.browser else RallyMapsClient)(min_interval=a.interval)
    try:
        if not a.skip_list:
            index_list(client, store)
        index_details(client, store, countries, years, a.editions)
        index_geo(client, store, countries, years)
    except WafChallenge as e:
        log.error(str(e))
    finally:
        client.close()


if __name__ == "__main__":
    main()
