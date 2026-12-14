-- Earth.Raid: puentes de madera sobre cruces sin tablero (27-nov, el usuario: «arreglar la entrada al puente del
-- shakedown; probar un puente de madera encima y si no, aplanar el montículo»).
--
-- El paquete marca cada cruce en el tramo con `woodBridges = { { la1, lo1, la2, lo2 }, ... }`: los dos puntos de la
-- orilla, a la altura del camino. Se pone un tablero de madera (36 x 5 m, 4,4 m libres entre bordillos) entre los dos,
-- inclinado para empalmar con el terreno en sus dos extremos y vigilado mientras dura el tramo (ver deckLine, 5-dic).
-- Material con groundType WOOD (suena y agarra como madera). Se quita al terminar el tramo.
local M = {}
local TAG = 'earthRaid.bridges'

M.SHAPE = '/art/earthRaid/bridge/wood_bridge.dae'
M.MATERIALS = '/art/earthRaid/bridge/main.materials.json'
M.LEN = 36          -- largo del tablero (m)
M.MAX_SPAN = 33     -- distancia máxima entre orillas: los extremos tienen que entrar en el talud
M.CLEAR_HALF = 2.2  -- media anchura libre (bordillos)
M.APPROACH = 14     -- m antes y después del tablero en los que nada se pone dentro de la anchura del puente
M.SINK = 0.08       -- (hasta el 5-dic: el tablero, por debajo de la orilla más baja; ya no se usa)
M.UNLOADED_Z = -15.9

-- Los cruces conocidos (evento/tramo), por si el paquete importado se vuelve a generar sin el campo
M.KNOWN = {
  -- Rally Sweden: shakedown de Umeå, el arroyo a 1,6 km (estribo de hormigón sin tablero, montículo en la entrada)
  ['imp-rally-sweden-2027/shakedown-umea-city'] = { { 63.8273566, 20.2122283, 63.8272733, 20.2128527 } },
}

local list, objs, matsLoaded = {}, {}, false
local serialR = 0

local function api() return rawget(_G, 'beamngEarth_api') end

-- `defs`: la lista del paquete. Calcula ya el centro y la dirección (no hace falta terreno), para que el resto del
-- montaje (bidones de pathgen) sepa dónde va el puente aunque aún no esté puesto
function M.set(defs)
  M.clear()
  local a = api()
  if type(defs) ~= 'table' or not a then return end
  for i, d in ipairs(defs) do
    local x1, y1 = a.toGame(d[1], d[2])
    local x2, y2 = a.toGame(d[3], d[4])
    if x1 and x2 then
      local span = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
      if span > M.MAX_SPAN then log('W', TAG, ('bridge %d: %.0f m between the banks, longer than the deck'):format(i, span)) end
      list[#list + 1] = { i = i, a = vec3(x1, y1, 0), b = vec3(x2, y2, 0), c = vec3((x1 + x2) / 2, (y1 + y2) / 2, 0),
        dir = vec3(x2 - x1, y2 - y1, 0):normalized(), span = span }
    end
  end
end

-- posición respecto a un puente: (a lo largo desde el centro, de lado) o nil si no hay ninguno cerca
function M.near(x, y, extra)
  for _, b in ipairs(list) do
    local dx, dy = x - b.c.x, y - b.c.y
    local s = dx * b.dir.x + dy * b.dir.y
    local l = -dx * b.dir.y + dy * b.dir.x
    if math.abs(s) <= M.LEN / 2 + (extra or M.APPROACH) and math.abs(l) <= M.CLEAR_HALF + 1.5 then return b, s, l end
  end
end

-- un objeto que iba a quedar dentro del paso del puente (o de su entrada), fuera de él: a 0,7 m del bordillo
function M.pushOut(x, y)
  local b, _, l = M.near(x, y)
  if not b then return x, y, false end
  local side = vec3(-b.dir.y, b.dir.x, 0)
  local want = (l >= 0 and 1 or -1) * (M.CLEAR_HALF + 0.7)
  return x + side.x * (want - l), y + side.y * (want - l), true
end

-- (27-nov, el usuario: «a la salida del puente hay un resalto; allánalo un poco y haz un camino levantándolo con un
-- montículo de 0,5 a 1 m como mucho, para no tocar el suelo de Earth») sin editar el terreno: una rampa de placas de
-- nieve compacta (la malla del hielo, 6 m de ancho, tramos de RAMP_SEG m inclinados) que sale del tablero y va por encima
-- del terreno hasta juntarse con él. El perfil es la envolvente superior (casco convexo por arriba) del terreno más alto
-- en el ancho del camino: nunca queda por debajo del suelo y no hace escalones. Si para eso tuviera que subir más de
-- RAMP_MAX_RAISE m sobre el terreno, ese lado no se hace. MARK:bridge-ramp-v1
M.RAMPS = false
M.RAMP_SHAPE = '/art/earthRaid/ice/ice_slab.dae'
M.RAMP_MATS = '/art/earthRaid/ice/main.materials.json'
M.RAMP_W, M.RAMP_FROM, M.RAMP_LEN, M.RAMP_SEG, M.RAMP_MAX_RAISE = 5, 10, 40, 2.5, 1.1
local function addPlate(x, y, z, fx, fy, fz, len)
  local ok, o = pcall(function()
    local s = createObject('TSStatic')
    s:setField('shapeName', 0, require('earthRaid/props').shapePath(M.RAMP_SHAPE))
    s:setField('collisionType', 0, 'Visible Mesh')
    s:setField('decalType', 0, 'Visible Mesh')
    s:setField('canSave', 0, '0')
    local q = quatFromDir(vec3(fx, fy, fz):normalized(), vec3(0, 0, 1))
    local m = QuatF(q.x, q.y, q.z, q.w):getMatrix()
    m:setPosition(vec3(x, y, z))
    s:setTransform(m)
    s.scale = vec3(M.RAMP_W / 20, (len + 0.15) / 20, 1)
    serialR = (serialR or 0) + 1
    s:registerObject(('earthRaid_bridgeramp_%d_%d'):format(serialR, os.time()))
    if scenetree.MissionGroup then scenetree.MissionGroup:addObject(s) end
    return s
  end)
  if ok and o then objs[#objs + 1] = o return true end
  return false
end
local function ramps(b)
  local th = core_terrain.getTerrainHeight
  pcall(loadJsonMaterialsFile, M.RAMP_MATS)
  local side = vec3(-b.dir.y, b.dir.x, 0)
  local made = 0
  for _, sg in ipairs({ 1, -1 }) do
    -- el terreno más alto en el ancho del camino, cada 2 m
    local pts = { { M.RAMP_FROM, b.z } }
    local ok = true
    local low = {}
    for s = M.RAMP_FROM + 2, M.RAMP_FROM + M.RAMP_LEN, 2 do
      local hi, lo = -1e9, 1e9
      for _, l in ipairs({ -M.RAMP_W / 2, -M.RAMP_W / 4, 0, M.RAMP_W / 4, M.RAMP_W / 2 }) do
        local p = b.c + b.dir * (s * sg) + side * l
        local z = th(vec3(p.x, p.y, 0))
        if not z or z <= M.UNLOADED_Z then ok = false break end
        hi, lo = math.max(hi, z), math.min(lo, z)
      end
      if not ok then break end
      pts[#pts + 1] = { s, hi + 0.03 }
      low[s] = lo
    end
    if ok and #pts > 3 then
      -- casco convexo por arriba desde el tablero
      local hull, i = { pts[1] }, 1
      while i < #pts do
        local a, bestJ, bestK = pts[i], nil, -1e9
        for j = i + 1, #pts do
          local k = (pts[j][2] - a[2]) / (pts[j][1] - a[1])
          if k >= bestK then bestK, bestJ = k, j end
        end
        hull[#hull + 1] = pts[bestJ]
        i = bestJ
      end
      -- ¿cuánto sube sobre el terreno? (lo más bajo del ancho)
      local raise = 0
      for _, p in ipairs(pts) do
        local hz
        for h = 1, #hull - 1 do
          if p[1] >= hull[h][1] and p[1] <= hull[h + 1][1] then
            hz = hull[h][2] + (hull[h + 1][2] - hull[h][2]) * (p[1] - hull[h][1]) / (hull[h + 1][1] - hull[h][1])
            break
          end
        end
        -- (sobre el tablero no cuenta: debajo está la madera, no el suelo)
        if hz and low[p[1]] and p[1] > M.LEN / 2 then raise = math.max(raise, hz - low[p[1]]) end
      end
      if raise > M.RAMP_MAX_RAISE then
        log('W', TAG, ('bridge %d: ramp on side %d would rise %.1f m over the ground: not made'):format(b.i, sg, raise))
      else
        -- las placas, a lo largo del casco (tramos de RAMP_SEG m como mucho)
        for h = 1, #hull - 1 do
          local s0, z0, s1, z1 = hull[h][1], hull[h][2], hull[h + 1][1], hull[h + 1][2]
          local n = math.max(1, math.ceil((s1 - s0) / M.RAMP_SEG))
          for q = 0, n - 1 do
            local sa, sb = s0 + (s1 - s0) * q / n, s0 + (s1 - s0) * (q + 1) / n
            local za, zb = z0 + (z1 - z0) * q / n, z0 + (z1 - z0) * (q + 1) / n
            local sm, zm = (sa + sb) / 2, (za + zb) / 2
            local p = b.c + b.dir * (sm * sg)
            local len = math.sqrt((sb - sa) ^ 2 + (zb - za) ^ 2)
            if addPlate(p.x, p.y, zm, b.dir.x * sg * (sb - sa), b.dir.y * sg * (sb - sa), zb - za, len) then made = made + 1 end
          end
        end
        log('I', TAG, ('bridge %d: ramp on side %d, %d plates, up to %.2f m over the ground'):format(b.i, sg, made, raise))
      end
    end
  end
  return made
end

-- ---- altura del tablero (5-dic, el usuario volcó a la salida del puente del shakedown de Umeå) MARK:bridge-deck-v2 ----
-- Antes: tablero plano a la altura de la orilla más baja, calculada una sola vez. Pero BeamNG.Earth afina el relieve
-- después (las orillas pasaron de 5,35 a 5,9 m) y en la salida quedó una rampa de 1 m, más alta por un lado: vuelco.
-- Ahora: el tablero se inclina para empalmar con el terreno en sus dos extremos, ningún punto del terreno puede asomar
-- por encima del tablero, y mientras el tramo está en marcha se vuelve a medir: si el relieve cambia, se recoloca.
M.DECK_HALF_W = 2.6      -- ancho que se mide (tablero hasta los bordillos)
M.MAX_SLOPE = 0.08       -- pendiente máxima del tablero
M.STEP_WARN = 0.25       -- escalón en un extremo a partir del que se avisa (registro e informe del auditor)
M.RECHECK_S = 2          -- cada cuánto se vuelve a medir el relieve
M.MOVE_TOL = 0.05        -- diferencia de altura a partir de la que se recoloca el tablero
M.FINE_DIST = 350        -- (13-dic) medido con el coche a menos de esto, el tablero ya no se mueve más. MARK:deck-lock
M.MOVE_MIN_DIST = 40     -- nunca se recoloca con el coche más cerca de esto (los objetos no se mueven a la vista)

local function deckLine(b)
  local th = core_terrain and core_terrain.getTerrainHeight
  if not th then return nil end
  local side = vec3(-b.dir.y, b.dir.x, 0)
  local function cut(s)
    local hi, n, sum = -1e9, 0, 0
    for _, l in ipairs({ -M.DECK_HALF_W, -M.DECK_HALF_W / 2, 0, M.DECK_HALF_W / 2, M.DECK_HALF_W }) do
      local p = b.c + b.dir * s + side * l
      local z = th(vec3(p.x, p.y, 0))
      if not z or z <= M.UNLOADED_Z then return nil end
      hi, sum, n = math.max(hi, z), sum + z, n + 1
    end
    return hi, sum / n
  end
  local half = M.LEN / 2
  local hiA, midA = cut(-half + 0.5)
  local hiB, midB = cut(half - 0.5)
  if not hiA or not hiB then return nil end
  -- los extremos, a la altura media del terreno donde empalman (lo que pisa la rueda al entrar y al salir)
  local zA, zB = midA, midB
  local slope = (zB - zA) / M.LEN
  if math.abs(slope) > M.MAX_SLOPE then
    local fix = (math.abs(slope) - M.MAX_SLOPE) * M.LEN / 2 * (slope > 0 and 1 or -1)
    zA, zB = zA + fix, zB - fix
  end
  -- ningún punto del terreno por encima del tablero (salvo el último medio metro, que entra en el talud)
  local lift = 0
  for s = -half + 1, half - 1, 1 do
    local hi = cut(s)
    if not hi then return nil end
    local zd = zA + (zB - zA) * (s + half) / M.LEN
    lift = math.max(lift, hi - zd - 0.03)
  end
  zA, zB = zA + lift, zB + lift
  return { zA = zA, zB = zB, stepA = zA - midA, stepB = zB - midB, lift = lift, slope = (zB - zA) / M.LEN }
end

local function deckTransform(b, d)
  local fwd = vec3(b.dir.x * M.LEN, b.dir.y * M.LEN, d.zB - d.zA):normalized()
  local q = quatFromDir(fwd, vec3(0, 0, 1))
  local m = QuatF(q.x, q.y, q.z, q.w):getMatrix()
  m:setPosition(vec3(b.c.x, b.c.y, (d.zA + d.zB) / 2))
  return m
end

-- (13-dic, el usuario: «las señales del puente han salido debajo de él; las quiero en la entrada, haciendo un pasillo
-- desde la salida de la carretera anterior hacia la entrada del puente») dos filas de malla naranja, una a cada lado,
-- desde la boca del tablero por la que llega el tramo hacia atrás, hasta la carretera de la que se sale (o `max` m),
-- un poco más abiertas al empezar. Sin colisión, como las demás mallas. MARK:bridge-entry-corridor
-- (14-dic, el usuario recolocó a mano en F11 las mallas de la entrada del puente del shakedown de Umeå: «déjalas como
-- están y aprende para casos similares». Su montaje está en el paquete —layout.props del tramo— y aquí queda lo
-- aprendido para los demás puentes): las dos filas a la MISMA distancia del eje todo el pasillo (4,6 m, no en embudo),
-- cada malla con la dirección del camino en su punto (siguen la curva, punta con punta). Una de las suyas quedó más
-- abierta (7,6 m, a la derecha en el m 1574) y no está claro por qué: `bend` abre la fila de fuera de una curva, pero
-- va a 0 hasta que el usuario diga si es una norma.
M.CORRIDOR = { on = true, max = 60, step = 11, side = 2.4, widen = 0, roadM = 3, bend = 0, bendDeg = 12 }
local function corridor(b)
  local C = M.CORRIDOR
  if not C.on or b.corridor then return end
  local a = api()
  if not (a and a.toGeo) then return end
  local props, geo = require('earthRaid/props'), require('earthRaid/geo')
  local stg = package.loaded['earthRaid/stage']
  local st = stg and stg.state and stg.state()
  local t = st and st.track
  -- la entrada: el extremo del tablero con menos metros de tramo
  local sgn = -1
  if t then
    local function alongOf(p)
      local la, lo = a.toGeo(p.x, p.y, 0)
      local lx, ly = geo.toLocal(t, la, lo)
      return geo.project(t, lx, ly, 1, 0, #t.pts)
    end
    local okA, sa = pcall(alongOf, b.a)
    local okB, sb = pcall(alongOf, b.b)
    if okA and okB and sa and sb and sb < sa then sgn = 1 end
  end
  b.corridor = true
  local ux, uy = b.dir.x * sgn, b.dir.y * sgn
  local ex, ey = b.c.x + ux * M.LEN / 2, b.c.y + uy * M.LEN / 2
  -- (13-dic, el usuario: «en la entrada al puente hay una valla por la que he pasado por medio») el pasillo iba recto
  -- por la prolongación del tablero, y el camino llega en curva: ahora sigue el trazado hacia atrás (enganchado al
  -- extremo del tablero en los primeros 25 m). MARK:bridge-entry-corridor
  local eAl, e0x, e0y
  if t then
    pcall(function()
      local la, lo = a.toGeo(ex, ey, 0)
      local lx, ly = geo.toLocal(t, la, lo)
      eAl = geo.project(t, lx, ly, 1, 0, #t.pts)
      local cx, cy = geo.at(t, eAl)
      local la2, lo2 = geo.toGeo(t, cx, cy)
      e0x, e0y = a.toGame(la2, lo2, 0)
    end)
  end
  local bx, by = ux, uy
  local n = 0
  for s = C.step / 2 + 1, C.max, C.step do
    local px, py = ex + bx * s, ey + by * s
    ux, uy = bx, by
    if eAl and e0x and eAl - s > 5 then
      pcall(function()
        local cx, cy = geo.at(t, eAl - s)
        local la2, lo2 = geo.toGeo(t, cx, cy)
        local gx, gy = a.toGame(la2, lo2, 0)
        local tx, ty = geo.dirAt(t, eAl - s)
        if gx and tx then
          local w = math.max(0, 1 - s / 25)
          px, py = gx + (ex - e0x) * w, gy + (ey - e0y) * w
          ux, uy = -tx, -ty
        end
      end)
    end
    local z = core_terrain.getTerrainHeight(vec3(px, py, 0)) or 0
    local okR, _, _, d = pcall(map.findClosestRoad, vec3(px, py, z))
    if okR and d and d < C.roadM and s > C.step then break end   -- ya en la carretera anterior
    local lat0 = M.CLEAR_HALF + C.side + C.widen * s / C.max
    -- ¿curva aquí? el lado de fuera, más abierto
    local outer = 0
    if eAl and t and eAl - s > 12 then
      pcall(function()
        local ax, ay = geo.dirAt(t, eAl - s - 8)
        local bx2, by2 = geo.dirAt(t, eAl - s + 8)
        local cr = ax * by2 - ay * bx2
        local ang = math.deg(math.asin(math.max(-1, math.min(1, cr))))
        -- ux,uy mira hacia atrás: con el trazado girando a la izquierda (cr > 0) el lado de fuera es el derecho del
        -- sentido de marcha, que en este marco es sd = 1
        if math.abs(ang) >= (C.bendDeg or 12) then outer = ang > 0 and 1 or -1 end
      end)
    end
    for _, sd in ipairs({ 1, -1 }) do
      local lat = lat0 + ((outer == sd) and (C.bend or 0) or 0)
      local la, lo = a.toGeo(px - uy * lat * sd, py + ux * lat * sd, z)
      if la then
        -- (13-dic) pathgen = true: el pasillo va por definición donde no hay carretera del juego; sin esto la guardia
        -- del tramo («nada que delimite a más de 12 m de toda carretera») rechazaba las diez mallas (0 en el registro)
        local it = props.add('meshBarricade', la, lo, ux, uy, 0, { noCollision = true, pathgen = true, escape = true })
        if it then it.roadOk, it.edgeOk, it.bridgeCorridor, it.escape = true, true, true, true n = n + 1 end
      end
    end
  end
  log('I', TAG, ('wooden bridge %d: entry corridor, %d orange nets'):format(b.i, n))
end

local function place(b)
  local d = deckLine(b)
  if not d then return false end   -- relieve aún sin cargar
  pcall(function() require('earthRaid/props').matGuard(true) end)   -- MARK:mats-guard
  if not matsLoaded then matsLoaded = true pcall(loadJsonMaterialsFile, M.MATERIALS) end
  local ok, o = pcall(function()
    local s = createObject('TSStatic')
    s:setField('shapeName', 0, require('earthRaid/props').shapePath(M.SHAPE))
    s:setField('collisionType', 0, 'Visible Mesh')
    s:setField('decalType', 0, 'Visible Mesh')
    s:setField('canSave', 0, '0')
    s.canSave = false
    s:setTransform(deckTransform(b, d))
    s.scale = vec3(1, 1, 1)
    s:registerObject(('earthRaid_bridge_%d_%d'):format(b.i, os.time()))
    if scenetree.MissionGroup then scenetree.MissionGroup:addObject(s) end
    return s
  end)
  if not ok or not o then log('W', TAG, 'bridge: ' .. tostring(o)) b.failed = true return false end
  objs[#objs + 1] = o
  b.obj, b.deck, b.z, b.placed = o, d, (d.zA + d.zB) / 2, true
  if M.RAMPS then pcall(ramps, b) end
  local okC, errC = pcall(corridor, b)
  if not okC then log('W', TAG, 'bridge corridor: ' .. tostring(errC)) end
  local warn = math.max(math.abs(d.stepA), math.abs(d.stepB)) > M.STEP_WARN
  log(warn and 'W' or 'I', TAG, ('wooden bridge %d: %.0f m between the banks, deck %.2f -> %.2f (slope %.1f%%, steps %.2f / %.2f m%s)')
    :format(b.i, b.span, d.zA, d.zB, d.slope * 100, d.stepA, d.stepB, warn and ', CHECK' or ''))
  return true
end

-- el relieve cambió (BeamNG.Earth lo afina después): el tablero a su nueva altura, si el coche no está cerca
local function recheck(b)
  local d = deckLine(b)
  if not d or not b.deck then return false end
  -- (13-dic, «resalto en la salida del puente») el tablero se movió cuatro veces en una pasada: de lejos el relieve es el
  -- de baja resolución y da otras alturas, y el camino generado se enrasa con el tablero que había al hacerlo. Una vez
  -- medido con el coche a menos de FINE_DIST, se queda donde está. MARK:deck-lock
  if b.locked then return false end
  local v = be and be:getPlayerVehicle(0)
  local dist
  if v then
    local p = v:getPosition()
    dist = math.sqrt((p.x - b.c.x) ^ 2 + (p.y - b.c.y) ^ 2)
  end
  local fine = dist and dist <= M.FINE_DIST
  if math.abs(d.zA - b.deck.zA) <= M.MOVE_TOL and math.abs(d.zB - b.deck.zB) <= M.MOVE_TOL then
    if fine then b.locked = true end
    return false
  end
  if dist and dist < M.MOVE_MIN_DIST then b.pending = true return false end
  local ok = pcall(function() b.obj:setTransform(deckTransform(b, d)) end)
  if not ok then return false end
  if fine then b.locked = true end
  log('I', TAG, ('wooden bridge %d: ground changed, deck moved %.2f -> %.2f (was %.2f -> %.2f)'):format(b.i, d.zA, d.zB, b.deck.zA, b.deck.zB))
  b.deck, b.z, b.pending = d, (d.zA + d.zB) / 2, false
  b.checked = {}   -- (con otra altura, las mallas de Earth se vuelven a mirar)
  return true
end

M.deckLine = deckLine   -- (para el auditor y las pruebas)

-- para el auditor de pistas: cómo han quedado los tableros
-- (14-dic) por dónde del trazado entra y sale cada puente, y cuánto mide su pasillo: el perímetro de mallas de una
-- transición se detiene donde empieza el pasillo. MARK:trans-perimeter
function M.alongs(t)
  local out = {}
  local a = extensions.beamngEarth_api
  local geo = require('earthRaid/geo')
  if not (t and a and a.toGeo) then return out end
  for _, b in ipairs(list) do
    pcall(function()
      local function al(p)
        local la, lo = a.toGeo(p.x, p.y, 0)
        local lx, ly = geo.toLocal(t, la, lo)
        return (geo.project(t, lx, ly, 1, 0, #t.pts))
      end
      local h = b.dir * (M.LEN / 2)
      local s1, s2 = al(b.c - h), al(b.c + h)
      if s1 and s2 then out[#out + 1] = { entry = math.min(s1, s2), exit = math.max(s1, s2), corridor = (M.CORRIDOR.on and b.corridor) and M.CORRIDOR.max or 0 } end
    end)
  end
  return out
end
function M.report()
  local out = {}
  for _, b in ipairs(list) do
    out[#out + 1] = { i = b.i, placed = b.placed == true, span = b.span, deck = b.deck, pending = b.pending == true,
      ok = b.deck and math.max(math.abs(b.deck.stepA), math.abs(b.deck.stepB)) <= M.STEP_WARN or false }
  end
  return out
end

-- (27-nov, prueba en Umeå) BeamNG.Earth tiene allí su propio puente: pretiles de hormigón sin tablero, desplazados del eje
-- del tramo, y uno de ellos cruza el tablero de madera en diagonal. Mientras está el puente de madera, las mallas de Earth
-- que se meten en su paso (sobre el tablero) se ocultan y pierden la colisión; al quitarlo se devuelven como estaban.
local hiddenEarth = {}
local function hideEarth(b)
  local n = 0
  local ok, names = pcall(scenetree.findClassObjects, 'TSStatic')
  if not ok then return 0 end
  for _, nm in ipairs(names or {}) do
    local o = scenetree.findObject(nm)
    b.checked = b.checked or {}
    -- (5-dic) BeamNG.Earth descarga y vuelve a cargar sus teselas con otros nombres y la colisión puesta: se mira siempre,
    -- pero cada objeto una sola vez (los ya vistos se saltan)
    if o and not hiddenEarth[nm] and not b.checked[nm] and not tostring(nm):find('^bngEarthFar') then
      b.checked[nm] = true
      local okS, shape = pcall(function() return o:getField('shapeName', 0) end)
      if okS and tostring(shape):find('beamngEarth', 1, true) then
        local okB, box = pcall(function() return o:getWorldBox() end)
        local zLow = b.deck and math.min(b.deck.zA, b.deck.zB) or b.z
        if okB and box and box.maxExtents.z > zLow + 0.1 and box.minExtents.z < zLow + 3
          and box.maxExtents.x - box.minExtents.x < 80 and box.maxExtents.y - box.minExtents.y < 80 then
          -- ¿alguna esquina o el centro de la caja dentro del paso del tablero?
          local hit = false
          local mn, mx = box.minExtents, box.maxExtents
          for _, q in ipairs({ { mn.x, mn.y }, { mx.x, mn.y }, { mx.x, mx.y }, { mn.x, mx.y }, { (mn.x + mx.x) / 2, (mn.y + mx.y) / 2 } }) do
            local dx, dy = q[1] - b.c.x, q[2] - b.c.y
            if math.abs(dx * b.dir.x + dy * b.dir.y) <= M.LEN / 2 and math.abs(-dx * b.dir.y + dy * b.dir.x) <= M.CLEAR_HALF + 0.5 then hit = true break end
          end
          -- (una caja grande en diagonal puede no tener ninguna esquina en el paso: se mira también el eje del tablero)
          if not hit then
            for s = -M.LEN / 2, M.LEN / 2, 2 do
              local x, y = b.c.x + b.dir.x * s, b.c.y + b.dir.y * s
              if x >= mn.x and x <= mx.x and y >= mn.y and y <= mx.y then hit = true break end
            end
          end
          if hit then
            local coll = o:getField('collisionType', 0)
            hiddenEarth[nm] = { o = o, coll = coll, hidden = o:isHidden() }
            pcall(function() o:setField('collisionType', 0, 'None') end)
            pcall(function() o:setHidden(true) end)
            n = n + 1
          end
        end
      end
    end
  end
  if n > 0 then log('I', TAG, ('wooden bridge %d: %d BeamNG.Earth meshes in its way hidden'):format(b.i, n)) end
  return n
end

local function clockS() return os.clock() end
local acc = 0
function M.update(dt)
  if #list == 0 then return end
  acc = acc + (dt or 0)
  if acc < 1 then return end
  acc = 0
  pcall(function() require('earthRaid/props').matGuard() end)   -- MARK:mats-guard
  local changed = false
  for _, b in ipairs(list) do
    if not b.placed and not b.failed and place(b) then changed = true end
    -- (5-dic) mientras el puente está puesto, cada RECHECK_S: el relieve (por si Earth lo afinó) y las mallas de Earth
    -- nuevas que se metan en su paso (las teselas se descargan y vuelven con la colisión puesta)
    if b.placed and clockS() >= (b.nextScan or 0) then
      b.nextScan = clockS() + M.RECHECK_S
      local v = be and be:getPlayerVehicle(0)
      local near = true
      if v then local p = v:getPosition() near = math.sqrt((p.x - b.c.x) ^ 2 + (p.y - b.c.y) ^ 2) < 800 end
      if recheck(b) then changed = true end
      -- (lejos del puente las teselas de Earth ni están: no hace falta recorrer los objetos)
      if near and hideEarth(b) > 0 then changed = true end
    end
  end
  if changed then pcall(function() be:reloadStaticCollision(false) end) end
end

function M.clear()
  local had = #objs > 0 or next(hiddenEarth) ~= nil
  for _, o in ipairs(objs) do pcall(function() o:delete() end) end
  for _, h in pairs(hiddenEarth) do
    pcall(function() h.o:setField('collisionType', 0, h.coll or 'Collision Mesh') h.o:setHidden(h.hidden == true) end)
  end
  objs, list, hiddenEarth = {}, {}, {}
  if had then pcall(function() be:reloadStaticCollision(false) end) end
end

function M.count() return #objs end

return M
