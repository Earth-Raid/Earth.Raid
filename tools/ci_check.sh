#!/usr/bin/env sh
# Comprobaciones antes de publicar (7-dic-2026). Las ejecuta el workflow de release antes de empaquetar y se pueden
# lanzar a mano: `sh tools/ci_check.sh`. Si algo falla, sale con error y no se publica nada.
#  1. Sintaxis de todos los Lua (LuaJIT, el del juego).
#  2. Sintaxis de los Vue del menú (compilador de Vue 3).
#  3. JSON válidos (los prefabs del juego van un objeto por línea y se comprueban línea a línea).
#  4. El zip: lleva el coche, la interfaz, los créditos, y nada de herramientas ni restos.
#  5. Bloqueos (tools/check_locks.sh).
set -e
cd "$(dirname "$0")/.."
fail=0
say() { printf '%s\n' "$*"; }

say "== 1. Lua"
if command -v luajit >/dev/null 2>&1; then
  for f in $(git ls-files '*.lua'); do
    luajit -b "$f" /dev/null 2>/tmp/lua_err || { say "  ERROR $f: $(cat /tmp/lua_err)"; fail=1; }
  done
elif [ -d /tmp/ercheck/node_modules/luaparse ]; then
  NODE_PATH=/tmp/ercheck/node_modules node -e '
    const lp = require("luaparse"), fs = require("fs"); let bad = 0
    for (const f of process.argv.slice(1)) {
      try { lp.parse(fs.readFileSync(f, "utf8"), { luaVersion: "LuaJIT" }) } catch (e) { bad = 1; console.log("  ERROR " + f + ": " + e.message) }
    }
    process.exit(bad)' $(git ls-files '*.lua') || fail=1
else
  say "  (sin luajit ni luaparse: se salta)"
fi

say "== 2. Vue"
if command -v node >/dev/null 2>&1 && [ -d /tmp/ercheck/node_modules/@vue/compiler-sfc ]; then
  NODE_PATH=/tmp/ercheck/node_modules node -e '
    const { parse, compileScript } = require("@vue/compiler-sfc"); const fs = require("fs"); let bad = 0
    for (const f of process.argv.slice(1)) {
      try {
        const { descriptor, errors } = parse(fs.readFileSync(f, "utf8"), { filename: f })
        if (errors.length) throw errors[0]
        compileScript(descriptor, { id: "x", inlineTemplate: true })
      } catch (e) { bad = 1; console.log("  ERROR " + f + ": " + (e.message || e)) }
    }
    process.exit(bad)' $(git ls-files '*.vue') || fail=1
else
  say "  (sin @vue/compiler-sfc en /tmp/ercheck: se salta)"
fi

say "== 3. JSON"
python3 - <<'EOF' || fail=1
import json, subprocess, sys
bad = 0
for f in subprocess.check_output(['git', 'ls-files', '*.json']).decode().split():
    t = open(f, encoding='utf-8-sig').read()
    try:
        json.loads(t)
    except Exception as e:
        if f.endswith('.prefab.json') or f.startswith('tools/reference/'):
            for i, line in enumerate(t.splitlines(), 1):
                if line.strip():
                    try: json.loads(line)
                    except Exception as e2: print(f'  ERROR {f}:{i}: {e2}'); bad = 1; break
        else:
            print(f'  ERROR {f}: {e}'); bad = 1
sys.exit(bad)
EOF

say "== 4. Contenido del zip"
sh tools/package.sh /tmp/ci_check.zip >/dev/null
L=$(unzip -l /tmp/ci_check.zip)
for need in lua/ge/extensions/earthRaid/main.lua ui/ui-vue/mods/earthRaid/index.js scripts/earth_raid/modScript.lua \
            vehicles/sunburst2/earthraid_asfalto.pc vehicles/sunburst2/earthraid/stickers.json \
            vehicles/common/earthraid_sunstrip/earthraid_sunstrip.jbeam earthRaid/index.json levels/beamng_earth/groundModels/earthraid.json \
            earthRaid/flags/LICENSE-flag-icons.txt art/earthRaid/brand/fonts/OFL.txt CREDITS.md LICENSE mod_info/earthraid/info.json; do
  printf '%s' "$L" | grep -q " $need\$" || { say "  FALTA en el zip: $need"; fail=1; }
done
for c in asfalto tierra invierno nieve hielo; do
  printf '%s' "$L" | grep -q " vehicles/sunburst2/earthraid_$c.jpg\$" || { say "  FALTA la preview de $c"; fail=1; }
done
bad=$(printf '%s' "$L" | awk '{print $4}' | grep -E '(^|/)(tools|online|docs|node_modules|__pycache__)/|\.(bak|orig|tmp|log|pyc)$|~$' || true)
[ -z "$bad" ] || { say "  SOBRA en el zip:"; say "$bad"; fail=1; }
V=$(grep -oE "M.VERSION = '[0-9.]+'" lua/ge/extensions/earthRaid/main.lua | grep -oE "[0-9]+\.[0-9]+\.[0-9]+")
grep -q "\"version\": \"$V\"" mod_info/earthraid/info.json || { say "  La versión de main.lua ($V) no es la de mod_info/earthraid/info.json"; fail=1; }
rm -f /tmp/ci_check.zip

say "== 5. Bloqueos"
bash tools/check_locks.sh >/tmp/locks_out 2>&1 || { cat /tmp/locks_out; fail=1; }
tail -1 /tmp/locks_out

[ "$fail" = 0 ] && say "TODO OK" || say "HAY FALLOS: no se publica"
exit $fail
