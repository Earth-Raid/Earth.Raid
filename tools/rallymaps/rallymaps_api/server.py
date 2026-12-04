"""API propia sobre la caché local + búsqueda en vivo.

  uvicorn rallymaps_api.server:app --reload
  Docs interactivas: http://127.0.0.1:8000/docs
"""
from __future__ import annotations

import os
from datetime import date

from fastapi import FastAPI, HTTPException, Query, Response

from .client import RallyMapsClient, WafChallenge
from .kmz import (BrowserBlocked, NoStages, StageFetcher, build_gpx, build_kml, build_kmz,
                  safe_name)
from .kmz import summary as kmz_summary
from .event import build_event, write_event_folder
from .store import Store

app = FastAPI(title="Rally-Maps API (no oficial)", version="0.2")
# La UI de un mod de BeamNG (CEF) llama desde un origen local: permitimos CORS.
# Arranca el servidor en 127.0.0.1 para que sólo tu PC pueda usarlo.
from fastapi.middleware.cors import CORSMiddleware  # noqa: E402

app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["GET", "POST"],
                   expose_headers=["X-Tracks", "X-Points", "X-Zones", "Content-Disposition"])
store = Store(os.getenv("RALLYMAPS_DB", "rallymaps.db"))
_client: RallyMapsClient | None = None


def client() -> RallyMapsClient:
    global _client
    if _client is None:
        _client = RallyMapsClient(min_interval=float(os.getenv("RALLYMAPS_INTERVAL", "1.0")))
    return _client


@app.get("/rallies/nearby", summary="Rallies cerca de la posición del jugador")
def nearby(lat: float, lon: float, radius_km: float = Query(150, gt=0, le=5000),
           year: int | None = None, category: str | None = None,
           upcoming: bool = False, limit: int = Query(50, le=500)):
    rows = store.nearby(lat, lon, radius_km, year=year, category=category,
                        upcoming=upcoming, today=date.today().isoformat())
    return {"count": len(rows), "items": rows[:limit]}


@app.get("/rallies", summary="Filtrar por país, año, categoría o nombre")
def rallies(country: str | None = Query(None, description="ISO (ES) o nombre (Spain)"),
            year: int | None = None,
            category: str | None = Query(None, description="código o nombre: S-CER, TER, WRC..."),
            q: str | None = None, upcoming: bool = False,
            limit: int = Query(100, le=1000), offset: int = 0):
    rows = store.query(country, year, category, q, upcoming, date.today().isoformat(), limit, offset)
    return {"count": len(rows), "items": rows}


# ----------------------------------------------------------------- KMZ / KML / GPX
fetcher = StageFetcher()
EXPORT_DIR = os.getenv("RALLYMAPS_EXPORT_DIR")  # p. ej. carpeta de entrada de beamng.earth
FORMATS = {"kmz": (build_kmz, "application/vnd.google-earth.kmz"),
           "kml": (build_kml, "application/vnd.google-earth.kml+xml"),
           "gpx": (build_gpx, "application/gpx+xml")}


@app.on_event("shutdown")
async def _close_browser():
    await fetcher.close()


async def _build(slug, fmt, spectators, zones, refresh):
    if fmt not in FORMATS:
        raise HTTPException(400, "format debe ser kmz, kml o gpx")
    try:
        stages = await fetcher.stages(slug, refresh)
    except NoStages as e:
        raise HTTPException(404, str(e))
    except BrowserBlocked as e:
        raise HTTPException(503, str(e))
    r = store.get(slug)
    title = (r and r["name"] and f"{r['name']} {r['year'] or ''}".strip()) or slug.replace("-", " ")
    data, counts = FORMATS[fmt][0](stages, title, spectators, zones)
    return (data.encode("utf-8") if isinstance(data, str) else data), counts


@app.get("/rallies/{slug:path}/stages", summary="Lista de tramos y zonas del rally")
async def stages(slug: str, refresh: bool = False):
    try:
        return {"slug": slug, "items": kmz_summary(await fetcher.stages(slug, refresh))}
    except NoStages as e:
        raise HTTPException(404, str(e))
    except BrowserBlocked as e:
        raise HTTPException(503, str(e))


@app.get("/rallies/{slug:path}/download", summary="Descarga KMZ/KML/GPX del rally")
async def download(slug: str, format: str = "kmz", spectators: bool = False,
                   zones: bool = True, refresh: bool = False):
    data, counts = await _build(slug, format, spectators, zones, refresh)
    return Response(data, media_type=FORMATS[format][1], headers={
        "Content-Disposition": f'attachment; filename="{safe_name(slug)}.{format}"',
        "X-Tracks": str(counts["tracks"]), "X-Points": str(counts["points"]),
        "X-Zones": str(counts["zones"])})


async def _bundle(slug, refresh):
    try:
        return await fetcher.bundle(slug, refresh)
    except NoStages as e:
        raise HTTPException(404, str(e))
    except BrowserBlocked as e:
        raise HTTPException(503, str(e))


@app.get("/rallies/{slug:path}/event", summary="Vista previa del event.json para Earth.Raid")
async def event_preview(slug: str, refresh: bool = False):
    b = await _bundle(slug, refresh)
    return build_event(b["meta"], b["stages"], store.get(slug))


@app.post("/rallies/{slug:path}/export",
          summary="Crea la carpeta del evento (KMZ + logo + event.json) en RALLYMAPS_EXPORT_DIR")
async def export(slug: str, spectators: bool = False, zones: bool = True, refresh: bool = False):
    if not EXPORT_DIR:
        raise HTTPException(500, "Configura RALLYMAPS_EXPORT_DIR con la carpeta settings/earthRaid/import")
    b = await _bundle(slug, refresh)
    return write_event_folder(EXPORT_DIR, slug, b, store.get(slug), spectators, zones)


@app.get("/rallies/{slug:path}", summary="Ficha de un rally (caché o en vivo)")
def rally(slug: str, refresh: bool = False):
    r = store.get(slug)
    if r and r["detail_ok"] and not refresh:
        return r
    try:
        d = client().rally(slug)
    except WafChallenge as e:
        raise HTTPException(503, str(e))
    store.upsert({**d, "detail_ok": 1, **({"country_code": r["country_code"]} if r else {})})
    return store.get(slug)


@app.get("/search", summary="Búsqueda en vivo en rally-maps (rallies y tramos, máx. 50)")
def search(q: str = Query(..., min_length=2)):
    try:
        return client().search(q)
    except WafChallenge as e:
        raise HTTPException(503, str(e))


@app.get("/facets", summary="Países, años y categorías disponibles en la caché")
def facets():
    return store.facets()
