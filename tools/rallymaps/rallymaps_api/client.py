"""Cliente para los 3 orígenes de datos de rally-maps.com.

Endpoints descubiertos (ver docs/ENDPOINTS.md):
  GET  /database                              -> HTML, todos los rallies por país
  GET  /{slug}                                -> HTML, ficha del rally
  POST /rm2/rest/geodata/search/rally         -> JSON, búsqueda (máx. 50) con bbox
"""
from __future__ import annotations

import time
from urllib.parse import quote

import httpx

from .parsers import parse_database, parse_rally_page

BASE = "https://www.rally-maps.com"
UA = "rallymaps-api/0.1 (+uso personal; contacto: tu-email)"


class WafChallenge(RuntimeError):
    """El WAF (SafeLine) respondió con un reto JS (HTTP 468)."""


class RallyMapsClient:
    def __init__(self, min_interval: float = 1.5, timeout: float = 20.0,
                 user_agent: str = UA):
        self.min_interval = min_interval
        self._last = 0.0
        self.http = httpx.Client(base_url=BASE, timeout=timeout, follow_redirects=True,
                                 headers={"User-Agent": user_agent})

    # -- transporte (sobrescribible: ver PlaywrightClient) -------------------
    def _throttle(self):
        wait = self.min_interval - (time.monotonic() - self._last)
        if wait > 0:
            time.sleep(wait)
        self._last = time.monotonic()

    def _get(self, path: str) -> str:
        self._throttle()
        r = self.http.get(path)
        self._check(r.status_code)
        r.raise_for_status()
        return r.text

    def _post_form(self, path: str, data: dict) -> list | dict:
        self._throttle()
        r = self.http.post(path, data=data, headers={
            "X-Requested-With": "XMLHttpRequest", "Accept": "application/json"})
        self._check(r.status_code)
        r.raise_for_status()
        return r.json()

    @staticmethod
    def _check(status: int):
        if status == 468:
            raise WafChallenge(
                "rally-maps.com pide verificación de navegador (WAF). "
                "Usa el backend Playwright (--browser) o reduce la frecuencia.")

    # -- API ------------------------------------------------------------------
    def search(self, query: str) -> list[dict]:
        """Búsqueda de rallies y tramos. Devuelve hasta 50 resultados con bbox."""
        res = self._post_form("/rm2/rest/geodata/search/rally", {"query": query})
        for r in res:
            bb = (r.get("bounds") or {}).get("bbox")
            if bb and len(bb) == 4:  # [minLon, minLat, maxLon, maxLat]
                r["center"] = {"lat": (bb[1] + bb[3]) / 2, "lon": (bb[0] + bb[2]) / 2}
        return res

    def database(self) -> list[dict]:
        return parse_database(self._get("/database"))

    def rally(self, slug: str) -> dict:
        return parse_rally_page(self._get("/" + quote(slug, safe="/-_.~")), slug)

    def locate(self, slug: str, name: str | None, year: int | None) -> dict | None:
        """Obtiene el bbox de un rally buscando por nombre y casando el databaseLink."""
        q = f"{name} {year}" if name and year else (name or slug.replace("-", " "))
        for r in self.search(q):
            link = (r.get("databaseLink") or "").lstrip("/")
            if link.lower() == slug.lower() and not r.get("ssname"):
                return r
        return None

    def close(self):
        self.http.close()


class PlaywrightClient(RallyMapsClient):
    """Usa un navegador real (con ventana). Si el WAF muestra su comprobación,
    la resuelves tú en la ventana una vez y el resto de peticiones reutiliza la sesión."""

    def __init__(self, profile_dir: str = ".rallymaps-browser", **kw):
        super().__init__(**kw)
        from playwright.sync_api import sync_playwright
        self._pw = sync_playwright().start()
        self.ctx = self._pw.chromium.launch_persistent_context(profile_dir, headless=False)
        self.page = self.ctx.pages[0] if self.ctx.pages else self.ctx.new_page()
        self.page.goto(BASE + "/map")
        input("Si ves una verificación en la ventana, complétala y pulsa Enter aquí... ")

    def _get(self, path):
        self._throttle()
        r = self.ctx.request.get(BASE + path)
        self._check(r.status)
        return r.text()

    def _post_form(self, path, data):
        self._throttle()
        r = self.ctx.request.post(BASE + path, form=data, headers={
            "X-Requested-With": "XMLHttpRequest", "Accept": "application/json"})
        self._check(r.status)
        return r.json()

    def close(self):
        self.ctx.close()
        self._pw.stop()
