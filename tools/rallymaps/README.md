# Rally-Maps API (no oficial) — herramienta local de Earth.Raid

> **Solo para tu PC, no va en el mod.** Usa los datos públicos de rally-maps.com para uso personal: genera la carpeta
> del rally en `settings/earthRaid/import/` y el mod la importa. Hasta tener el permiso de rally-maps, nada de lo que
> genera se publica (el servidor de Earth.Raid Online solo sirve `SOURCES=earthraid`).
> Arranque en Windows: `arrancar_rallymaps.bat` (instala lo necesario la primera vez). El `event.json` sale ya en el
> formato del mod (4-dic-2026): `dates` "AAAA-MM-DD/AAAA-MM-DD", `source`, `short`, superficie `asphalt|gravel|snow`,
> tipo `rally`, país ISO en minúscula.

API propia sobre los datos públicos de rally-maps.com:
- **Rallies cercanos** a la posición del jugador (lat/lon + radio).
- **Filtros** por país, año, categoría (campeonato) y nombre.
- **Búsqueda en vivo** de rallies y tramos.
- **KMZ / KML / GPX de cada rally** (tramos, salida/meta, zonas), listo para beamng.earth. Integración con el mod: `docs/MOD.md`.

Funciona con una **caché SQLite local**: se indexa una vez (por países, despacio) y luego la API responde sin tocar la web.

## Instalación
```bash
pip install -r requirements.txt
playwright install chromium        # necesario para generar los KMZ
```

## 1) Indexar (por partes)
```bash
python -m rallymaps_api.indexer --countries ES,PT            # ~800 fichas, ~40 min a 1,5 s/petición
python -m rallymaps_api.indexer --countries ES --years 2025,2026 --editions   # + ediciones antiguas
python -m rallymaps_api.indexer --countries ES --browser      # si recibes HTTP 468
```
Es incremental: si lo cortas, al relanzarlo sigue donde lo dejó.

## 2) Servir
```bash
set RALLYMAPS_EXPORT_DIR=...\BeamNG.drive\current\settings\earthRaid\import
uvicorn rallymaps_api.server:app --host 127.0.0.1    # docs: http://127.0.0.1:8000/docs
```

| Endpoint | Ejemplo |
|---|---|
| `GET /rallies/nearby` | `/rallies/nearby?lat=37.17&lon=-3.60&radius_km=150&upcoming=true` |
| `GET /rallies` | `/rallies?country=ES&year=2026&category=S-CER` |
| `GET /rallies/{slug}` | `/rallies/Rallye-Sierra-Morena-2024` (`?refresh=true` la vuelve a pedir) |
| `GET /search` | `/search?q=Sierra Morena` (en vivo, incluye tramos) |
| `GET /facets` | países, años y categorías disponibles |
| `GET /rallies/{slug}/stages` | tramos y zonas del rally |
| `GET /rallies/{slug}/download` | descarga `?format=kmz\|kml\|gpx&zones=true&spectators=false` |
| `GET /rallies/{slug}/event` | vista previa del `event.json` |
| `POST /rallies/{slug}/export` | crea la carpeta del evento (KMZ + logo + event.json) en `RALLYMAPS_EXPORT_DIR` |

Cada rally incluye: `name, year, country_code, date_start, date_end, length_km, championships[], lat, lon, bbox, url` (+ `distance_km` en nearby).

## Usar reverse-api-engineer para descubrir más peticiones
Las peticiones ya están documentadas en `docs/ENDPOINTS.md`. Para revisar otras secciones (p. ej. tramos, horarios) con la herramienta:
```bash
uv tool install "reverse-api-engineer[manual]" && playwright install chromium
# Modo agente (necesita API key) — captura HAR y genera cliente:
reverse-api-engineer agent --url https://www.rally-maps.com/Rallye-Sierra-Morena-2024 \
  --prompt "capture the requests that load special stage geometry and itinerary times" --json
# Regenerar el cliente en Python desde una captura previa:
reverse-api-engineer engineer <run_id>
```
Usa el proveedor `auto` (Playwright) si quieres que se guarde el HAR; `chrome-mcp` usa tu Chrome pero no guarda HAR.

## Buen uso
Es una web mantenida por voluntarios: respeta el ritmo por defecto (1,5 s), cachea y no la redistribuyas en masa. Para un uso público o comercial, pide permiso a Rally-Maps (contacto en la web).
