# Integración con Earth.Raid (seleccionar rally → evento importado)

Flujo completo:

```
Mod (UI)                          API local (127.0.0.1:8000)              rally-maps.com
────────                          ──────────────────────────              ──────────────
posición jugador ──► GET /rallies/nearby?lat&lon ──► caché SQLite
filtros          ──► GET /rallies?country&year&category
selecciona rally ──► POST /rallies/{slug}/export ──► ¿en kmz_cache? ──no──► Chromium abre la ficha,
                                                     │                      lee los tramos del mapa
                                                     ▼
             crea settings/earthRaid/import/{slug}/   ◄── responde {folder, files, event, tracks...}
                    ├─ {slug}.kmz   tramos, salida/meta, zonas
                    ├─ logo.jpg     imagen de la ficha de rally-maps
                    └─ event.json   nombre, país, campeonato, superficie, fechas, descripción
                                                     ▼
                      Earth.Raid: «Volver a importar todo» (o recarga automática)
```

## Arranque
```bat
set RALLYMAPS_EXPORT_DIR=C:\Users\TU_USUARIO\AppData\Local\BeamNG\BeamNG.drive\current\settings\earthRaid\import
uvicorn rallymaps_api.server:app --host 127.0.0.1 --port 8000
```
La primera vez que se pide un rally tarda ~5-15 s (abre la página); después sale de `kmz_cache/` al instante.

## Llamadas desde la UI del mod (JavaScript, app de interfaz de BeamNG)
```js
const API = "http://127.0.0.1:8000";

// 1) Rallies cerca del jugador (lat/lon reales del mapa que estés usando)
const near = await (await fetch(`${API}/rallies/nearby?lat=${lat}&lon=${lon}&radius_km=200`)).json();
// near.items -> [{slug, name, year, country, date_start, distance_km, championships, ...}]

// 2) Filtros
const list = await (await fetch(`${API}/rallies?country=ES&year=2026&category=S-CER`)).json();

// 3) Al seleccionar un rally: generar el KMZ en la carpeta de beamng.earth
const r = await fetch(`${API}/rallies/${encodeURIComponent(slug)}/export?zones=true&spectators=false`,
                      { method: "POST" });
if (r.ok) {
  const info = await r.json();      // {folder, files, event, tracks, points, zones}
  // aquí, lo mismo que hace tu botón «Volver a importar todo», y abrir el evento
  console.log(`Evento listo en ${info.folder} (${info.tracks} tramos)`);
} else if (r.status === 404) {
  // el rally aún no tiene tramos publicados en rally-maps
} else if (r.status === 503) {
  // la web no cargó: reiniciar la API con RALLYMAPS_HEADLESS=0 y pasar la verificación
}
```
Si prefieres recibir el archivo en el mod en vez de en una carpeta: `GET /rallies/{slug}/download?format=kmz` (cabeceras `X-Tracks`, `X-Points`, `X-Zones`).

Para enseñar los tramos antes de generar: `GET /rallies/{slug}/stages` → nombre, tipo (stage/zone), nº de puntos y coordenada de salida.

Vista previa de la ficha sin escribir nada: `GET /rallies/{slug}/event`.

## event.json
Lo que rally-maps no publica (ciudad, región) se deja fuera para que Earth.Raid lo deduzca. La superficie sólo se escribe si aparece en las etiquetas o nombres de tramos; si no, el mod usa «Automática (por los nombres)».

**Las claves son provisionales** (`name, country, city, region, championship, organizer, type, surface, link, dataSource, description, dateStart, dateEnd`). Si las de tu mod son otras, no hace falta tocar código: crea `event_keys.json` y arranca con `RALLYMAPS_EVENT_KEYS=event_keys.json`:
```json
{"name": "nombre", "country": "pais", "championship": "campeonato", "dataSource": null}
```
(`null` = no escribir ese campo.)

## Opciones del archivo
| Parámetro | Por defecto | Qué hace |
|---|---|---|
| `format` | `kmz` | sólo en `/download`: `kmz`, `kml` o `gpx` |
| `zones` | `true` | asistencias, parques, reagrupamientos y podio |
| `spectators` | `false` | zonas de público (pueden ser 20-40 por tramo) |
| `refresh` | `false` | vuelve a descargar de la web ignorando la caché |

Contenido: igual que el marcador «🏁 Exportar Rally» (tramos con salida y meta, sin altitud ni enlaces). El marcador sigue sirviendo como alternativa manual.
