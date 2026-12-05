# Privacidad · Earth.Raid Online

*English below.*

Earth.Raid Online es opcional: **mientras el ajuste «Online» esté apagado en el juego, no se conecta ni se envía nada.**

## Qué se envía al servidor (con Online encendido)
| Para qué | Qué |
|---|---|
| Comprobar que el servidor responde | Nada personal (una petición cada minuto). |
| Rallies cercanos | Tu posición en el mapa **redondeada a unos 10 km**. |
| Buscador | El texto y los filtros que eliges. |
| Descargar un rally | El nombre (id) del rally. |
| Clasificaciones (solo si te pones un apodo) | El **apodo** que eliges; el tramo; tu tiempo, sanciones y parcial; el coche y su configuración; si es Stock u Open; si corriste en modo hardcore; la versión del mod; y la **traza de la pasada** (un punto cada ~50 m con su hora, **solo dentro del tramo**, para comprobar que el tiempo es real). |

No se envía tu nombre, tu correo, tu cuenta de Steam o de BeamNG, ni datos de tu PC.

## Tu identidad
Al ponerte un apodo, el servidor crea un **id al azar** y una **clave secreta** que solo se guarda en tu PC
(`%USERPROFILE%\.earth_raid_online\player.json`). El servidor guarda solo la huella (hash) de la clave. Quien no tenga
ese archivo no puede enviar tiempos en tu nombre. El juego nunca ve la clave.

## Qué se guarda y quién lo ve
- **Público:** tu apodo, tus mejores tiempos por tramo, el coche y la fecha, en la tabla del tramo.
- **Solo para el administrador:** la traza de cada pasada y los motivos si una pasada queda provisional o no válida.
- El servidor funciona en Cloudflare. Cloudflare procesa tu dirección IP para entregar las respuestas; Earth.Raid no la
  guarda.

## Borrar tus datos
En el juego, **Ajustes → Online → Borrar mis datos online**, borra tu apodo y todas tus pasadas del servidor y la
clave de tu PC. También puedes pedirlo abriendo un *issue* en este repositorio (sin poner datos personales).

---

# Privacy · Earth.Raid Online

Earth.Raid Online is optional: **while the in-game "Online" setting is off, nothing connects and nothing is sent.**

With Online on: a health check every minute; your map position **rounded to ~10 km** for nearby rallies; your searches
and filters; the id of the rally you download; and, **only if you set a nickname**, for leaderboards: your nickname,
the stage, your time, penalties and split, your car and config, Stock/Open class, hardcore mode, mod version and the
**run trace** (a point every ~50 m with its time, **inside the stage only**, to check the time is real).

No name, email, Steam/BeamNG account or PC data. Your identity is a random id plus a secret key stored only on your PC
(`%USERPROFILE%\.earth_raid_online\player.json`); the server keeps only its hash. Public: nickname, best times, car and
date. Admin only: traces and the reasons a run was flagged. Cloudflare processes your IP to serve responses; Earth.Raid
does not store it. Delete everything from the game (**Settings → Online → Delete my online data**) or by opening an
issue here.
