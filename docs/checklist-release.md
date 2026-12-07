# Lista antes de pasar beta a estable (7-dic-2026)

Automático (workflow, `tools/ci_check.sh`): sintaxis Lua y Vue, JSON, contenido del zip (coche, previews, créditos), versión y bloqueos.

A mano (Claude, en el PC del usuario):
1. PC = repo (SHA-256 de .lua/.vue/.js/.json/.jbeam/.pc) y `load(readFile())` de los Lua en el juego.
2. Diseño de pegatinas del usuario copiado al `stickers.json` del mod si cambió.
3. Piezas de las `.pc` solo del juego o del mod (`FS:getFileRealPath`); nada copiado de otros mods; créditos al día.
4. Previews del selector al día (`util_screenshotCreator_currentConfigThumbnail` en `showroom_v2_lighting_simple`).
5. Servidor y companion con el mismo número; el companion nuevo publicado (rama `release`) si cambió.

Probadores (`docs/PROBADORES.md`): 3–5 respuestas con la lista marcada y sin fallos graves abiertos.

Usuario: «publica».
