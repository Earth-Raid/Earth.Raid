"""Tramos de un rally -> KML / KMZ / GPX (misma lógica que el marcador «Exportar Rally»).

La geometría sólo existe después de que la web ejecute su JS (va ofuscada en el HTML),
así que se abre la ficha en un Chromium controlado por Playwright y se lee del mapa Leaflet.
Los tramos extraídos se guardan en disco: cada rally se descarga una sola vez.
"""
from __future__ import annotations

import asyncio
import io
import json
import os
import re
import zipfile
from pathlib import Path
from urllib.parse import quote, urljoin
from xml.sax.saxutils import escape

from .parsers import parse_rally_page

BASE = "https://www.rally-maps.com"
EXTRACT_JS = (Path(__file__).with_name("extract_stages.js")).read_text(encoding="utf-8")
CACHE_DIR = Path(os.getenv("RALLYMAPS_KMZ_CACHE", "kmz_cache"))

SPECTATOR = re.compile(r"spectator", re.I)
START_FINISH = re.compile(r"^(start|finish)", re.I)
SS_NUM = re.compile(r"^S?SS\s*(\d+)")


class NoStages(LookupError):
    """La ficha existe pero el mapa no tiene tramos publicados (aún)."""


class BrowserBlocked(RuntimeError):
    """El mapa no llegó a cargar (WAF o cambio en la web)."""


def safe_name(slug: str) -> str:
    return re.sub(r"[^\w\-]+", "_", slug)


# --------------------------------------------------------------------------- extracción
class StageFetcher:
    """Un único Chromium compartido (asíncrono) con perfil persistente."""

    def __init__(self, headless: bool | None = None, profile_dir: str = ".rallymaps-browser",
                 timeout_ms: int = 30000, min_interval: float = 2.0):
        self.headless = (os.getenv("RALLYMAPS_HEADLESS", "1") != "0") if headless is None else headless
        self.profile_dir, self.timeout_ms, self.min_interval = profile_dir, timeout_ms, min_interval
        self._ctx = self._pw = None
        self._lock = asyncio.Lock()
        self._last = 0.0

    async def _context(self):
        if self._ctx is None:
            from playwright.async_api import async_playwright
            self._pw = await async_playwright().start()
            self._ctx = await self._pw.chromium.launch_persistent_context(
                self.profile_dir, headless=self.headless)
        return self._ctx

    async def stages(self, slug: str, refresh: bool = False) -> list[dict]:
        return (await self.bundle(slug, refresh))["stages"]

    async def bundle(self, slug: str, refresh: bool = False) -> dict:
        """Una sola carga de la ficha -> tramos + datos de la ficha + imagen del evento."""
        base = CACHE_DIR / safe_name(slug)
        f_st, f_meta = base.with_suffix(".stages.json"), base.with_suffix(".meta.json")
        if f_st.exists() and f_meta.exists() and not refresh:
            logo = next((p for p in CACHE_DIR.glob(safe_name(slug) + ".logo.*")), None)
            return {"stages": json.loads(f_st.read_text(encoding="utf-8")),
                    "meta": json.loads(f_meta.read_text(encoding="utf-8")), "logo": logo}
        async with self._lock:  # una página cada vez y con pausa: no saturar la web
            loop = asyncio.get_running_loop()
            wait = self.min_interval - (loop.time() - self._last)
            if wait > 0:
                await asyncio.sleep(wait)
            ctx = await self._context()
            page = await ctx.new_page()
            logo_bytes, logo_ext = None, None
            try:
                await page.goto(f"{BASE}/{quote(slug, safe='/-_.~')}", wait_until="domcontentloaded",
                                timeout=self.timeout_ms)
                try:
                    await page.wait_for_function(
                        "() => (window.geos||[]).some(g => g && g.geometry && g.geometry.mapObject"
                        " && g.geometry.mapObject._map)", timeout=self.timeout_ms)
                except Exception:
                    if await page.evaluate("() => !!document.querySelector('.leaflet-container')"):
                        raise NoStages(f"{slug}: el mapa no tiene tramos publicados")
                    raise BrowserBlocked(
                        f"{slug}: el mapa no cargó. Si la web pide verificación, arranca con "
                        "RALLYMAPS_HEADLESS=0 y complétala en la ventana.")
                data = await page.evaluate(EXTRACT_JS)
                meta = parse_rally_page(await page.content(), slug)
                if meta.get("image"):
                    r = await ctx.request.get(urljoin(BASE, meta["image"]))
                    ctype = r.headers.get("content-type", "")
                    if r.ok and ctype.startswith("image/"):
                        logo_bytes = await r.body()
                        logo_ext = "png" if "png" in ctype else "jpg"
            finally:
                await page.close()
                self._last = loop.time()
        if not data or not any(g["type"] == "line" for s in data for g in s["geoms"]):
            raise NoStages(f"{slug}: el mapa no tiene trazados de tramos")
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        f_st.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        f_meta.write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")
        logo = None
        if logo_bytes:
            logo = base.with_suffix(f".logo.{logo_ext}")
            logo.write_bytes(logo_bytes)
        return {"stages": data, "meta": meta, "logo": logo}

    async def close(self):
        if self._ctx:
            await self._ctx.close()
            await self._pw.stop()
            self._ctx = None


# --------------------------------------------------------------------------- formatos
def _sorted(stages):
    def key(s):
        m = SS_NUM.match(s.get("name") or "")
        return (int(m.group(1)) if m else 999, s.get("name") or "")
    return sorted(stages, key=key)


def _select(stages, spectators: bool, zones: bool):
    """Filtra igual que el marcador: tramos siempre; zonas y público opcionales."""
    for s in _sorted(stages):
        is_ss = any(g["type"] == "line" for g in s["geoms"])
        if not is_ss and not zones:
            continue
        geoms = []
        for g in s["geoms"]:
            if g["type"] == "point" and not spectators and not START_FINISH.match(g["label"]):
                continue
            if g["type"] == "polygon" and not zones:
                continue
            geoms.append(g)
        if geoms:
            yield s, geoms


def _c(coords, close=False):
    pts = coords + coords[:1] if close and coords and coords[0] != coords[-1] else coords
    return " ".join(f"{x:.6f},{y:.6f},0" for x, y in pts)


def build_kml(stages, title, spectators=False, zones=True) -> tuple[str, dict]:
    out = ['<?xml version="1.0" encoding="UTF-8"?>\n<kml xmlns="http://www.opengis.net/kml/2.2">'
           f'<Document><name>{escape(title)}</name>\n'
           '<Style id="ss"><LineStyle><color>ff0000ff</color><width>4</width></LineStyle></Style>\n'
           '<Style id="area"><LineStyle><color>ffff0000</color><width>2</width></LineStyle>'
           '<PolyStyle><color>40ff0000</color></PolyStyle></Style>\n']
    n = {"tracks": 0, "points": 0, "zones": 0}
    for s, geoms in _select(stages, spectators, zones):
        out.append(f"<Folder><name>{escape(s['name'])}</name>\n")
        for g in geoms:
            name = escape(g["label"])
            if g["type"] == "point":
                out.append(f"<Placemark><name>{name}</name><Point><coordinates>{_c(g['coords'])}"
                           "</coordinates></Point></Placemark>\n")
                n["points"] += 1
            elif g["type"] == "line":
                out.append(f"<Placemark><name>{name}</name><styleUrl>#ss</styleUrl><LineString>"
                           f"<tessellate>1</tessellate><coordinates>{_c(g['coords'])}</coordinates>"
                           "</LineString></Placemark>\n")
                n["tracks"] += 1
            else:
                out.append(f"<Placemark><name>{name}</name><styleUrl>#area</styleUrl><Polygon>"
                           f"<outerBoundaryIs><LinearRing><coordinates>{_c(g['coords'], True)}"
                           "</coordinates></LinearRing></outerBoundaryIs></Polygon></Placemark>\n")
                n["zones"] += 1
        out.append("</Folder>\n")
    out.append("</Document></kml>")
    return "".join(out), n


def build_kmz(stages, title, spectators=False, zones=True) -> tuple[bytes, dict]:
    kml, n = build_kml(stages, title, spectators, zones)
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("doc.kml", kml)
    return buf.getvalue(), n


def build_gpx(stages, title, spectators=False, zones=True) -> tuple[str, dict]:
    wpt, trk = [], []
    n = {"tracks": 0, "points": 0, "zones": 0}
    for s, geoms in _select(stages, spectators, zones):
        for g in geoms:
            name = escape(g["label"])
            if g["type"] == "line":
                pts = "".join(f'<trkpt lat="{y:.6f}" lon="{x:.6f}"/>' for x, y in g["coords"])
                trk.append(f"<trk><name>{name}</name><trkseg>{pts}</trkseg></trk>\n")
                n["tracks"] += 1
            else:  # punto o centro de la zona
                xs, ys = zip(*g["coords"])
                wpt.append(f'<wpt lat="{sum(ys)/len(ys):.6f}" lon="{sum(xs)/len(xs):.6f}">'
                           f"<name>{name}</name></wpt>\n")
                n["points" if g["type"] == "point" else "zones"] += 1
    gpx = ('<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="rallymaps-api" '
           'xmlns="http://www.topografix.com/GPX/1/1">'
           f"<metadata><name>{escape(title)}</name></metadata>\n" + "".join(wpt + trk) + "</gpx>")
    return gpx, n


def summary(stages) -> list[dict]:
    """Resumen ligero para que el mod liste los tramos sin bajar la geometría."""
    out = []
    for s in _sorted(stages):
        lines = [g for g in s["geoms"] if g["type"] == "line"]
        out.append({"id": s["id"], "name": s["name"],
                    "kind": "stage" if lines else "zone",
                    "points": sum(len(g["coords"]) for g in lines),
                    "start": next((g["coords"][0] for g in s["geoms"]
                                   if g["type"] == "point" and g["label"].lower().startswith("start")), None)})
    return out
