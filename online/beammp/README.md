# Earth.Raid · eventos online en BeamMP (fase E1)

Plugin del servidor BeamMP que organiza un evento sobre un tramo de Earth.Raid: lista de salida por orden (cada 60 s),
hora de salida de cada piloto con el reloj del servidor y tabla del evento en directo. Diseño en el doc del Proyecto
`claude/diseno-eventos-beammp.md`.

## Instalar en el servidor
1. `Resources/Server/EarthRaidEvents/main.lua` (esta carpeta). Copia `config.example.json` como `config.json` y pon en
   `admins` los nombres de BeamMP de quien puede organizar (sin `config.json`, cualquiera puede).
2. `Resources/Client/earth_raid.zip`: el zip de la última release de `Earth-Raid/Earth.Raid` (beta para probar).
3. BeamNG.Earth con su propio plugin de servidor, como ya lo tengas.
4. Reinicia el servidor. En la consola debe salir `[EarthRaidEvents] cargado (salidas cada 60 s)`.

## Usar (chat del juego)
- `/er evento <evento> <tramo> [inv]` — abre la inscripción. Los ids son los del mod, p. ej.
  `/er evento imp-rally-sweden-2027 shakedown-umea-city`.
- `/er inscribir` (cada piloto) · `/er baja`
- `/er salida [segundos]` — cierra la lista y da las horas; el primero sale a los [segundos] (120 si no se dice). A cada
  piloto se le abre el tramo y se le avisa de su hora: tiene que ir al TC y fichar; la salida es a su hora (si llega
  tarde, sale al siguiente minuto).
- `/er tabla` · `/er fin` (resultado final en el chat)

Cada tiempo va al plugin y, si el piloto tiene el companion Earth.Raid Online con apodo, también a la clasificación
online con la sesión del evento (`mp-<fecha>-<evento>`).

## Probado
En local con un servidor simulado (Lua 5.3): inscripción, horas de salida, resultados, sesión ajena ignorada,
abandono al desconectarse y resultado final.
