# Earth.Raid Online

Rallies de rally-maps, descarga de KMZ y leaderboard para Earth.Raid. Plan: `claude/plan-earth-raid-online.md` (Proyecto).

```
Mod (earthRaid/online.lua) --TCP 127.0.0.1:47830, una línea JSON--> companion (earth_raid_online.py) --HTTPS--> Worker (Cloudflare)
```

El Lua del juego no puede salir a internet (sondas en BeamNG 0.40.6, 4-dic-2026: `connect restricted` fuera de
localhost/LAN/beamng.com/OSM, sin TLS; el `fetch` del menú también está bloqueado). Por eso el companion.
Esta carpeta NO entra en el zip del mod (`tools/package.sh` solo empaqueta las carpetas del mod).

| Carpeta | Qué es |
|---|---|
| `companion/` | `earth_raid_online.py`: un archivo, solo biblioteca estándar. Lo ejecuta BeamNG.Earth como add-on `companion`. |
| `addon/` | Lo que va en el repo de release `Earth-Raid/Earth.Raid-Online` (con el `.py` como único asset de cada release). |
| `worker/` | El servidor: Cloudflare Worker + D1 (`schema.sql`). |
| `tools/` | `upload_packs.py`: sube nuestros paquetes al servidor. |

## Estado (F2a, 4-dic-2026)
- Companion 0.2.0: `hello`, `ping` y, para el menú, `rallies.near` {lat, lon, km, limit}, `rallies.search` {q, country,
  year, surface, type, playable, limit, offset}, `rallies.facets`, `rally.get` {rally} y `rally.package` {rally} (evento
  completo + logo en base64; copia en disco para reinstalar sin conexión). Ojo: el rally va en `rally`, porque `id` es el
  número de la petición. La posición de «cercanos» sale redondeada a 0,1°.
- Worker 0.2.0 con D1 (`schema.sql`): `GET /v1/rallies/near|search|facets`, `/v1/rally/<id>`, `/v1/rally/<id>/package`;
  administración con token: `POST /v1/admin/rallies`, `DELETE /v1/admin/rally/<id>`.
- Fuentes: solo `SOURCES` de `wrangler.toml` (ahora `earthraid`). **rally-maps (`rallymaps`) no se activa hasta tener su
  permiso por escrito**: aunque se subieran datos suyos, el Worker no los sirve.
- `tools/upload_packs.py`: sube los paquetes de `earthRaid/packs/` (token en `EARTH_RAID_ADMIN_TOKEN`).
- Mod: ajuste **Online** en Ajustes (F1).
- **F2b (mod, 4-dic-2026):** botón **🌐 Online** en la cabecera del catálogo (solo con Online activado). Ventana «Rallies
  online»: búsqueda, filtros del servidor (país, año, superficie, tipo), «Cerca de ti» (posición del mapa → `rallies.near`),
  «Solo instalables» y «En este PC». **Instalar / Actualizar / Quitar**: el paquete se escribe en
  `settings/earthRaid/packs/online/<id>/` (`index.json` + `events/<id>.json` + logo) y el catálogo lo lee como un paquete
  más; un evento que ya trae el mod no se instala encima. Lua: `uiOnlineQuery`, `uiOnlineInstall`, `uiOnlineRemove`
  (`main.lua`), respuestas a la página por `EarthRaidOnline`. «Actividades cercanas» (F2c) va después.

## Probar en local (sin Cloudflare)
```
cd online/worker && npm install
echo 'ADMIN_TOKEN="pruebas-local-0123456789abcdef"' > .dev.vars
npx wrangler d1 execute earth-raid-online --local --file=schema.sql
npx wrangler dev --local --port 8787
EARTH_RAID_ADMIN_TOKEN=pruebas-local-0123456789abcdef python ../tools/upload_packs.py --server http://localhost:8787
python ../companion/earth_raid_online.py --server http://localhost:8787
```

## Versiones (6-dic-2026)
El companion y el Worker llevan **siempre el mismo número** (desde la 0.6.0): un cambio en cualquiera de los dos sube la
versión de ambos y la release del companion se llama igual (`v0.6.0`). El mod no lleva número propio de online.

## Publicar el Worker (cuenta de Cloudflare del dueño)
Desde `online/worker/`:
Desplegado en la cuenta de Cloudflare del mod: `https://earth-raid-online.beamng-earth-raid.workers.dev` (es el `DEFAULT_SERVER`). Para redesplegar desde aquí:
1. `npm install` y `npx wrangler login`
2. `npx wrangler deploy` → imprime `https://earth-raid-online.<cuenta>.workers.dev`
3. Comprobar: abrir `<dirección>/v1/health` → `{"ok":true,...}`
4. Poner esa dirección en `DEFAULT_SERVER` de `earth_raid_online.py` (o `--server`).

Antes del primer despliegue de F2: crear la D1, pegar su `database_id` en `wrangler.toml`, aplicar `schema.sql` con
`--remote`, guardar `ADMIN_TOKEN` con `npx wrangler secret put ADMIN_TOKEN` y subir los paquetes con `tools/upload_packs.py`.

## Probar el companion en el PC (sin release)
- A mano: `python earth_raid_online.py --server https://earth-raid-online.<cuenta>.workers.dev` y dejarlo abierto.
- Como add-on local de BeamNG.Earth: añadir en `%LOCALAPPDATA%\beamng-earth\addons\local.json` una entrada `kind: "companion"`
  con la ruta local del `.py` y `run: { "port": 47830 }`, reiniciar BeamNG.Earth y pulsar **Start** en Add-ons.
- En el juego: Esc → Earth.Raid → Ajustes → **Online**. Estado esperado: «Conectado».

## Release del companion (automática desde el 6-dic-2026)
Se sube `earth_raid_online.py` (y `RELEASE_NOTES.md`) a la rama **`release`** de `Earth-Raid/Earth.Raid-Online`; el workflow
`.github/workflows/release.yml` crea la release `v<VERSION>` (completa, el .py como único asset) si esa etiqueta no existe.
`main` no se toca. Desde la sesión de Claude no se pueden crear releases por la API ni empujar a `main` de ese repo.

## Release del companion (manual, histórico)
Repo con `addon/README`, `addon/beamngEarth_addon.json` y LICENSE; cada release completa (no pre-release) lleva un único
asset: `earth_raid_online.py`. Los jugadores: Add-ons → Add from GitHub → `Earth-Raid/Earth.Raid-Online` → Install → Start
(+ «Start with BeamNG.Earth»).

Créditos: la idea del companion viene de Earth Rally de DeRamp (MIT).

## Texto no ASCII (4-dic-2026)
El `jsonDecode` del juego no entiende los escapes `\uXXXX` (deja «u2013», «Ume\u00e5»…). `online.lua` los pasa a UTF-8
antes de decodificar (`M.unescapeU`), así que funciona con el companion 0.2.0 publicado; el companion 0.2.1 (en el repo,
sin publicar) ya manda UTF-8 directo (`ensure_ascii=False`). Probado en el juego con el servidor real: búsqueda, cerca de
ti, instalar y quitar un rally de prueba (subido y borrado del servidor), logo idéntico.

## F2c: «Actividades cercanas» y mapa grande (4-dic-2026)
`main.lua` responde al hook del juego `onGetRawPoiListForLevel`: cada rally del catálogo a menos de `POI_RADIUS_KM`
(300 km) es un punto solo del mapa grande (`bigmapMarker`, sin marcador en la carretera) en la salida de su primer tramo,
con su logo, el icono `rally` y «Earth.Raid · N tramos · km · fecha». El panel «Actividades cercanas» del menú de pausa
lo enseña con sus botones (Ver, Establecer ruta). `poiTick` mira cada 10 s si cambian los rallies cercanos y entonces
vacía `gameplay_rawPois` y la caché de `freeroam_vueBigMap` (con el mapa cerrado). No necesita el companion.

## F3: clasificaciones (desplegado 5-dic-2026)
- D1 (`schema.sql`): `stages` (salida, meta y longitud de cada tramo, se rellena al subir los paquetes), `players` (id
  público, apodo único, hash de la clave, `banned`) y `runs` (pasadas con estado ok / provisional / rejected / hidden y la traza).
- Worker 0.4.0: `POST /v1/player/register {nick}` → id + clave; `POST /v1/player/nick`, `POST /v1/player/delete`;
  `GET /v1/board?event&stage&class=stock|open` (mejor pasada por piloto; las provisionales salen marcadas y sin puesto);
  admin `GET /v1/admin/runs?status`, `POST /v1/admin/run/<id> {status}`, `POST /v1/admin/player/<id> {banned}`.
  El tramo inverso es `<id>R` (salida y meta cambiadas); circuitos `<id>@NL`.
- `POST /v1/run`, **validación automática sin revisión manual** (0.4.0):
  - `rejected` (imposible, no se publica): total ≠ tiempo + penalización, media > 60 m/s, sin traza, saltos > 400 m o
    > 90 m/s, salida o meta a > 600 m, recorrido < 60 % o > 200 % del tramo, duración de la traza ≠ tiempo.
  - `provisional` (en la tabla marcada, sin puesto): más de un 15 % mejor que el récord confirmado con ≥ 3 pilotos.
    Se confirma sola si el mismo piloto repite un tiempo a ±3 % o si otro piloto confirmado anda a ≤ 5 %.
  - `ok`: el resto. Salida de emergencia: bloquear un piloto (`banned`) oculta todas sus pasadas.
- Worker 0.5.0 (5-dic): **sesiones de evento** (`run.session`, `[a-z0-9._-]{3,64}`; columna `runs.session`, índice
  `runs_session`). `GET /v1/board?...&session=<id>` da la tabla de esa sesión; sin `session`, la general (incluye todas).
  La respuesta trae `stages`: los tramos del evento con tiempos en esa clase (también `R` y `@NL`) para el selector.
  El companion pasa `session` a `board.get` desde la 0.4.0 (en el repo; la 0.3.0 ya envía la sesión de cada pasada).
- Companion 0.3.0: `player.get`, `player.nick` (registra la primera vez), `player.delete`, `run.submit` (sin conexión
  queda en `pending.json` y se reenvía), `board.get` (marca tus filas con `me`). La clave solo vive en `player.json`.
- Privacidad: `PRIVACY.md` (también en Earth.Raid-Online).
- Probado en local (wrangler dev + D1): pasada buena, clave falsa, media imposible, atajo, inverso, tramo inexistente,
  apodo repetido, Stock/Open, borrar datos, cola sin conexión.
- Desplegar: aplicar las tablas nuevas de `schema.sql` en la D1, pegar el Worker 0.3.0, volver a subir los paquetes
  (rellena `stages`) y publicar el companion v0.3.0.
