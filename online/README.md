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
| `worker/` | El servidor: Cloudflare Worker (+ D1 y R2 más adelante). |

## Estado (F1, 4-dic-2026)
- Companion: `hello` (versión, servidor y si responde) y `ping`.
- Mod: ajuste **Online** (apagado por defecto) en la pestaña Ajustes de Earth.Raid del menú de pausa, con el estado.
- Worker: `GET /v1/health`.

## Publicar el Worker (cuenta de Cloudflare del dueño)
Desde `online/worker/`:
Desplegado en la cuenta de Cloudflare del mod: `https://earth-raid-online.beamng-earth-raid.workers.dev` (es el `DEFAULT_SERVER`). Para redesplegar desde aquí:
1. `npm install` y `npx wrangler login`
2. `npx wrangler deploy` → imprime `https://earth-raid-online.<cuenta>.workers.dev`
3. Comprobar: abrir `<dirección>/v1/health` → `{"ok":true,...}`
4. Poner esa dirección en `DEFAULT_SERVER` de `earth_raid_online.py` (o `--server`).

D1 y R2 se activan en `wrangler.toml` cuando lleguen F2/F3.

## Probar el companion en el PC (sin release)
- A mano: `python earth_raid_online.py --server https://earth-raid-online.<cuenta>.workers.dev` y dejarlo abierto.
- Como add-on local de BeamNG.Earth: añadir en `%LOCALAPPDATA%\beamng-earth\addons\local.json` una entrada `kind: "companion"`
  con la ruta local del `.py` y `run: { "port": 47830 }`, reiniciar BeamNG.Earth y pulsar **Start** en Add-ons.
- En el juego: Esc → Earth.Raid → Ajustes → **Online**. Estado esperado: «Conectado».

## Release del companion (cuando exista el repo `Earth-Raid/Earth.Raid-Online`)
Repo con `addon/README`, `addon/beamngEarth_addon.json` y LICENSE; cada release completa (no pre-release) lleva un único
asset: `earth_raid_online.py`. Los jugadores: Add-ons → Add from GitHub → `Earth-Raid/Earth.Raid-Online` → Install → Start
(+ «Start with BeamNG.Earth»).

Créditos: la idea del companion viene de Earth Rally de DeRamp (MIT).
