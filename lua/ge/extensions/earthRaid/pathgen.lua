-- Earth.Raid: caminos generados donde el tramo pasa por terreno sin camino en BeamNG.Earth.
-- ESTÁNDAR (22-nov, el usuario, Shakedown de Umeå: "donde la carretera está cortada y no se han generado los caminos,
-- trazar un camino igual que los que hay; aplana el terreno por donde pase la calzada; indica los estrechamientos —puentes,
-- salidas de caminos, árboles muy cerca— con barreras redondas"). Vale para todos los tramos y rallies:
--   1. HUECO: un trozo del trazado de al menos MIN_GAP_M sin carretera del grafo del juego pegada y paralela, y sin camino
--      pintado en el terreno (los caminos de Earth son material del terreno: 0 asfalto, 2 tierra suelta, 6 borde).
--   2. CAMINO: se pinta en el terreno con los mismos materiales que los caminos de Earth (2 en el centro, 6 en el borde),
--      HALF_M a cada lado del eje, solapando OVERLAP_M con el camino real en cada extremo.
--   3. EXPLANADA: el terreno bajo el camino se aplana (perfil longitudinal suavizado, sin pendiente lateral) y se funde con
--      el terreno de alrededor en BLEND_M. En un PUENTE (tablero sobre una vaguada) el eje se lleva al centro del tablero y
--      el terreno de las dos entradas se enrasa con él: sin escalón. Una vaguada sin puente se rellena (paso elevado).
--   4. DESPEJE: lo que haya en el camino (árboles, postes, bancos, papeleras: elementos de Forest) a menos de CLEAR_M del eje
--      se quita; al retirar el tramo se repone todo (elementos, alturas y materiales).
--   5. ESTRECHAMIENTOS: un par de bidones redondos, uno a cada lado, marcando la anchura útil, en: los dos extremos del
--      camino generado (salida de un camino a otro), las dos entradas de un puente o paso elevado (con un segundo par antes,
--      en embudo) y donde quedan árboles u objetos a los dos lados a menos de NEAR_M del eje.
-- El terreno, las carreteras y el bosque de Earth solo existen cerca del coche: todo se hace sobre la marcha, por delante,
-- y se comprueba cada segundo (si Earth recarga el terreno, el camino se rehace).
local geo = require('earthRaid/geo')
local props = require('earthRaid/props')
local alpha = require('earthRaid/alpha')
local M = {}
local TAG = 'earthRaid'

M.enabled = true
M.HALF_M = 3.0            -- media anchura del camino generado
M.BLEND_M = 3.0           -- franja en la que la explanada se funde con el terreno
M.STEP_M = 0.7            -- un punto del eje cada esto
M.SCAN_STEP_M = 2         -- clasificación camino / hueco cada esto
M.ROAD_GRAPH_M = 8        -- carretera del grafo a menos de esto (y paralela): hay camino
M.ROAD_NEAR_M = 12
M.MIN_GAP_M = 15
M.JOIN_M = 10             -- dos huecos separados por menos de esto son uno
M.OVERLAP_M = 8
M.AHEAD_M = 420           -- se prepara hasta aquí por delante del coche
M.CLASSIFY_NEAR_M = 330   -- solo se clasifica con el coche a menos de esto (grafo de la zona completo)
M.CLEAR_M = 4.0           -- (22-nov: nada a menos de 1 m del borde del camino) HALF_M + 1
M.NEAR_M = 5.6
M.BENCH_OUT_M = 1.6       -- un banco quitado del paso se recoloca a esto del borde, mirando a la costa, con una papelera al lado
M.END_AFTER_STOP_M = 100  -- el camino generado llega hasta aquí pasado el control STOP
M.SMOOTH_M = 8            -- ventana (a cada lado) del suavizado del perfil
M.DIP_M = 1.5             -- el terreno esto por debajo de las dos orillas: vaguada
M.RAMP_SLOPE = 0.10       -- pendiente máxima de la rampa que une el terreno con el suelo de un puente
M.RAMP_MAX_M = 60
-- (13-dic, el usuario, puente del shakedown: «en la salida del puente se ha quedado un resalto que hace que el coche
-- vuele») la rampa salía del tablero directamente al 10 %: un quiebro. Ahora la pendiente cambia como mucho RAMP_EASE por
-- metro desde la del tablero (0,006/m: a 140 km/h no despega). MARK:bridge-ramp-ease
M.RAMP_EASE = 0.006
-- (13-dic, «he reventado las ruedas en el hielo, creo que con un escalón»: la bajada de la orilla al hielo, 2,5 m al 16 %
-- con el canto arriba y el quiebro abajo, quedaba sin tocar porque el terreno solo se remodela en huecos con puente) los
-- huecos de camino que tocan hielo a la vista también se remodelan. MARK:ice-shore-edit
M.EDIT_ICE_GAPS = true
-- (14-dic, el usuario, hueco del final del SS4 de Suecia: «el alisado es demasiado llano, hay que hacerlo más realista y
-- que se parezca a las carreteras que hay alrededor, más natural») en los huecos de los tramos de la lista `edit` (sin
-- puente ni agua) el perfil se suaviza con media ventana (NATURAL_SMOOTH_M) y conserva NATURAL_KEEP del relieve que
-- había: el camino sube y baja con el terreno, sin escalones, en vez de quedar como una mesa. MARK:path-natural
-- (14-dic, tras probarlo el usuario: «intenta aplanar el terreno algo más, está muy bacheado») ventana de 7 m y solo el
-- 15 % del relieve: sigue las subidas y bajadas largas del terreno, sin los baches cortos.
M.NATURAL_SMOOTH_M, M.NATURAL_KEEP = 9, 0.05
M.LEAD_M = 40
M.BLEND_MAX_M = 8
-- (27-nov, el usuario, puente del shakedown: «el camino integrado con el terreno; rellenar el terreno suavizándolo más ancho,
-- que si te sales del camino puedas incorporarte») el terreno se vuelve a remodelar, pero SOLO en los huecos con un puente
-- (lo demás sigue en alpha.TERRAIN_EDIT): explanada, rampas al tablero y taludes anchos (WIDE_BLEND_M a cada lado)
M.EDIT_BRIDGE_GAPS = true
M.WIDE_BLEND_M = 8
M.BRIDGE_SHIFT_M = 20     -- y el eje vuelve al trazado en esta
-- (22-nov, el usuario: "la calzada me gustaría verla como las de tierra, para diferenciarla de la nieve"): con nieve el
-- material 2 (tierra suelta) se ve blanco y el 6 (tierra) marrón, así que el camino generado va entero en el 6
-- (22-nov, 2.ª vuelta: el 6 pintado en marcha sale marrón oscuro liso, "como si hubiera desaparecido el suelo", y no se
-- parece a los caminos que enlazan. Los caminos de Earth son el material 2: el generado va entero en el 2, sin borde.)
-- (3.ª vuelta, probado en el juego: los caminos de tierra de Earth NO son material del terreno sino una malla dentro de la
-- tesela con sus materiales `bne_dirt_*`; no se puede añadir otra igual en marcha. Un DecalRoad con esos materiales sale a
-- manchas. Con nieve el 2 pintado se ve blanco y no se distingue. Lo que sí se ve y tiene textura es el 3 (roca/grava, que
-- el módulo de invierno no cubre de nieve): rodada de grava oscura de TRACK_HALF_M a cada lado y arcén del material 2
-- —sin hierba— hasta HALF_M.)
-- 4.ª vuelta (el usuario: "si pudiese ser blanca, con dos rodaduras del paso de ruedas, quedaría genial"): el camino
-- entero en el material 2 (blanco con nieve, sin hierba) y encima un DecalRoad con las dos rodadas (RUT_MATERIAL).
M.MAT_ROAD, M.MAT_EDGE = 2, 2
M.MAT_ICE = 3          -- bngEarthGroundRock: con nieve lleva el groundmodel ICE (winter.lua); calzada sobre agua helada
M.TRACK_HALF_M = 2.2
M.RUT_MATERIAL = 'm_dirt_tiretracks'
M.RUT_WIDTH_M = 3.0
M.RUT_TEXLEN_M = 5
M.CHUNK_M = 120           -- un hueco largo se hace por trozos de esto (el terreno de Earth solo existe cerca del coche)
M.ROAD_MATS = { [0] = true, [2] = true, [6] = true }
M.stats = { sections = 0, cells = 0, removed = 0, barrels = 0, bridges = 0, rebuilt = 0 }

local function api() return rawget(_G, 'beamngEarth_api') end
local bridges = require('earthRaid/bridges')
local function terrain() return scenetree.findObject('bngEarthTerrain') end
local function th(x, y)
  local h = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
  return type(h) == 'number' and h or nil
end

local T                                -- el tramo en curso
local nets                             -- (10-dic) MARK:pathgen-nets
local status, scanK, run = {}, 0, nil  -- clasificación: status[k] (k = along / SCAN_STEP_M), true = hay camino
local offs = {}                        -- distancia con signo a una carretera paralela cercana, por muestra
local sections = {}                    -- { from, to, built, S = puntos, probe, cleared, marked }
local cells = {}                       -- 'x:y' -> { x, y, h0, m0, h1, m1 }: lo cambiado en el terreno
local removed = {}                     -- { forest, data, tr, sc }: lo quitado del bosque
local added = {}                       -- { forest, item }: lo puesto (bancos recolocados, papeleras)
local tick = 0

-- hasta dónde llega el camino: la meta, el control STOP y END_AFTER_STOP_M más (22-nov, el usuario: "la calzada debe
-- terminar unos 100 m delante del último control tras la meta")
local function endAt(t)
  -- (23-nov) tramo posterior fijo: el camino acaba justo donde acaba (en el borde de la calle), sin prolongación
  if t.afterFixed and t.after and t.after.total then return t.total + t.after.total end
  local ok, sa = pcall(function() return require('earthRaid/dressing').stopAt(t) end)
  return t.total + ((ok and tonumber(sa)) or 150) + M.END_AFTER_STOP_M
end
local function gpos(t, s)
  local a = api()
  s = math.max(0, math.min(endAt(t), s))
  if s > t.total then
    -- pasada la meta: por donde el montaje pone el STOP (la carretera de después, o la prolongación recta)
    local ok, la, lo = pcall(function() return require('earthRaid/dressing').lineAt(t, t.total, s - t.total) end)
    if ok and la then
      local gx, gy = a.toGame(la, lo, 0)
      return gx, gy
    end
    return nil
  end
  local x, y = geo.at(t, s)
  local la, lo = geo.toGeo(t, x, y)
  local gx, gy = a.toGame(la, lo, 0)
  return gx, gy
end

-- MARK:grid-bounds (14-dic) updateGrid/updateGridMaterials piden la zona (mín, máx); sin ella el motor daba cuatro errores
-- «Unable to convert argument to vec3» por camino hecho (los que salían justo antes del cierre del juego del 14-dic)
local function gridUpdate(tb, x0, y0, x1, y1, mats)
  -- MARK:grid-off (14-dic, 17:55: cuarto cierre del día, «The GPU stopped responding», creando una textura del TERRENO)
  -- Hasta esta mañana estas dos llamadas del motor no hacían nada (iban sin su zona y daban error); hoy las «arreglé»
  -- para que se ejecutaran de verdad y el mismo día llegaron los cierres al retirar el tramo y el cuelgue de la gráfica.
  -- Se vuelve a lo de antes: NO se llaman (y ya sin el error). Solo con GRID_UPDATE = true, para pruebas.
  if not M.GRID_UPDATE then return end
  -- (14-dic, probado: updateGrid con una zona sin límite dejó el juego colgado; recorre celda a celda lo que se le da)
  -- NUNCA sin zona: sin ella solo se refrescan los materiales (como hace winter.lua), y la zona va recortada al terreno.
  if not x0 then
    -- (sin zona no se hace nada: nunca una zona sin límite)
    return
  end
  local okB, wb = pcall(function() return tb:getWorldBox() end)
  if okB and wb and wb.minExtents then
    local mn, mx = wb.minExtents, wb.maxExtents
    x0, y0 = math.max(mn.x, x0 - 2), math.max(mn.y, y0 - 2)
    x1, y1 = math.min(mx.x, x1 + 2), math.min(mx.y, y1 + 2)
  end
  if x1 <= x0 or y1 <= y0 or (x1 - x0) > 1500 or (y1 - y0) > 1500 then return end
  local a, b = vec3(x0, y0, 0), vec3(x1, y1, 0)
  pcall(function() tb:updateGrid(a, b) end)
  if mats ~= false then pcall(function() tb:updateGridMaterials(a, b) end) end
end
M.gridUpdate = gridUpdate
M.GRID_UPDATE = false
local function bbox(list)
  local x0, y0, x1, y1
  for _, r in pairs(list) do
    if r.x then
      x0, y0 = math.min(x0 or r.x, r.x), math.min(y0 or r.y, r.y)
      x1, y1 = math.max(x1 or r.x, r.x), math.max(y1 or r.y, r.y)
    end
  end
  return x0, y0, x1, y1
end

local function inBlock(tb, x, y)
  local p = tb:getPosition()
  return x > p.x + 12 and y > p.y + 12 and x < p.x + 1012 and y < p.y + 1012
end

-- ¿hay camino en (x, y) con dirección (dx, dy)? nil = aún no se sabe
local function roadAt(tb, x, y, dx, dy)
  if not inBlock(tb, x, y) then return nil end
  local h = th(x, y)
  if not h then return nil end
  -- (22-nov, 2.ª vuelta: el material del terreno ya NO cuenta como "hay camino". En el puerto el trazado va por un paseo
  -- pintado en el terreno pero sin carretera en el grafo, con bancos, papeleras y árboles encima: hay que tratarlo —
  -- despejar, marcar, guiar—, solo que siguiendo ese paseo: ver bandAt)
  -- una calle asfaltada (material 0, 4 m de ancho o más, a menos de 8 m) sí es camino hecho aunque no esté en el grafo:
  -- ahí no se genera nada (probado: sin esto salía un "hueco" de 0 a 102 m en las calles de la salida)
  local run = 0
  for j = -8, 8 do
    local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(x + dy * j, y - dx * j, 0)) end)
    if okM and mi == 0 then
      run = run + 1
      if run >= 4 then return true end
    else run = 0 end
  end
  local n1, n2, d = map.findClosestRoad(vec3(x, y, h))
  local m = map.getMap()
  -- (pasada de prueba: el trazado suavizado corta los cruces y se aleja hasta ~10 m de la carretera sin ir paralelo a ella;
  -- salían "huecos" en la salida y en el primer cruce) una carretera del grafo a menos de ROAD_NEAR_M, en cualquier
  -- dirección, es camino hecho
  if n1 and n2 and d and d <= M.ROAD_NEAR_M and not (d <= M.ROAD_GRAPH_M) then return true end
  if n1 and n2 and d and d <= M.ROAD_GRAPH_M and m.nodes[n1] and m.nodes[n2] then
    local A, B = m.nodes[n1].pos, m.nodes[n2].pos
    local sx, sy = B.x - A.x, B.y - A.y
    local L = math.sqrt(sx * sx + sy * sy)
    if L > 0.1 and math.abs(sx * dx + sy * dy) / L < 0.8 then return true end
    if L > 0.1 then
      -- (también la media anchura de esa carretera y el punto de su eje, para marcar dónde se estrecha)
      local u = math.max(0, math.min(1, ((x - A.x) * sx + (y - A.y) * sy) / (L * L)))
      local r1, r2 = m.nodes[n1].radius or 3, m.nodes[n2].radius or 3
      local off = (A.x + sx * u - x) * dy - (A.y + sy * u - y) * dx
      return true, r1 + (r2 - r1) * u, A.x + sx * u, A.y + sy * u, off
    end
  end
  return false
end

-- salida de un camino ancho a uno estrecho (el radio de la carretera del grafo baja de WIDE_M a NARROW_M o menos): un par
-- de bidones a la anchura del estrecho
M.WIDE_M, M.NARROW_M = 2.6, 2.0
local lastRad, lastNarrow = nil, -1e9
M.NO_MARK_END_M = 120   -- ni un bidón a menos de esto de la salida o de la meta (zona de carteles, sensores y público)
local function narrowing(s, rad, ax, ay, dx, dy, total)
  if lastRad and lastRad >= M.WIDE_M and rad <= M.NARROW_M and s - lastNarrow > 150
    and s > M.NO_MARK_END_M and s < (total or 1e9) - M.NO_MARK_END_M then
    lastNarrow = s
    local a = api()
    for _, sg in ipairs({ 1, -1 }) do
      -- (la calzada que se ve es más ancha que el radio del grafo: 1,5 m por fuera, nunca dentro)
      local x, y = ax + dy * (rad + 1.5) * sg, ay - dx * (rad + 1.5) * sg
      x, y = bridges.pushOut(x, y)
      local la, lo = a.toGeo(x, y, th(x, y) or 0)
      if la then
        local it = props.add('barrel', la, lo, dx, dy, 0)
        if it then it.roadOk, it.edgeOk, it.pathgen = true, true, true M.stats.barrels = M.stats.barrels + 1 end
      end
    end
  end
  lastRad = rad
end

local function emit(from, to, joinPrev, joinNext)
  sections[#sections + 1] = { from = from, to = to, joinPrev = joinPrev, joinNext = joinNext }
  M.stats.sections = M.stats.sections + 1
  log('I', TAG, ('pathgen: hueco sin camino %.0f-%.0f m'):format(from, to))
end
-- (7-dic, Kefalari km 1,59: la línea azul y el piloto cruzaban el campo en una curva de 2) el trazado de rally-maps corta
-- las curvas cerradas (puntos espaciados): se separaba hasta 18 m de la carretera y aquí se veía un «hueco sin camino» y
-- se generaba un camino por el campo. Un hueco corto que vuelve a la carretera y en el que la carretera del juego nunca
-- se aleja más de CUT_ROAD_M no es una pista sin cartografiar: es la carretera, y no se genera nada (la línea del GPS se
-- pega a ella, guide.lua). MARK:pathgen-corner-cut
M.CUT_MAX_M = 250
M.CUT_ROAD_M = 45
local trackRef
local function cornerCut(from, to)
  if not trackRef or to - from > M.CUT_MAX_M then return false end
  -- (8-dic, Montecarlo SS15 km 1,13-1,23: el trazado se iba a más de 30 m y se generó un camino con PUENTE encima de la
  -- carretera de verdad: el bloque oscuro que no dejaba pasar) si el grafo del juego une los puntos buenos de antes y de
  -- después por un camino de largo parecido (lo mismo que usa la línea de guía), es la carretera. MARK:pathgen-corner-cut-v2
  local okD, viaRoad = pcall(function()
    local g = package.loaded['earthRaid/guide']
    local a = rawget(_G, 'beamngEarth_api')
    if not (g and g.detourAt and a) then return false end
    local hits = 0
    for _, f in ipairs({ 0.25, 0.5, 0.75 }) do
      if g.detourAt(a, trackRef, from + (to - from) * f) then hits = hits + 1 end
    end
    return hits >= 2
  end)
  if okD and viaRoad then return true end
  -- (8-dic, 15:00: volvió a generarse el camino con puente del km 1,13-1,24 y el usuario se quedó otra vez bloqueado; la
  -- comprobación de arriba depende de la caché de desvíos de la guía y falló) comprobación propia, directa en el grafo: si
  -- los puntos del trazado de antes y de después del hueco están en carretera y el grafo los une por un camino de menos
  -- de 3 veces el hueco + 100 m, hay carretera: no se genera nada. MARK:pathgen-corner-cut-v3
  local okG, joinedByRoad = pcall(function()
    local m = map.getMap()
    local function nodesAt(s2)
      for k = 0, 30, 3 do
        local x, y = gpos(trackRef, s2 + (s2 < from and -k or k))
        if x then
          local z = core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0
          local n1, n2, d = map.findClosestRoad(vec3(x, y, z))
          if n1 and n2 and d and d <= 6 and m.nodes[n1] and m.nodes[n2] then return n1, n2 end
        end
      end
    end
    local a1, a2 = nodesAt(from - 4)
    local b1, b2 = nodesAt(to + 4)
    if not (a1 and b1) then return false end
    local best
    for _, na in ipairs({ a1, a2 }) do
      for _, nb in ipairs({ b1, b2 }) do
        local path = map.getPath(na, nb)
        if type(path) == 'table' and #path >= 1 then
          local L = 0
          for i = 2, #path do
            local A, B = m.nodes[path[i - 1]], m.nodes[path[i]]
            if A and B then L = L + A.pos:distance(B.pos) end
          end
          if not best or L < best then best = L end
        end
      end
    end
    return best ~= nil and best <= 3 * (to - from) + 100
  end)
  if okG and joinedByRoad then return true end
  local ok, res = pcall(function()
    for s2 = from, to, 4 do
      local x, y = gpos(trackRef, s2)
      if not x then return false end
      local z = core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0
      local _, _, d = map.findClosestRoad(vec3(x, y, z))
      if not d or d > M.CUT_ROAD_M then return false end
    end
    return true
  end)
  return ok and res == true
end
local function closeRun(endS)
  if not run then return end
  local from, to = run.from, run.to or endS
  local joined = run.joined
  run = nil
  if not joined and cornerCut(from, to) then
    log('I', TAG, ('pathgen: %.0f-%.0f m es la carretera (el trazado corta la curva), sin camino generado'):format(from, to))
    return
  end
  if to - from >= M.MIN_GAP_M or (joined and to - from > 2) then emit(from, to, joined, false) end
end

-- clasifica en orden, desde la salida, lo que queda cerca del coche
local function classify(t, tb, along, cx, cy)
  trackRef = t
  local step = M.SCAN_STEP_M
  local total = endAt(t)
  local kMax = math.floor(total / step)
  local n = 0
  while scanK <= kMax and n < 120 do
    local s = scanK * step
    if s > along + M.AHEAD_M + 40 then break end
    local x, y = gpos(t, s)
    if not x then break end
    if (x - cx) ^ 2 + (y - cy) ^ 2 > M.CLASSIFY_NEAR_M ^ 2 then
      -- lejos: si queda por detrás (el coche apareció más adelante), se salta; si queda por delante, se espera
      if s < along - 100 then closeRun(s) scanK = math.floor((along - 60) / step) n = n + 1 goto continue end
      break
    end
    do
      local x2, y2 = gpos(t, s + 2)
      local dx, dy = x2 - x, y2 - y
      local l = math.sqrt(dx * dx + dy * dy)
      if l < 0.01 then dx, dy, l = 1, 0, 1 end
      local r, rad, ax, ay, off = roadAt(tb, x, y, dx / l, dy / l)
      if r == nil then break end

      if r and rad then pcall(narrowing, s, rad, ax, ay, dx / l, dy / l, t.total) end
      status[scanK] = r
      if not r then
        if not run then run = { from = s } end
        run.to, run.road = nil, 0
        -- (22-nov: el hueco del puerto a la meta mide más de 1 km y no se cerraba hasta el final: nunca se hacía) por trozos
        if s - run.from >= M.CHUNK_M then
          emit(run.from, s, run.joined, true)
          run.from, run.joined = s, true
        end
      elseif run then
        run.to = run.to or s
        run.road = (run.road or 0) + step
        if run.road >= M.JOIN_M then closeRun(s) end
      end
      scanK = scanK + 1
      n = n + 1
    end
    ::continue::
  end
  if scanK > kMax then closeRun(total) end
end

-- ---- construcción de un hueco ---------------------------------------------------------------------------------------------

local function lerp(a, b, k) return a + (b - a) * math.max(0, math.min(1, k)) end

local function samples(t, tb, sec)
  -- (22-nov: con solo 8 m de margen, la rampa de un puente cercano al principio del hueco no cabía y dejaba un escalón de
  -- 0,18 m) el perfil se calcula LEAD_M más allá de cada extremo; pintar y despejar, solo en el hueco
  local s0 = math.max(0, sec.from - M.LEAD_M)
  local s1 = math.min(endAt(t), sec.to + M.LEAD_M)
  local S = {}
  local s = s0
  while s <= s1 + 0.01 do
    local x, y = gpos(t, s)
    if not x or not inBlock(tb, x, y) then return nil end
    S[#S + 1] = { s = s, x = x, y = y }
    s = s + M.STEP_M
  end
  if #S < 8 then return nil end
  for i, p in ipairs(S) do
    local q0, q1 = S[math.max(1, i - 2)], S[math.min(#S, i + 2)]
    local dx, dy = q1.x - q0.x, q1.y - q0.y
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 0.01 then dx, dy, l = 1, 0, 1 end
    p.dx, p.dy = dx / l, dy / l
    p.nx, p.ny = p.dy, -p.dx
    -- (23-nov) la altura ORIGINAL si ya se tocó esa casilla: al rehacer un trozo (Earth recarga, verify) el fondo del agua que
    -- la rampa de la orilla levantó no debe contar como tierra
    local rec = cells[math.floor(p.x + 0.5) .. ':' .. math.floor(p.y + 0.5)]
    p.th = (rec and rec.h0 and rec.h0 < M.WATER_Z) and rec.h0 or th(p.x, p.y)
    if not p.th then return nil end
    -- (23-nov, el usuario: "calzada a la altura del suelo del hielo del río; un montículo por encima no") el eje del DEM puede
    -- ir sobre un terraplén 1-2 m por encima de un río helado: si a ±7 m el terreno es fondo de agua y el eje queda
    -- más de 0,8 m por encima, la calzada va a la altura del hielo (el de los lados)
    if not p.th_ice then
      local function orig(x, y)
        local r = cells[math.floor(x + 0.5) .. ':' .. math.floor(y + 0.5)]
        return (r and r.h0) or th(x, y)
      end
      local ha, hb = orig(p.x + p.nx * 7, p.y + p.ny * 7), orig(p.x - p.nx * 7, p.y - p.ny * 7)
      if ha and hb and ha < M.WATER_Z and hb < M.WATER_Z and p.th > math.max(ha, hb) + 0.8 then
        p.th, p.ice = (ha + hb) / 2, true
      end
    end
  end
  return S
end

-- NORMA (22-nov, el usuario: "no se sigue el camino de tierra y se desvía por fuera; no debe pasar nunca si no está
-- indicado"): si junto al trazado (hasta BAND_M a cada lado) hay un camino pintado en el terreno (materiales 0, 2 o 6, de
-- 2 m de ancho o más), el eje va por el centro de ESE camino, no por el trazado. Devuelve el desplazamiento lateral o nil.
M.BAND_M = 10
M.BAND_SLEW = 0.12
local function bandAt(tb, p, ref)
  local runs, cur = {}, nil
  for j = -M.BAND_M, M.BAND_M, 0.5 do
    -- (el material ORIGINAL: lo que ya ha pintado otro trozo no cuenta, o cada trozo vería una banda distinta y los ejes de
    -- dos trozos vecinos no coincidirían — medido en la pasada de prueba: escalón de 1,4 m en la junta de 2495 m)
    local bx, by = p.x + p.nx * j, p.y + p.ny * j
    local rec = cells[math.floor(bx + 0.5) .. ':' .. math.floor(by + 0.5)]
    local okM, mi = true, rec and rec.m0
    if mi == nil then okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(bx, by, 0)) end) end
    if okM and M.ROAD_MATS[mi] then
      if not cur then cur = { a = j, b = j } runs[#runs + 1] = cur end
      cur.b = j
    else cur = nil end
  end
  local best
  for _, r in ipairs(runs) do
    if r.b - r.a >= 2 then
      -- (una banda muy ancha —una explanada, un aparcamiento—: el punto más cercano al trazado dentro de ella)
      local c = (r.a + r.b) / 2
      if r.b - r.a > 8 then c = math.max(r.a + 3, math.min(r.b - 3, ref or 0)) end
      -- (la banda más cercana a la del punto anterior: sin saltar de un camino a otro)
      if not best or math.abs(c - (ref or 0)) < math.abs(best - (ref or 0)) then best = c end
    end
  end
  return best
end
local function followBand(tb, S)
  local N = #S
  local raw = {}
  local ref = 0
  for i, p in ipairs(S) do
    local c = bandAt(tb, p, ref)
    -- (un salto de más de 3 m respecto al punto anterior es otro camino: se ignora)
    if c and math.abs(c - ref) > 3 and i > 1 and raw[i - 1] then c = nil end
    raw[i] = c
    if c then ref = c end
  end
  -- donde no hay banda, el desplazamiento del último punto con banda se apaga en 15 m (hacia delante y hacia atrás)
  local off = {}
  local function spread(from, to, st)
    local last, dist = nil, 0
    for k = from, to, st do
      if raw[k] then last, dist = raw[k], 0 off[k] = raw[k]
      elseif last then
        dist = dist + M.STEP_M
        local o = dist < 15 and last * (1 - dist / 15) or 0
        if not off[k] or math.abs(o) > math.abs(off[k]) then off[k] = o end
      end
    end
  end
  spread(1, N, 1)
  spread(N, 1, -1)
  -- (probado en el puerto: con el desplazamiento saltando 1-2 m entre puntos seguidos, en una ladera, el eje hacía eses y
  -- dejaba escalones de más de 1 m) el eje no se mueve de lado más de BAND_SLEW por metro avanzado, y se promedia ±6 m
  local slew = M.BAND_SLEW * M.STEP_M
  for k = 1, N do off[k] = off[k] or 0 end
  for k = 2, N do off[k] = math.max(off[k - 1] - slew, math.min(off[k - 1] + slew, off[k])) end
  for k = N - 1, 1, -1 do off[k] = math.max(off[k + 1] - slew, math.min(off[k + 1] + slew, off[k])) end
  local w = math.floor(6 / M.STEP_M)
  for i, p in ipairs(S) do
    local sum, n = 0, 0
    for q = math.max(1, i - w), math.min(N, i + w) do sum, n = sum + (off[q] or 0), n + 1 end
    local o = sum / n
    if math.abs(o) > 0.05 then
      p.x, p.y = p.x + p.nx * o, p.y + p.ny * o
      p.th = th(p.x, p.y) or p.th
      p.band = o
    end
  end
end

-- El tablero de un puente en el corte transversal de `p` (rayos desde `top` hacia abajo): algo sólido `minUp` m o más por
-- encima del terreno y cerca de la cota `near`. Devuelve su centro (c, desplazamiento lateral), la media anchura ÚTIL (hw)
-- y la altura del SUELO (h). (22-nov, el usuario: "en la entrada se ha quedado muy alto y en la salida bajo": el puente es
-- un cajón con muretes; antes se tomaba la media de todo —muretes incluidos— y una sola altura para todo el puente.)
local function deckAt(p, top, minUp, near, aroundC)
  local runs, cur = {}, nil
  for j = -8, 8, 0.25 do
    local px, py = p.x + p.nx * j, p.y + p.ny * j
    local tt = th(px, py)
    local sf = tt and be:getSurfaceHeightBelow(vec3(px, py, top))
    local deck = tt and type(sf) == 'number' and sf - tt > minUp and math.abs(sf - near) < 2.5
    if deck then
      if not cur then cur = { a = j, b = j, hs = {} } runs[#runs + 1] = cur end
      cur.b = j
      cur.hs[#cur.hs + 1] = { j, sf }
    else cur = nil end
  end
  local best
  for _, r in ipairs(runs) do
    if r.b - r.a >= 1.5 then
      local c = (r.a + r.b) / 2
      local ref = aroundC or 0
      if not best or math.abs(c - ref) < math.abs(best.c0 - ref) then best = { c0 = c, r = r } end
    end
  end
  if not best then return nil end
  -- el suelo: lo más bajo de la franja; lo útil: lo que está a su altura (los muretes de los lados quedan fuera)
  local floor = 1e9
  for _, e in ipairs(best.r.hs) do if e[2] < floor then floor = e[2] end end
  local fa, fb
  for _, e in ipairs(best.r.hs) do
    if e[2] <= floor + 0.15 then fa = fa or e[1] fb = e[1] end
  end
  if not fa or fb - fa < 1.2 then fa, fb = best.r.a, best.r.b end
  return { c = (fa + fb) / 2, hw = (fb - fa) / 2, h = floor }
end

-- vaguadas y puentes: en una vaguada se busca el tablero a los lados del eje
-- (4-dic) se llamaba «bridges» y tapaba al módulo earthRaid/bridges: barrelPair fallaba al llamar a bridges.pushOut
local function markBridges(S)
  local N = #S
  local w = math.floor(30 / M.STEP_M)
  for i, p in ipairs(S) do
    local mb, mf = -1e9, -1e9
    for k = math.max(1, i - w), i do if S[k].th > mb then mb = S[k].th end end
    for k = i, math.min(N, i + w) do if S[k].th > mf then mf = S[k].th end end
    p.level = math.min(mb, mf)
    p.dip = p.th < p.level - M.DIP_M
  end
  for _, p in ipairs(S) do
    if p.dip then
      local best = deckAt(p, p.level + 2.5, 0.8, p.level)
      if best then p.bridge, p.off, p.bw, p.deck = true, best.c, best.hw, best.h end
    end
  end
  -- un tablero de verdad dura al menos 4 m; lo suelto (un tronco, una roca) no es puente
  local i = 1
  local minN = math.floor(4 / M.STEP_M)
  while i <= N do
    if S[i].bridge then
      local j = i
      while j <= N and S[j].bridge do j = j + 1 end
      if j - i < minN then for k = i, j - 1 do S[k].bridge, S[k].off = nil, nil end end
      i = j
    else i = i + 1 end
  end
  -- el tablero sigue sobre las orillas (ahí el terreno ya no es vaguada): se alarga el puente hacia los dos lados mientras
  -- siga habiendo tablero, para no enterrar ni levantar sus extremos
  local function extend(from, st)
    local last = S[from]
    local k = from + st
    local n = 0
    while k >= 1 and k <= N and n < math.floor(25 / M.STEP_M) and not S[k].bridge do
      local d = deckAt(S[k], last.deck + 1.5, 0.06, last.deck, last.off)
      if not d or math.abs(d.c - last.off) > 1.0 or math.abs(d.h - last.deck) > 0.6 then break end
      S[k].bridge, S[k].off, S[k].bw, S[k].deck, S[k].dip = true, d.c, d.hw, d.h, false
      last = S[k]
      k, n = k + st, n + 1
    end
  end
  i = 1
  while i <= N do
    if S[i].bridge then
      local j = i
      while j <= N and S[j].bridge do j = j + 1 end
      extend(i, -1)
      extend(j - 1, 1)
      while j <= N and S[j].bridge do j = j + 1 end
      i = j
    else i = i + 1 end
  end
  -- por puente: el desplazamiento y la anchura medios (el tablero es recto) y la altura del suelo PUNTO A PUNTO (el tablero
  -- puede ir en pendiente), suavizada 1 m para quitar el ruido de los rayos
  i = 1
  while i <= N do
    if S[i].bridge then
      local j, so, sw = i, 0, 0
      while j <= N and S[j].bridge do so, sw = so + S[j].off, sw + S[j].bw j = j + 1 end
      local n = j - i
      local raw = {}
      for k = i, j - 1 do raw[k] = S[k].deck end
      for k = i, j - 1 do
        local sum, c = 0, 0
        for q = math.max(i, k - 1), math.min(j - 1, k + 1) do sum, c = sum + raw[q], c + 1 end
        S[k].off, S[k].bw, S[k].deck = so / n, sw / n, sum / c
      end
      M.stats.bridges = M.stats.bridges + 1
      i = j
    else i = i + 1 end
  end
  local function spread(from, to, st)
    local last, dist = nil, 0
    for k = from, to, st do
      local p = S[k]
      if p.bridge then last, dist = p, 0
      elseif last then
        dist = dist + M.STEP_M
        if dist < M.BRIDGE_SHIFT_M then
          local o = last.off * (1 - dist / M.BRIDGE_SHIFT_M)
          if math.abs(o) > math.abs(p.off or 0) then p.off = o end
        end
      end
    end
  end
  spread(1, N, 1)
  spread(N, 1, -1)
  for _, p in ipairs(S) do
    if p.off and math.abs(p.off) > 0.01 then
      p.x, p.y = p.x + p.nx * p.off, p.y + p.ny * p.off
      if not p.bridge then p.th = th(p.x, p.y) or p.th end
    end
  end
end

-- perfil longitudinal de la explanada
M.SIDE_BLEND_MAX_M = 10
M.SMOOTH_AFTER_M = 30      -- ventana de suavizado tras la meta (campo abierto)
M.AFTER_END_RAISE_M = 1.4   -- (23-nov) subida final al borde de la calle
M.AFTER_GRADE = 0.12       -- pendiente máxima del camino tras la meta
M.SHORE_SLOPE = 0.06       -- pendiente máxima de la orilla (fondo del agua -> tierra)
M.WATER_Z = 0.3            -- por debajo, fondo de río/bahía: se conduce sobre él tal cual
M.BANK_GAIN = 0.35
M.BANK_MAX = 0.06
M.BANK_SMOOTH_M = 20
-- (23-nov, el usuario, con la foto de los barcos: "el terreno debería quedar un poco más bajo que el nivel del agua que
-- vemos") nivel del mar en un punto: el WaterBlock bngEarthSea_* más cercano (el nivel cambia de una teselas a otra: 0,1..1,5).
M.WATER_BED_M = 0.25       -- el fondo del camino por el agua queda tanto por debajo de la superficie
M.WATER_GRADE = 0.15       -- pendiente máxima de la orilla al fondo del camino por el agua
local seaList
local function seaZ(x, y)
  if not seaList then
    seaList = {}
    for _, n in ipairs(scenetree.findClassObjects('WaterBlock') or {}) do
      local w = scenetree.findObject(n)
      if w and tostring(n):find('^bngEarthSea') then
        local p, sc = w:getPosition(), w:getScale()
        if sc.x < 1000 and math.abs(p.z) < 30 then seaList[#seaList + 1] = { x = p.x, y = p.y, h = sc.x / 2, z = p.z, L = sc.x } end
      end
    end
  end
  local best, bm
  for _, b in ipairs(seaList) do
    local m = math.max(math.abs(x - b.x), math.abs(y - b.y)) - b.h
    if m < 60 and (not best or m < bm - 0.01 or (math.abs(m - bm) <= 0.01 and b.L < best.L)) then best, bm = b, m end
  end
  return best and best.z or nil
end
function M.resetSea() seaList = nil end

local function profile(S, sec)
  local N = #S
  local WZ = seaZ(S[math.floor(N / 2)].x, S[math.floor(N / 2)].y)
  sec.sea = WZ
  -- (23-nov, el usuario, con el río helado: "la calzada a la altura del suelo del hielo, sin montículo") con nieve el agua es
  -- hielo y se conduce sobre el fondo tal cual (el WaterBlock queda ~2 m por encima: calzada justo bajo su superficie = terraplén)
  local frozen = sec.snow == true
  if frozen then WZ = nil end
  local waterTh = WZ and (WZ + 0.05) or M.WATER_Z
  -- (23-nov) agua = la tirada de puntos bajo WATER_Z que toca un extremo del trozo (el río o la bahía por donde va el
  -- tramo); una hondonada suelta en medio es tierra y se rellena como siempre
  do
    local i = 1
    while i <= N and S[i].th < waterTh do S[i].water = true i = i + 1 end
    local j = N
    while j > i and S[j].th < waterTh do S[j].water = true j = j - 1 end
    -- tramos de agua en medio (una ensenada que el camino cruza): tiradas de 3 m o más bajo la superficie
    if WZ or frozen then
      local k = i
      while k <= j do
        if S[k].th < waterTh then
          local e = k
          while e <= j and S[e].th < waterTh do e = e + 1 end
          if (e - k) * M.STEP_M >= 3 then for q = k, e - 1 do S[q].water = true end end
          k = e
        else k = k + 1 end
      end
    end
  end
  for _, p in ipairs(S) do if p.ice and not p.bridge then p.water = true end end
  -- vaguada sin puente: relleno entre las dos orillas
  local i = 1
  while i <= N do
    if S[i].dip and not S[i].bridge then
      local j = i
      while j <= N and S[j].dip and not S[j].bridge do j = j + 1 end
      local h0 = S[math.max(1, i - 1)].bridge and S[math.max(1, i - 1)].deck or S[math.max(1, i - 1)].th
      local h1 = S[math.min(N, j)].bridge and S[math.min(N, j)].deck or S[math.min(N, j)].th
      for k = i, j - 1 do S[k].base, S[k].fill = lerp(h0, h1, (k - i + 1) / (j - i + 1)), true end
      i = j
    else i = i + 1 end
  end
  for _, p in ipairs(S) do p.base = p.base or (p.bridge and p.deck or p.th) end
  -- (23-nov, el usuario: "el camino de salida del río está demasiado bacheado, aplánalo") tras la meta el camino va por
  -- campo abierto: ventana de suavizado mucho mayor
  local afterFinish = T and sec.from >= T.total - 10
  local hasWater = false
  for _, p in ipairs(S) do if p.water then hasWater = true break end end
  local OV = hasWater and 24 or M.OVERLAP_M     -- con agua el enganche con el camino real es más largo (sin escalón)
  local natural = M.editStage and not hasWater and not afterFinish
  if natural then for _, p in ipairs(S) do if p.bridge then natural = false break end end end
  local w = math.floor((afterFinish and M.SMOOTH_AFTER_M or (natural and M.NATURAL_SMOOTH_M) or M.SMOOTH_M) / M.STEP_M)
  for k, p in ipairs(S) do
    if p.bridge then p.H = p.deck
    elseif p.water then
      -- (23-nov) bajo el agua: el fondo del camino queda WATER_BED_M por debajo de la superficie (sube o baja el terreno
      -- hasta ahí); sin WaterBlock cerca se deja el fondo como está (salvo la rampa de la orilla)
      if WZ then
        p.H = math.min(WZ, seaZ(p.x, p.y) or WZ) - M.WATER_BED_M   -- por punto: cada tesela del mar tiene su cota (0,1–1,5)
        if math.abs(p.H - p.th) > 0.05 then p.ramp = true end
      elseif frozen then
        -- (23-nov) río helado: el fondo de Earth cambia a saltos de una tesela a otra (hasta 0,7 m); la calzada va con la
        -- media de ±SMOOTH_M/2 m de agua (plana, sin escalones ni montículo) y el borde se funde con el fondo
        local sum, n = 0, 0
        for q = math.max(1, k - w), math.min(N, k + w) do
          if S[q].water then sum, n = sum + S[q].th, n + 1 end
        end
        p.H = n > 0 and sum / n or p.th
        if math.abs(p.H - p.th) > 0.05 then p.ramp = true end
      else p.H = p.th end
    else
      local sum, n = 0, 0
      for q = math.max(1, k - w), math.min(N, k + w) do
        if not S[q].water then sum, n = sum + S[q].base, n + 1 end
      end
      p.H = n > 0 and sum / n or p.th
      if natural and p.th then p.H = p.H + (p.th - p.H) * M.NATURAL_KEEP end   -- MARK:path-natural
      -- en los solapes con el camino real, de vuelta al terreno que hay
      -- (no en el extremo que sigue en otro trozo del mismo hueco)
      -- (también entre trozos del mismo hueco: cada trozo empieza y acaba LEAD_M dentro del vecino, sobre lo que el vecino
      -- ya dejó llano, y ahí vuelve a la altura que hay: sin escalón en la junta — medido: 0,15 m sin esto)
      if p.s < S[1].s + OV then p.H = lerp(p.th, p.H, (p.s - S[1].s) / OV)
      elseif p.s > S[N].s - OV then p.H = lerp(p.th, p.H, (S[N].s - p.s) / OV) end
    end
  end
  -- Pendiente máxima tras la meta (23-nov, "hay un escalón por el que no permite subir"): el camino que sube de la orilla
  -- a la calle no cambia de altura más de AFTER_GRADE por metro, ni de ida ni de vuelta (la calle va 13 m por encima del mar)
  if afterFinish then
    -- el extremo (borde de la calle) queda en el pie del talud: se sube hasta la altura de la calzada (el talud sube ~1,7 m en 4 m)
    if T.afterFixed and T.after and S[N].s >= T.total + T.after.total - 1 then S[N].H = S[N].th + M.AFTER_END_RAISE_M end
    local g = M.AFTER_GRADE * M.STEP_M
    for k = 2, N do
      local p, q = S[k], S[k - 1]
      if not p.water and not p.bridge then p.H = math.max(q.H - g, math.min(q.H + g, p.H)) end
    end
    for k = N - 1, 1, -1 do
      local p, q = S[k], S[k + 1]
      if not p.water and not p.bridge then p.H = math.max(q.H - g, math.min(q.H + g, p.H)) end
    end
  end
  -- Con agua en el trozo: del fondo del camino a las dos orillas, la altura no cambia más de WATER_GRADE por metro (se
  -- excava el borde de la orilla si hace falta); los extremos (el camino real) y el fondo, fijos.
  if hasWater then
    local g = M.WATER_GRADE * M.STEP_M
    for k = 2, N - 1 do
      local p, q = S[k], S[k - 1]
      if not p.water and not p.bridge then p.H = math.max(q.H - g, math.min(q.H + g, p.H)) end
    end
    for k = N - 1, 2, -1 do
      local p, q = S[k], S[k + 1]
      if not p.water and not p.bridge then p.H = math.max(q.H - g, math.min(q.H + g, p.H)) end
    end
  end
  -- Orilla (23-nov, "hay un escalón por el que no permite subir"): el fondo del agua (una meseta plana) choca con la costa
  -- del relieve de tierra (hasta 3 m de corte). Desde el primer punto de tierra, hacia el agua, el fondo se levanta con una
  -- rampa de SHORE_SLOPE por metro hasta enlazar con el fondo; y hacia tierra la altura no se aleja más de esa pendiente.
  do
    local maxS = M.SHORE_SLOPE * M.STEP_M
    local function shore(kL, dir)         -- kL: primer punto de tierra; dir: sentido hacia el agua (-1 o 1)
      local hL = S[kL].H
      local k, n = kL + dir, 0
      while k >= 1 and k <= N and S[k].water do
        n = n + 1
        local want = hL - maxS * n
        if want > S[k].th + 0.02 then S[k].H, S[k].ramp = want, true else break end
        k = k + dir
      end
    end
    local i = 1
    while i <= N and S[i].water do i = i + 1 end
    if i > 1 and i <= N and not WZ then shore(i, -1) end
    local j = N
    while j >= 1 and S[j].water do j = j - 1 end
    if j < N and j >= 1 and not WZ then shore(j, 1) end
  end
  -- Rampas de entrada y salida de cada puente (22-nov, medido: el tablero empieza 2,6 m por debajo de la orilla y con una
  -- rampa fija de 12 m quedaba una bajada del 30 %): desde el suelo del tablero hacia fuera, el terreno no cambia más de
  -- RAMP_SLOPE por metro; la rampa mide lo que haga falta (desmonte o terraplén) y acaba donde alcanza el perfil normal.
  local maxStep = M.RAMP_SLOPE * M.STEP_M
  local function ramp(e, dir)
    local prev = S[e].deck - 0.03
    local inner = S[e - dir]
    local dPrev = (inner and inner.bridge and inner.deck) and (S[e].deck - inner.deck) or 0   -- la pendiente del tablero
    local acc = M.RAMP_EASE * M.STEP_M * M.STEP_M
    local k = e + dir
    local n = 0
    local edge = math.floor(M.OVERLAP_M / M.STEP_M)
    while k > edge and k <= N - edge and not S[k].bridge and n < math.floor(M.RAMP_MAX_M / M.STEP_M) do
      local want = S[k].H - prev
      if math.abs(want - dPrev) <= acc and math.abs(want) <= maxStep then break end
      local st = math.max(dPrev - acc, math.min(dPrev + acc, want))
      st = math.max(-maxStep, math.min(maxStep, st))
      local h = prev + st
      S[k].H, prev, dPrev = h, h, st
      k, n = k + dir, n + 1
    end
  end
  for k = 1, N do
    if S[k].bridge then
      if k > 1 and not S[k - 1].bridge then ramp(k, -1) end
      if k < N and not S[k + 1].bridge then ramp(k, 1) end
    end
  end
  -- donde el camino va en desmonte o terraplén, el talud de los lados más tendido (1,5 m de ancho por metro de desnivel)
  for _, p in ipairs(S) do
    p.blend = math.max(M.BLEND_M, math.min(M.BLEND_MAX_M, M.BLEND_M + 1.5 * math.abs(p.H - p.th)))
  end
  -- NORMA (22-nov, el usuario, km 2,7: "hace un desnivel extraño; aplánalo o peráltalo contra el montículo para nivelarlo
  -- poco a poco durante la curva"). A media ladera el camino quedaba como una repisa plana con un corte del 50 % a 3 m
  -- del eje. Ahora, por cada lado, el talud se tiende según el desnivel que tiene que salvar (2 m de ancho por metro,
  -- hasta SIDE_BLEND_MAX_M) y la calzada se peralta hacia la ladera (BANK_GAIN de la pendiente transversal del terreno,
  -- como mucho BANK_MAX), entrando y saliendo poco a poco (media de ±BANK_SMOOTH_M) y a cero en puentes y extremos.
  local off = M.HALF_M + 3
  for _, p in ipairs(S) do
    local hl, hr = th(p.x + p.nx * off, p.y + p.ny * off), th(p.x - p.nx * off, p.y - p.ny * off)
    if hl and hr and not p.bridge and hl > -10 and hr > -10 then
      p.bl = math.max(p.blend, math.min(M.SIDE_BLEND_MAX_M, M.BLEND_M + 2 * math.abs(hl - p.H)))
      p.br = math.max(p.blend, math.min(M.SIDE_BLEND_MAX_M, M.BLEND_M + 2 * math.abs(hr - p.H)))
      p.bank0 = math.max(-M.BANK_MAX, math.min(M.BANK_MAX, M.BANK_GAIN * (hl - hr) / (2 * off)))
    else p.bl, p.br, p.bank0 = p.blend, p.blend, 0 end
  end
  local wb = math.floor(M.BANK_SMOOTH_M / M.STEP_M)
  for k, p in ipairs(S) do
    local sb, sl, sr, n = 0, 0, 0, 0
    for q = math.max(1, k - wb), math.min(N, k + wb) do sb, sl, sr, n = sb + S[q].bank0, sl + S[q].bl, sr + S[q].br, n + 1 end
    local e = math.max(0, math.min(1, math.min(p.s - S[1].s, S[N].s - p.s) / (M.OVERLAP_M + 12)))
    -- MARK:path-natural (14-dic, el usuario: «sigue bastante bacheada, igual que las carreteras de origen y destino»)
    -- medido: los caminos de Earth son planos de lado a lado (0,2 cm entre rodadas); con peralte el nuestro daba 5–8 cm
    p.bank = (p.bridge or natural) and 0 or sb / n * e
    p.sbl, p.sbr = sl / n, sr / n
  end
  for _, p in ipairs(S) do p.blend = math.max(p.blend, p.sbl, p.sbr) end
end

local postQ = {}           -- pasos pendientes tras hacer un trozo (MARK:build-steps)
local function applyTerrain(tb, S, sec)
  local C = {}
  for _, p in ipairs(S) do
    local reach = M.HALF_M + (p.blend or M.BLEND_M)
    for j = -reach, reach, 0.5 do
      local cx, cy = math.floor(p.x + p.nx * j + 0.5), math.floor(p.y + p.ny * j + 0.5)
      local key = cx .. ':' .. cy
      local aj = math.abs(j)
      local r = C[key]
      if not r or aj < r.j then
        local sg = j >= 0 and 1 or -1
        local bl = (sg > 0 and p.sbl or p.sbr) or p.blend or M.BLEND_M
        -- (peralte: la altura sigue la inclinación hasta el borde de la calzada; el talud parte de la altura del borde)
        C[key] = { x = cx, y = cy, j = aj, H = p.H + (p.bank or 0) * sg * math.min(aj, M.HALF_M), bridge = p.bridge, s = p.s, blend = bl, water = p.water, ramp = p.ramp }
      end
    end
  end
  local n = 0
  local probe = {}
  for key, r in pairs(C) do
    if not r.bridge then
      local cur = th(r.x, r.y)
      if cur then   -- (23-nov) sin lo que sumaron los bancos de nieve: lo original es el terreno sin banco
        local okW, W = pcall(require, 'earthRaid/winter')
        if okW and W.bankAdd then cur = cur - (W.bankAdd(r.x, r.y) or 0) end
      end
      -- (23-nov, probado: el coche se quedó atascado en el río helado) el fondo de agua que no se modifica se pinta igual con el
      -- material del camino: el original (barro, bngEarthGroundMud) pasa a ser MUD profundo con la nieve
      if cur and r.water and not r.ramp and r.s >= sec.from - 2 and r.s <= sec.to + 2 and r.j <= M.HALF_M + 0.5 then
        local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(r.x, r.y, 0)) end)
        local want = sec.snow and M.MAT_ICE or sec.mat or M.MAT_ROAD   -- (23-nov, el usuario: sobre el río helado, de HIELO)
        if okM and mi ~= 0 then
          local rec = cells[key]
          if not rec then rec = { x = r.x, y = r.y, h0 = cur, h1 = cur } cells[key] = rec M.stats.cells = M.stats.cells + 1 end
          if rec.m0 == nil then rec.m0 = mi end
          rec.m1 = want
          if mi ~= want then pcall(function() tb:setMaterialIdxWs(vec3(r.x, r.y, 0), want) end) end
          -- testigos para que verify() vuelva a pintar si Earth pisa el material (medido: el 70 % se perdía en el río)
          probe.pw = (probe.pw or 0) + 1
          if r.j < 0.6 and #probe < 6 and probe.pw % 150 == 1 then probe[#probe + 1] = rec end
        end
      end
      if cur and (not r.water or r.ramp) then   -- (23-nov) el fondo del agua (río/bahía) no se modifica, salvo la rampa de la orilla
        local rec = cells[key]
        if not rec then rec = { x = r.x, y = r.y, h0 = cur } cells[key] = rec M.stats.cells = M.stats.cells + 1
        elseif not rec.h1 or math.abs(cur - rec.h1) > 0.05 then rec.h0 = cur end   -- Earth lo recargó: el de ahora es el original
        local wgt = r.j <= M.HALF_M and 1 or math.max(0, (M.HALF_M + r.blend - r.j) / r.blend)
        -- MARK:path-natural (14-dic, medido: 4,5 cm de balanceo en los 80 m que comparten dos trozos seguidos) el talud de
        -- este trozo no devuelve al relieve original lo que el trozo vecino ya dejó llano: parte de lo que hay ahora
        local base = (rec.sec and rec.sec ~= sec and rec.h1 and cur and math.abs(cur - rec.h1) <= 0.05) and cur or rec.h0
        rec.h1 = base * (1 - wgt) + r.H * wgt
        rec.sec = sec
        pcall(function() tb:setHeightWs(vec3(r.x, r.y, 0), rec.h1) end)
        -- el camino pintado: solo en el hueco (en los solapes ya hay camino) y nunca encima de asfalto o de otro camino
        if not sec.noPaint and r.s >= sec.from - 2 and r.s <= sec.to + 2 and r.j <= M.HALF_M + 0.5 then
          local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(r.x, r.y, 0)) end)
          if okM and mi ~= 0 then
            local want = (r.water and sec.snow) and M.MAT_ICE or sec.mat or M.MAT_ROAD
            rec.m1 = want
            if mi ~= want then
              if rec.m0 == nil then rec.m0 = mi end
              pcall(function() tb:setMaterialIdxWs(vec3(r.x, r.y, 0), want) end)
            end
          end
        end
        n = n + 1
        if r.j < 0.6 and (#probe == 0 or n % 400 == 0) and #probe < 6 then probe[#probe + 1] = rec end
      end
    end
  end
  gridUpdate(tb, bbox(C))
  M.regrass()
  sec.probe = probe
  -- las celdas de este trozo, para volver a ponerlas tal cual si Earth las pisa (reapply)
  local list = {}
  for key, r in pairs(C) do if not r.bridge and cells[key] and cells[key].h1 then list[#list + 1] = cells[key] end end
  sec.cells = list
  return n
end

-- Earth ha pisado el trozo: se vuelven a poner solo las celdas que han cambiado, con las alturas y materiales ya calculados.
-- Nada más (22-nov, medido: rehacer el trozo entero en cada fotograma —perfil, bosque, hierba, rodadas, objetos— fueron 692
-- reconstrucciones en una pasada y una caída de FPS seria; esto cuesta 1-4 ms y solo cuando hace falta).
local lastGrass = 0
local function reapply(tb, sec, noGrid)
  local n = 0
  local x0, y0, x1, y1
  local function touched(rec)
    n = n + 1
    x0, y0 = math.min(x0 or rec.x, rec.x), math.min(y0 or rec.y, rec.y)
    x1, y1 = math.max(x1 or rec.x, rec.x), math.max(y1 or rec.y, rec.y)
  end
  for _, rec in ipairs(sec.cells or {}) do
    if inBlock(tb, rec.x, rec.y) then
      local cur = th(rec.x, rec.y)
      if cur and math.abs(cur - rec.h1) > 0.03 then
        pcall(function() tb:setHeightWs(vec3(rec.x, rec.y, 0), rec.h1) end)
        touched(rec)
      end
      if rec.m1 then
        local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(rec.x, rec.y, 0)) end)
        if okM and mi ~= rec.m1 then
          pcall(function() tb:setMaterialIdxWs(vec3(rec.x, rec.y, 0), rec.m1) end)
          touched(rec)
        end
      end
    end
  end
  if n > 0 and not noGrid then
    -- (solo la zona de las celdas repuestas, no la del trozo entero)
    gridUpdate(tb, x0, y0, x1, y1)
    -- la hierba, como mucho cada 5 s
    if os.clock() - lastGrass > 5 then lastGrass = os.clock() M.regrass() end
  end
  return n, x0, y0, x1, y1
end

-- La hierba (GroundCover) no se entera sola de que el terreno ha cambiado: se queda flotando donde se ha rebajado y sigue
-- saliendo sobre el camino (22-nov, el usuario: "el césped sale volando"). postApply la vuelve a sembrar sobre el terreno
-- y los materiales de ahora.
function M.regrass()
  for _, n in ipairs(scenetree.findClassObjects('GroundCover') or {}) do
    local g = scenetree.findObject(n)
    if g then pcall(function() g:postApply() end) end
  end
end

-- Comprobación de que se puede pasar: el perfil de la superficie por el eje (terreno o tablero), cada 0,5 m. Devuelve el
-- mayor escalón entre dos puntos seguidos (m), dónde, y la mayor pendiente en 3 m (%).
function M.checkSection(sec)
  local S = sec.S
  if not S then return nil end
  local prev, worst, at, slope = nil, 0, nil, 0
  local hs = {}
  for i, p in ipairs(S) do
    local tt = th(p.x, p.y) or p.H
    local sf = be:getSurfaceHeightBelow(vec3(p.x, p.y, (p.bridge and p.deck or tt) + 1.5))
    local h = (type(sf) == 'number' and sf > tt - 0.2 and sf < tt + 8) and sf or tt
    hs[i] = h
    if prev and math.abs(h - prev) > worst then worst, at = math.abs(h - prev), p.s end
    prev = h
  end
  local k = math.floor(3 / M.STEP_M)
  for i = 1, #hs - k do
    local sl = math.abs(hs[i + k] - hs[i]) / (k * M.STEP_M) * 100
    if sl > slope then slope = sl end
  end
  return worst, at, slope
end

local function nearestSample(S, x, y)
  local bi, bd = 1, 1e18
  for i = 1, #S, 2 do
    local d = (S[i].x - x) ^ 2 + (S[i].y - y) ^ 2
    if d < bd then bi, bd = i, d end
  end
  return bi, math.sqrt(bd)
end

-- despeje del bosque; devuelve lo que queda cerca: { i, side, d }
-- hacia dónde queda la costa (o lo más bajo) desde (x, y): dirección unitaria, o nil si alrededor está todo a la misma cota
local function coastDir(x, y)
  local h0 = th(x, y)
  if not h0 then return nil end
  local best, bh
  for k = 0, 15 do
    local ang = k * math.pi / 8
    local dx, dy = math.cos(ang), math.sin(ang)
    local low = 1e9
    for _, r in ipairs({ 15, 30, 50, 80 }) do
      local h = th(x + dx * r, y + dy * r)
      if h and h < low then low = h end
    end
    if not bh or low < bh then best, bh = { dx, dy }, low end
  end
  if best and bh < h0 - 1.0 then return best[1], best[2] end
  return nil
end

-- una matriz con la posición `pos` y girada para que el frente del objeto (su -Y, como las sillas del juego) mire a (dx, dy)
local function facing(pos, dx, dy)
  local function mk(ang)
    local m = MatrixF(true)
    m:setFromEuler(vec3(0, 0, ang))
    m:setPosition(pos)
    return m
  end
  local ang = math.atan2(dx, -dy)
  local m = mk(ang)
  local c = m:getColumn(1)
  -- (el signo del giro de setFromEuler se comprueba: -Y debe quedar hacia (dx, dy))
  if -(c.x * dx + c.y * dy) < 0.9 then m = mk(-ang) end
  return m
end

-- ERROR GRAVE corregido (22-nov): antes se guardaba `it:getTransform()` de un elemento del bosque y luego se quitaba el
-- elemento; esa matriz es una referencia a su memoria, y al reponerlo con ella salían elementos con la posición y el
-- tamaño corruptos (caja infinita): 762 en una mañana, con sombras fuera de sitio y vegetación que no volvía. Ahora se
-- copian los NÚMEROS (posición y ejes) antes de quitar nada, y la matriz se rehace con ellos.
local function copyTr(it)
  local m = it:getTransform()
  local function c(i) local v = m:getColumn(i) return { v.x, v.y, v.z } end
  local p = it:getPosition()
  return { c(0), c(1), c(2), { p.x, p.y, p.z } }
end
local function matrixOf(tr, z)
  local m = MatrixF(true)
  m:setColumn(0, vec3(tr[1][1], tr[1][2], tr[1][3]))
  m:setColumn(1, vec3(tr[2][1], tr[2][2], tr[2][3]))
  m:setColumn(2, vec3(tr[3][1], tr[3][2], tr[3][3]))
  m:setColumn(3, vec3(tr[4][1], tr[4][2], z or tr[4][3]))
  return m
end
local function finite(x) return type(x) == 'number' and x == x and x > -1e6 and x < 1e6 end
local function sane(tr)
  for i = 1, 4 do for k = 1, 3 do if not finite(tr[i][k]) then return false end end end
  return true
end
-- crea un elemento y comprueba que ha quedado bien; si no, lo quita
local function newItem(fdata, data, m, sc)
  local item = fdata:createNewItem(data, m, sc)
  if not item then return nil end
  local okR, r = pcall(function() return item:getRadius() end)
  local okP, p = pcall(function() return item:getPosition() end)
  if not (okR and okP and finite(r) and r < 1e4 and finite(p.x) and finite(p.y) and finite(p.z)) then
    pcall(function() fdata:removeItem(item) end)
    return nil
  end
  return item
end

-- quita del bosque cualquier elemento corrupto (radio infinito, posición imposible); devuelve cuántos
function M.purgeCorrupt()
  local n = 0
  for _, name in ipairs(require('earthRaid/props').forestsNear()) do
    local f = scenetree.findObject(name)
    local ok, items = pcall(function() return f:getData():getItems() end)
    if ok and items then
      for _, it in ipairs(items) do
        local r, p = it:getRadius(), it:getPosition()
        if not finite(r) or r > 1e4 or not finite(p.x) or not finite(p.y) or (math.abs(p.x) < 0.01 and math.abs(p.y) < 0.01) then
          if pcall(function() f:getData():removeItem(it) end) then n = n + 1 end
        end
      end
    end
  end
  return n
end

local binData
local function findBin()
  if binData ~= nil then return binData or nil end
  binData = false
  for _, n in ipairs(scenetree.findClassObjects('ForestItemData') or {}) do
    if tostring(n):lower():find('garbage_bin') then binData = scenetree.findObject(n) break end
  end
  return binData or nil
end

-- NORMA (22-nov, el usuario: "en la calzada no debe haber ningún obstáculo NUNCA JAMÁS"; seguía habiendo árboles en el
-- puerto): el tronco a más de 4 m no basta. Un abeto tiene 4 m de copa y muchos elementos son GRUPOS de árboles (un solo
-- elemento con varios troncos repartidos, `*_group*`): se descuenta de la distancia el 60 % de su radio (hasta 6 m) y se
-- quita todo lo que así invada la calzada.
local function canopy(it)
  local ok, r = pcall(function() return it:getRadius() end)
  if not ok or type(r) ~= 'number' or r ~= r then return 0 end
  -- (el radio es el de la esfera que envuelve al árbol, altura incluida: un roble de 20 m da 10 m de radio con el tronco
  -- bien lejos. Un árbol suelto invade lo que su copa baja: el 30 %, hasta 3 m; un GRUPO reparte troncos por todo el radio)
  local okN, nm = pcall(function() return tostring(it:getData():getName()):lower() end)
  if okN and nm:find('group') then return math.min(8, math.max(0, r) * 0.5) end
  return math.min(3, math.max(0, r) * 0.3)
end

-- Despeje del bosque: lo que está a menos de CLEAR_M del eje se quita (árboles, postes…). NORMA (22-nov, el usuario): los
-- bancos no se pierden: se recolocan a BENCH_OUT_M del borde del camino, en el lado en el que estaban, mirando a la costa
-- (o al camino si no hay costa cerca), con una papelera al lado. Devuelve lo que queda cerca: { i, side, d }
M.REPLANT_MIN_M = 0.35     -- (antes 0,12) solo se replanta lo que de verdad queda en el aire o enterrado
M.FOREST_OPS_MAX = 25
M.FOREST_MS = 4
M.FOREST_STRIP_R, M.FOREST_STRIP_PTS = 18, 40   -- radio de la tira y avance en puntos del eje (0,5 m cada uno)
-- MARK:forest-grid (14-dic, medido con el coche parado: barridos de 36–68 ms cada 2–3 s, un tirón de 100–230 ms cada 2,3 s
-- en marcha) cerca del coche hay ~8000 elementos del bosque de Earth y por cada uno se recorría el eje entero del camino.
-- Rejilla de 16 m con las casillas que toca el eje (y sus vecinas): lo que cae fuera se descarta con una consulta.
local function axisGrid(list, fx, fy)
  local g = {}
  for _, p in ipairs(list) do
    local gx, gy = math.floor(p[fx] / 16), math.floor(p[fy] / 16)
    for dx = -1, 1 do for dy = -1, 1 do g[(gx + dx) * 131072 + (gy + dy)] = true end end
  end
  return g
end
local function inGrid(g, x, y) return g[math.floor(x / 16) * 131072 + math.floor(y / 16)] == true end

M.CLEAR_IN_M = 3.2
local function isGroup(it)
  local ok, nm = pcall(function() return tostring(it:getData():getName()):lower() end)
  return ok and nm:find('group', 1, true) ~= nil
end
local function clearForest(S, sec, sweep)
  local mid = S[math.floor(#S / 2)]
  local rad = (S[#S].s - S[1].s) / 2 + 20
  if sweep then mid, rad = { x = sweep.x, y = sweep.y, th = sweep.z or 0 }, sweep.r end
  local near, benches = {}, {}
  -- (rendimiento, 22-nov: Earth tiene más de 2000 objetos Forest; buscarlos y preguntarles uno a uno cuesta ~9 ms. En el
  -- barrido se hace UNA vez para todos los caminos cercanos —sweep.src— y lo ya retirado se tacha para no tocarlo dos veces)
  local src = sweep and sweep.src
  if not src then
    src = {}
    for _, name in ipairs(require('earthRaid/props').forestsNear()) do
      local f = scenetree.findObject(name)
      local ok, items = pcall(function() return f:getData():getItemsCircle(vec3(mid.x, mid.y, mid.th), rad) end)
      if ok and items and #items > 0 then src[#src + 1] = { name = name, f = f, items = items } end
    end
    if sweep then sweep.src = src end
  end
  S.grid = S.grid or axisGrid(S, 'x', 'y')
  local ops = 0   -- MARK:forest-ops (14-dic: 13 512 replantados en una pasada) como mucho FOREST_OPS_MAX por llamada
  -- MARK:forest-ms (14-dic, vigilante: pathgen.update 44 veces por encima de 12 ms, hasta 119 ms, con 3835 elementos
  -- retirados en una pasada) el despeje para a los FOREST_MS; el trozo queda apuntado (sec.cfMore) y sigue en el
  -- fotograma siguiente por el bosque en el que se quedó, hasta acabar
  local tmC, over = hptimer(), false
  local nS = #src
  local start = sec.cfAt or 1
  if start > nS then start = 1 end
  sec.cfMore = false
  for stepF = 1, nS do
    local si = (start + stepF - 2) % nS + 1
    local sr = src[si]
    if over then break end
    local name, f, items = sr.name, sr.f, sr.items
    do
      for idx, it in ipairs(items) do
        if over then goto nextItem end
        if idx % 48 == 0 and tmC:stop() > M.FOREST_MS then over = true sec.cfMore = true sec.cfAt = si goto nextItem end
        if it == false then goto nextItem end
        local okP, ip = pcall(it.getPosition, it)
        if okP and ip and not inGrid(S.grid, ip.x, ip.y) then goto nextItem end
        if okP and ip then
          local i, d = nearestSample(S, ip.x, ip.y)
          local p = S[i]
          local inGap = p.s >= sec.from - M.OVERLAP_M and p.s <= sec.to + M.OVERLAP_M
          local side = ((ip.x - p.x) * p.nx + (ip.y - p.y) * p.ny) >= 0 and 1 or -1
          if not inGap then
            -- fuera del hueco (camino real): no se retira nada, pero lo que quedó flotando donde el perfil se funde con
            -- el camino real (el solape y los LEAD_M de cada extremo: 23-nov, "la vegetación sigue volando en la entrada
            -- del puente") se vuelve a plantar a la altura del terreno de ahora
            if d < M.HALF_M + (p.blend or M.BLEND_M) + 1.5 then
              -- (también en el puente: 23-nov, un arbusto flotaba 0,74 m justo antes del tablero)
              local z = th(ip.x, ip.y)
              local cell = cells[math.floor(ip.x + 0.5) .. ':' .. math.floor(ip.y + 0.5)]
              if z and cell and cell.h0 and cell.h1 and math.abs(ip.z - cell.h0) < 0.6 and math.abs(z - ip.z) > M.REPLANT_MIN_M and ops < M.FOREST_OPS_MAX then
                ops = ops + 1
                pcall(function()
                  local dat = it:getData()
                  local rec = { forest = name, data = dat, tr = copyTr(it), sc = it:getScale() }
                  if not sane(rec.tr) then return end
                  f:getData():removeItem(it)
                  items[idx] = false
                  removed[#removed + 1] = rec
                  local item = newItem(f:getData(), dat, matrixOf(rec.tr, z), rec.sc)
                  if item then added[#added + 1] = { forest = name, item = item } M.stats.replanted = (M.stats.replanted or 0) + 1 end
                end)
              end
            end
          -- MARK:clear-inside-only (14-dic, el usuario: «solo debes quitar los que estén dentro de la calzada estorbando el
          -- paso; si están a los lados no los toques» — y medido: 7644 elementos retirados en 600 m de camino) solo el
          -- tronco dentro del camino (CLEAR_IN_M del eje); la copa solo cuenta en los GRUPOS de árboles, que reparten
          -- troncos por todo su radio. Sustituye a «nada a menos de 1 m del borde» (22-nov).
          elseif (d < M.CLEAR_IN_M or (d < M.CLEAR_IN_M + 6 and d - canopy(it) < M.HALF_M and isGroup(it))) and not p.bridge then
            local okR = pcall(function()
              local dat = it:getData()
              local nm = tostring(dat:getName()):lower()
              local rec = { forest = name, data = dat, tr = copyTr(it), sc = it:getScale() }
              if not sane(rec.tr) then return end
              f:getData():removeItem(it)
              items[idx] = false
              removed[#removed + 1] = rec
              if nm:find('bench') and (not sweep or sweep.first) then benches[#benches + 1] = { forest = name, f = f, data = dat, sc = rec.sc, i = i, side = side } end
            end)
            if okR then M.stats.removed = M.stats.removed + 1 end
          else
            if d < M.NEAR_M and not p.bridge then near[#near + 1] = { i = i, side = side, d = d } end
            -- NORMA (22-nov, el usuario: "la vegetación donde hemos terraformado está volando, replántala"): lo que queda
            -- en el talud (donde el terreno ha cambiado) se vuelve a plantar a la altura del terreno de ahora
            if d < M.HALF_M + (p.blend or M.BLEND_M) + 1.5 then
              -- (solo lo que estaba PLANTADO en el suelo de antes y cuyo suelo hemos movido: una farola lleva su lámpara a
              -- 7 m de altura como elemento aparte, y eso no se baja al suelo)
              local z = th(ip.x, ip.y)
              local cell = cells[math.floor(ip.x + 0.5) .. ':' .. math.floor(ip.y + 0.5)]
              if z and cell and cell.h0 and math.abs(ip.z - cell.h0) < 0.6 and math.abs(z - ip.z) > M.REPLANT_MIN_M and ops < M.FOREST_OPS_MAX then
                ops = ops + 1
                pcall(function()
                  local dat = it:getData()
                  local rec = { forest = name, data = dat, tr = copyTr(it), sc = it:getScale() }
                  if not sane(rec.tr) then return end
                  f:getData():removeItem(it)
                  items[idx] = false
                  removed[#removed + 1] = rec
                  local item = newItem(f:getData(), dat, matrixOf(rec.tr, z), rec.sc)
                  if item then added[#added + 1] = { forest = name, item = item } M.stats.replanted = (M.stats.replanted or 0) + 1 end
                end)
              end
            end
          end
        end
        ::nextItem::
      end
    end
  end
  local lastI = {}
  for _, b in ipairs(benches) do
    pcall(function()
      local p = S[b.i]
      -- (dos bancos seguidos del mismo lado, al menos a 4 m uno de otro)
      if lastI[b.side] and math.abs(p.s - lastI[b.side]) < 4 then return end
      lastI[b.side] = p.s
      local out = M.HALF_M + M.BENCH_OUT_M
      local x, y = p.x + p.nx * out * b.side, p.y + p.ny * out * b.side
      local z = th(x, y)
      if not z then return end
      local cx, cy = coastDir(x, y)
      if not cx then cx, cy = -p.nx * b.side, -p.ny * b.side end
      local item = newItem(b.f:getData(), b.data, facing(vec3(x, y, z), cx, cy), b.sc)
      if item then added[#added + 1] = { forest = b.forest, item = item } M.stats.benches = (M.stats.benches or 0) + 1 end
      local bd = findBin()
      if bd then
        -- la papelera, a un lado del banco (a lo largo del camino), a la misma distancia del borde
        local bx, by = x + p.dx * 1.4, y + p.dy * 1.4
        local bz = th(bx, by)
        if bz then
          local bi = newItem(b.f:getData(), bd, facing(vec3(bx, by, bz), cx, cy), 1)
          if bi then added[#added + 1] = { forest = b.forest, item = bi } end
        end
      end
    end)
  end
  return near
end

-- Las dos rodadas (DecalRoad) sobre el camino blanco; en los puentes se corta (el dibujo iría al terreno de debajo)
local serial = 0
local function ruts(S, sec)
  for _, r in ipairs(sec.decals or {}) do pcall(function() r:delete() end) end
  sec.decals = {}
  -- (23-nov, el usuario: «algunas rodadas no están conectadas en curvas muy cerradas»): en curva, un nodo cada 1,2 m (con 3 m la
  -- cinta de 3 m de ancho se plegaba) y los extremos de cada trozo se alargan 2 m para que enlacen con el vecino
  for i, p in ipairs(S) do
    local q, r = S[math.max(1, i - 2)], S[math.min(#S, i + 2)]
    local a1, a2 = math.atan2(p.y - q.y, p.x - q.x), math.atan2(r.y - p.y, r.x - p.x)
    local da = math.abs(((a2 - a1 + math.pi) % (2 * math.pi)) - math.pi)
    p.curved = da > 0.17
  end
  local cur, n, lastS = nil, 0, -1e9
  local function close()
    if cur and n < 2 then pcall(function() cur:delete() end) table.remove(sec.decals) end
    cur, n = nil, 0
  end
  for _, p in ipairs(S) do
    if p.bridge or p.s < sec.from - 4 or p.s > sec.to + 4 then close()
    elseif p.s - lastS >= ((p.curved and 1.2) or 3) or not cur then
      if not cur then
        cur = createObject('DecalRoad')
        cur:setField('material', 0, M.RUT_MATERIAL)
        cur:setField('textureLength', 0, tostring(M.RUT_TEXLEN_M))
        cur:setField('renderPriority', 0, '10')
        cur:setField('breakAngle', 0, '3')
        cur.canSave = false
        serial = serial + 1
        cur:registerObject(('earthRaid_ruts_%d_%d'):format(serial, os.time()))
        if scenetree.MissionGroup then scenetree.MissionGroup:addObject(cur) end
        sec.decals[#sec.decals + 1] = cur
      end
      cur:insertNode(vec3(p.x, p.y, th(p.x, p.y) or p.H), M.RUT_WIDTH_M, n)
      n, lastS = n + 1, p.s
    end
  end
  close()
end

-- un par de bidones redondos, uno a cada lado del eje, a `half` m: la anchura útil
local function barrelPair(S, i, half, marks, gap)
  i = math.max(1, math.min(#S, i))
  local p = S[i]
  if T and (p.s < M.NO_MARK_END_M or p.s > T.total - M.NO_MARK_END_M) then return end
  -- sin amontonar: ningún otro par a menos de `gap` m (los dos de un puente, en embudo, sí van seguidos)
  for _, m in ipairs(marks) do if math.abs(m - p.s) < (gap or 18) then return end end
  marks[#marks + 1] = p.s
  local a = api()
  for _, sg in ipairs({ 1, -1 }) do
    local x, y = p.x + p.nx * half * sg, p.y + p.ny * half * sg
    x, y = bridges.pushOut(x, y)   -- (27-nov) con puente de madera, fuera de su paso
    local la, lo = a.toGeo(x, y, th(x, y) or p.th)
    if la then
      local it = props.add('barrel', la, lo, p.dx, p.dy, 0)
      if it then it.roadOk, it.edgeOk, it.pathgen = true, true, true M.stats.barrels = M.stats.barrels + 1 end
    end
  end
end

-- NORMA (10-dic, el usuario: «en tramos de nieve o shakedowns, para identificar bien la delimitación y como es más fácil
-- salirse, usamos vallas de red naranja; en los caminos que generamos, como apenas se diferencian, conviene delimitarlos;
-- sin pasarse donde no hace falta». Y: «hacer los tramos pensando en que no hay ninguna ayuda: ni GPS ni copiloto, solo
-- las señales visuales y sus delimitaciones»). El camino generado (no puentes ni agua: el puente lleva sus bidones y el
-- hielo sus propias mallas) va marcado a los dos lados con la malla naranja de 10 m del juego, una cada NET_STEP_M, a
-- NET_SIDE_M del eje; ni en los NO_MARK_END_M de la salida y la meta ni en los NET_END_M de cada extremo del camino
-- (donde entra en la carretera), ni donde la pieza pisaría una carretera del juego. MARK:pathgen-nets
M.NETS = true
-- (12-dic, el usuario: «sigo viendo demasiadas vallas naranjas duplicadas, mal dispuestas, en mitad de la calzada, sin
-- estar conectadas por sus extremos ni bien alineadas; algunas junto a quitamiedos o muros; satura la carga; usarlas solo
-- cuando sea necesario: donde uno se sale de la calzada»). Antes: una malla cada 16 m a los dos lados de todo el camino
-- generado, recta a 5 m del eje. Ahora: SOLO en el exterior de las curvas (donde uno se sale), en cadena (cada pieza
-- empieza donde acaba la anterior: sus extremos son puntos del borde exterior), a 1,25 m del borde, y nunca donde ya hay
-- quitamiedos, muro u otra cosa sólida a ese lado. MARK:pathgen-nets-curves
M.NET_LEN_M, M.NET_PAD_M, M.NET_END_M = 10, 1.25, 14
M.NET_TURN_DEG = 14        -- giro mínimo en 20 m para que sea curva (radio < ~80 m)
M.NET_RUN_MAX = 8          -- piezas como mucho por curva
local function solidBetween(x1, y1, z1, x2, y2)
  -- algo sólido (quitamiedos, muro, casa) entre el borde del camino y la pieza
  local dx, dy = x2 - x1, y2 - y1
  local L = math.sqrt(dx * dx + dy * dy)
  if L < 0.2 or not castRayStatic then return false end
  local o = vec3(x1, y1, (z1 or 0) + 0.7)
  local ok, d = pcall(castRayStatic, o, vec3(dx / L, dy / L, 0), L + 1.0)
  return ok and d and d < L + 1.0
end
function nets(S, sec)
  if not M.NETS or #S < 8 then return 0 end
  local a = api()
  if not a then return 0 end
  local D = package.loaded['earthRaid/dressing']
  local s0, s1 = S[1].s, S[#S].s
  local half = math.max(1, math.floor(M.NET_LEN_M / 2 / M.STEP_M + 0.5))
  local k = math.max(2, math.floor(10 / M.STEP_M + 0.5))
  local side = M.HALF_M + M.NET_PAD_M
  local function usable(p)
    return not (p.bridge or p.ramp or p.water or p.ice)
      and (sec.joinPrev or p.s - s0 >= M.NET_END_M) and (sec.joinNext or s1 - p.s >= M.NET_END_M)
      and not (T and (p.s < M.NO_MARK_END_M or p.s > T.total - M.NO_MARK_END_M))
  end
  -- signo del exterior en el punto i (o nil si es recta)
  local function outer(i)
    local A, P, B = S[i - k], S[i], S[i + k]
    if not (A and B) then return nil end
    local ax, ay = P.x - A.x, P.y - A.y
    local bx, by = B.x - P.x, B.y - P.y
    local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
    if la < 1 or lb < 1 then return nil end
    local c = (ax * bx + ay * by) / (la * lb)
    if math.deg(math.acos(math.max(-1, math.min(1, c)))) < M.NET_TURN_DEG then return nil end
    local mx, my = (A.x + B.x) / 2 - P.x, (A.y + B.y) / 2 - P.y   -- hacia el interior
    return ((P.nx or 0) * mx + (P.ny or 0) * my) > 0 and -1 or 1
  end
  local function edge(p, sg) return p.x + (p.nx or 0) * side * sg, p.y + (p.ny or 0) * side * sg end
  local placed, i, runN, runSg = 0, 1 + half, 0, nil
  while i <= #S - half do
    local sg = usable(S[i]) and outer(i) or nil
    if sg and (runSg == nil or sg == runSg) and runN < M.NET_RUN_MAX then
      local A, B = S[i - half], S[i + half]
      local okP = usable(A) and usable(B)
      local x1, y1 = edge(A, sg)
      local x2, y2 = edge(B, sg)
      local cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
      local dx, dy = x2 - x1, y2 - y1
      local L = math.sqrt(dx * dx + dy * dy)
      if okP and L > 4 then
        dx, dy = dx / L, dy / L
        local z = th(cx, cy) or S[i].th or S[i].h or S[i].z or 0
        -- ni sobre el camino (los extremos y el centro lejos de cualquier punto del eje cercano) ni sobre una carretera
        local bad = false
        for _, e in ipairs({ { x1, y1 }, { x2, y2 }, { cx, cy } }) do
          for k2 = math.max(1, i - 3 * half), math.min(#S, i + 3 * half) do
            local q2 = S[k2]
            if (q2.x - e[1]) ^ 2 + (q2.y - e[2]) ^ 2 < (M.HALF_M + 0.6) ^ 2 then bad = true break end
          end
          if bad then break end
          local okR, n1, _, dd = pcall(props.nearestRoad, e[1], e[2], z, 6)
          if okR and n1 and dd and dd < 3.0 then bad = true break end
        end
        if not bad and D and D.railNear and D.railNear(cx, cy, z, 4) then bad = true end
        if not bad then
          local ex, ey = S[i].x + (S[i].nx or 0) * M.HALF_M * sg, S[i].y + (S[i].ny or 0) * M.HALF_M * sg
          if solidBetween(ex, ey, th(ex, ey) or z, cx, cy) then bad = true end
        end
        if not bad then
          local la, lo = a.toGeo(cx, cy, z)
          local it = la and props.add('meshBarricade', la, lo, dx, dy, 0, { noCollision = true, pathgen = true })
          if it then it.roadOk, it.edgeOk, it.pathgen = true, true, true placed = placed + 1 end
        end
      end
      runSg, runN = sg, runN + 1
      i = i + 2 * half          -- la siguiente empieza donde acaba esta
    else
      if not sg then runSg, runN = nil, 0 end
      i = i + 1
    end
  end
  if placed > 0 then log('I', TAG, ('pathgen: %d orange nets (curve exteriors) along %.0f-%.0f m'):format(placed, s0, s1)) end
  return placed
end

local function mark(S, sec, near)
  local marks = {}
  local per = 1 / M.STEP_M
  local N = #S
  -- puentes y pasos elevados: par en cada entrada (anchura del tablero) y otro antes, en embudo
  local i = 1
  while i <= N do
    local kind = S[i].bridge and 'b' or (S[i].fill and 'f') or nil
    if kind then
      local j = i
      while j <= N and ((kind == 'b' and S[j].bridge) or (kind == 'f' and S[j].fill and not S[j].bridge)) do j = j + 1 end
      local half = kind == 'b' and math.max(1.6, (S[i].bw or 2) + 0.4) or (M.HALF_M + 0.4)
      -- (un relleno corto —una hondonada de menos de 8 m— no es un paso elevado que haya que marcar)
      if kind == 'f' and (j - i) * M.STEP_M < 8 then i = j goto continue end
      barrelPair(S, i - math.floor(2 * per), half, marks, 6)
      barrelPair(S, i - math.floor(10 * per), math.max(half + 0.9, M.HALF_M + 0.4), marks, 6)
      barrelPair(S, j + math.floor(2 * per), half, marks, 6)
      barrelPair(S, j + math.floor(10 * per), math.max(half + 0.9, M.HALF_M + 0.4), marks, 6)
      i = j
    else i = i + 1 end
    ::continue::
  end
  pcall(nets, S, sec)   -- MARK:pathgen-nets
  -- NORMA (22-nov, el usuario: "demasiadas señales innecesarias; solo en estrechamientos o peligros, no cada 100 m, y nunca
  -- en la salida ni dentro de la calzada"): los bidones quedan solo en las entradas de puentes y pasos elevados (aquí) y
  -- donde una carretera ancha pasa a estrecha (narrowing). Ni en los extremos del camino generado ni por árboles cercanos
  -- (ya no quedan: el despeje llega a 1 m del borde).
end

local function build(t, tb, sec)
  local S = samples(t, tb, sec)
  if not S then return false end
  pcall(followBand, tb, S)
  -- NORMA (22-nov, el usuario): lo de la nieve (camino blanco con rodadas) es SOLO para tramos de nieve. En los demás el
  -- camino generado copia el terreno del camino al que enlaza: el material que haya en el eje justo antes y después del
  -- hueco (2 o 6; nunca asfalto), y sin rodadas dibujadas.
  sec.snow = require('earthRaid/winter').active() == true
  -- (14-dic, el usuario, con captura del cruce: «procura que el terreno que generamos se vea con pisadas de nieve como
  -- el resto… que al pasar se noten las rodaduras con el mod») con la nieve de Snow Anywhere el camino NO se repinta:
  -- se queda con el material del terreno que había, que es el que ese mod cubre de nieve y donde marca las rodadas.
  -- Pintado con el material de camino salía un parche gris sin huellas. MARK:path-keep-snow
  pcall(function() sec.noPaint = require('earthRaid/winter').yielded() == true end)
  if sec.snow then sec.mat = M.MAT_ROAD
  elseif not sec.mat then
    local cnt = {}
    for _, p in ipairs(S) do
      if (p.s < sec.from and p.s > sec.from - 25) or (p.s > sec.to and p.s < sec.to + 25) then
        local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(p.x, p.y, 0)) end)
        if okM and (mi == 2 or mi == 6) then cnt[mi] = (cnt[mi] or 0) + 1 end
      end
    end
    sec.mat = ((cnt[6] or 0) > (cnt[2] or 0)) and 6 or 2
  end
  markBridges(S)
  do
    local hasB = false
    for _, p in ipairs(S) do if p.bridge then hasB = true break end end
    -- (el hueco se hace por trozos de CHUNK_M: los trozos seguidos de uno con puente son el mismo camino)
    local joined = false
    for _, o in ipairs(sections) do
      if o ~= sec and o.edit and (math.abs(o.to - sec.from) < 1 or math.abs(o.from - sec.to) < 1) then joined = true break end
    end
    local hasIce = false
    if M.EDIT_ICE_GAPS then
      local iceM = package.loaded['earthRaid/ice']
      if iceM and iceM.topAt then
        for _, p in ipairs(S) do
          local zt = iceM.topAt(p.x, p.y)
          if zt and p.th and p.th <= zt + 0.3 then hasIce = true break end
        end
      end
    end
    sec.edit = alpha.TERRAIN_EDIT or (M.EDIT_BRIDGE_GAPS and (hasB or joined)) or hasIce or M.editStage or false
    sec.wide = (not alpha.TERRAIN_EDIT) and sec.edit or false
  end
  profile(S, sec)
  if sec.wide then
    for _, p in ipairs(S) do
      p.blend = math.max(p.blend or 0, M.WIDE_BLEND_M)
      p.sbl, p.sbr = math.max(p.sbl or 0, M.WIDE_BLEND_M), math.max(p.sbr or 0, M.WIDE_BLEND_M)
    end
  end
  do
    local nw, nr, nb = 0, 0, 0
    for _, p in ipairs(S) do if p.water then nw = nw + 1 end if p.ramp then nr = nr + 1 end if p.bridge then nb = nb + 1 end end
    log('D', TAG, ('pathgen: perfil %.0f-%.0f m: %d puntos, %d agua, %d rampa, %d puente, th %.1f..%.1f'):format(sec.from, sec.to, #S, nw, nr, nb, S[1].th, S[#S].th))
  end
  -- (23-nov, ALPHA: alpha.lua) sin remodelar ni repintar el terreno; el despeje de árboles, las señales y las guías siguen
  local n = 0
  if sec.edit then n = applyTerrain(tb, S, sec) else sec.probe, sec.cells = {}, {} end
  sec.S, sec.built = S, true
  -- la línea de guía, a la altura del terreno nuevo (22-nov: quedaba a la altura de antes de aplanar)
  local g = package.loaded['earthRaid/guide']
  if g then g.rollAt = nil end
  sec.mid = S[math.floor(#S / 2)]
  -- MARK:build-steps (14-dic, vigilante: hacer un trozo eran hasta 510 ms en un fotograma) el terreno se hace aquí; el
  -- despeje del bosque y las marcas, el apoyo de los objetos y el perímetro van cada uno en un fotograma siguiente
  local Tb = T
  postQ[#postQ + 1] = function()
  if T ~= Tb then return end
  -- (el despeje, en cada construcción: si Earth recarga la tesela, los árboles vuelven) por tiras: MARK:forest-strips
  sec.cfK, sec.cfFirst, sec.cfNear, sec.cfSeen = 1, true, {}, {}
  end
  postQ[#postQ + 1] = function()
  if T ~= Tb then return end
  -- NORMA (22-nov, el usuario: "algunos objetos están volando; no puede pasar nunca"): tras cambiar el terreno, TODO lo que
  -- el mod tiene puesto en la zona se vuelve a apoyar en el suelo (también lo que está a la vista)
  pcall(function()
    local a = api()
    local la, lo = a.toGeo(sec.mid.x, sec.mid.y, sec.mid.th)
    if la then props.reground(la, lo, (S[#S].s - S[1].s) / 2 + 60, true) end
  end)
  end
  log('I', TAG, ('pathgen: camino %.0f-%.0f m hecho (%d celdas)'):format(sec.from, sec.to, n))
  postQ[#postQ + 1] = function()
  if T ~= Tb then return end
  -- (14-dic, el usuario: «hay que señalizar bien con mallas naranjas a ambos lados, para ayudar a visualizar la ruta»)
  -- el camino generado, perimetrado de punta a punta (no el puente ni el hielo: allí van el pasillo y las mallas del
  -- hielo; ni donde el usuario dejó las suyas). MARK:path-perimeter
  pcall(function()
    local dr = package.loaded['earthRaid/dressing']
    -- (en la entrada y la salida, 60 m más por la carretera que enlaza: el cruce queda perimetrado)
    local first, last = not M.gapAt(T, sec.from - 15), not M.gapAt(T, sec.to + 15)
    if dr and dr.transPerimeter and T then dr.transPerimeter(T, sec.from - (first and 60 or 10), sec.to + (last and 60 or 10)) end
    -- y la carretera que no se toma, cortada: donde el camino generado sale de una y donde entra en otra
    if dr and dr.gapClosure and T then
      if not M.gapAt(T, sec.from - 15) then dr.gapClosure(T, sec.from, false) end
      if not M.gapAt(T, sec.to + 15) then dr.gapClosure(T, sec.to, true) end
    end
  end)
  end
  return true
end


-- ---- rodadas y charcos a lo largo de TODO el tramo (23-nov, el usuario: "me gusta cómo se ve el terreno generado con las
-- rodaduras; que esté en todas las partes por donde pasa el tramo, simulando que se desgasta de ir rápido, y ayuda a
-- distinguirlo de las otras carreteras de tierra en modo hardcore" + "algún charco para simular el estancamiento de agua y
-- nieve"). Solo tramos de nieve o tierra. Por trozos de TRK_CHUNK_M cerca del coche; se borran los de atrás. Los trozos de
-- camino generado con nieve ya llevan sus rodadas (ruts): ahí no se repiten.
M.TRACKS = true
M.PUDDLES = true
M.PUDDLE_MATERIAL = 'm_mud_water'
M.PUDDLE_DEPTH_M = 0.07   -- profundidad del hoyo del charco en el centro
-- (23-nov, el usuario: "una sombra o textura simple encima que simule una carretera de tierra nevada, un poco blanca y más oscura
-- por las rodaduras", sin tocar el suelo de Earth) capa blanca translúcida bajo las rodadas, solo con superficie de nieve
-- (23-nov) DESACTIVADO: el decal de nieve se veía como capa naranja «NO TEXTURE» y parpadeaba
M.SNOWROAD_MATERIAL, M.SNOWROAD_WIDTH_M = nil, 5.4
M.TRK_CHUNK_M = 80
M.TRK_STEP_M = 3
M.TRK_BEHIND_M, M.TRK_AHEAD_M = 300, 320
local trk = {}                       -- [k] = { objs = { DecalRoad ... } }
local trkSerial = 0

local function trkSurfaceOk()
  local okS, st = pcall(function() return package.loaded['earthRaid/stage'] and package.loaded['earthRaid/stage'].state() end)
  local sf = okS and st and st.surface
  if sf == nil then return false end
  sf = tostring(sf):lower()
  return sf == 'snow' or sf == 'gravel' or sf == 'dirt' or sf == 'mixed'
end

local function trkDecal(mat, texLen, prio, name)
  local d = createObject('DecalRoad')
  d:setField('material', 0, mat)
  d:setField('textureLength', 0, tostring(texLen))
  d:setField('renderPriority', 0, tostring(prio))
  d:setField('breakAngle', 0, '3')
  d.canSave = false
  trkSerial = trkSerial + 1
  d:registerObject(('earthRaid_%s_%d_%d'):format(name, trkSerial, os.time()))
  if scenetree.MissionGroup then scenetree.MissionGroup:addObject(d) end
  return d
end

local function trkClearChunk(k)
  local c = trk[k]
  if c then for _, o in ipairs(c.objs) do pcall(function() o:delete() end) end end
  if c and c.pits and #c.pits > 0 then
    local tb = terrain()
    if tb then
      for _, r in ipairs(c.pits) do
        local cur = th(r.x, r.y)
        if cur and math.abs(cur - r.set) < 0.03 then pcall(function() tb:setHeightWs(vec3(r.x, r.y, 0), r.h0) end) end
      end
      gridUpdate(tb, nil, nil, nil, nil, false)
    end
  end
  trk[k] = nil
end

function M.clearTracks()
  for k in pairs(trk) do trkClearChunk(k) end
end

local function inSnowSection(s)
  for _, sec in ipairs(sections) do
    if sec.built and sec.snow and not sec.void and s >= sec.from - 2 and s <= sec.to + 2 then return true end
  end
  return false
end

local function trkBuild(t, k)
  local c0, c1 = k * M.TRK_CHUNK_M, (k + 1) * M.TRK_CHUNK_M + M.TRK_STEP_M
  local P = {}
  for s = c0, math.min(c1, endAt(t)), M.TRK_STEP_M do
    local x, y = gpos(t, s)
    if not x then break end
    local h = th(x, y)
    if not h then return false end            -- el terreno aún no está: se reintenta
    P[#P + 1] = { s = s, x = x, y = y, h = h }
  end
  if #P < 3 then return true end
  -- el eje de la carretera del juego (el del trazado puede ir hasta 2,5 m a un lado): desplazamiento suavizado
  for _, p in ipairs(P) do
    local okR, n1, _, dd, cx, cy = pcall(props.nearestRoad, p.x, p.y, p.h, 8)
    if okR and n1 and dd and cx and dd < 6 then p.ox, p.oy = cx - p.x, cy - p.y else p.ox, p.oy = 0, 0 end
  end
  for i, p in ipairs(P) do
    local sx, sy, n = 0, 0, 0
    for q = math.max(1, i - 3), math.min(#P, i + 3) do sx, sy, n = sx + P[q].ox, sy + P[q].oy, n + 1 end
    p.ax, p.ay = p.x + sx / n, p.y + sy / n
  end
  local c = { objs = {} }
  trk[k] = c
  local cur, n = nil, 0
  local base, nb = nil, 0
  local snowy = tostring((package.loaded['earthRaid/stage'] and package.loaded['earthRaid/stage'].state() or {}).surface or ''):lower() == 'snow'
  local function close()
    if cur and n < 2 then pcall(function() cur:delete() end) table.remove(c.objs) end
    if base and nb < 2 then pcall(function() base:delete() end) table.remove(c.objs, #c.objs) end
    cur, n, base, nb = nil, 0, nil, 0
  end
  for _, p in ipairs(P) do
    if p.h < M.WATER_Z + 0.2 and p.h > -10 and false then close()
    elseif inSnowSection(p.s) then close()
    else
      if not cur then
        if snowy and M.SNOWROAD_MATERIAL then
          base = trkDecal(M.SNOWROAD_MATERIAL, 6, 9, 'snw')
          c.objs[#c.objs + 1] = base
        end
        cur = trkDecal(M.RUT_MATERIAL, M.RUT_TEXLEN_M, 10, 'trk')
        c.objs[#c.objs + 1] = cur
      end
      local z = be:getSurfaceHeightBelow(vec3(p.ax, p.ay, p.h + 4))
      if base then base:insertNode(vec3(p.ax, p.ay, (type(z) == 'number' and z > p.h - 3 and z) or p.h), M.SNOWROAD_WIDTH_M, nb) nb = nb + 1 end
      cur:insertNode(vec3(p.ax, p.ay, (type(z) == 'number' and z > p.h - 3 and z) or p.h), M.RUT_WIDTH_M, n)
      n = n + 1
    end
  end
  close()
  -- charcos: 0-2 por trozo, siempre los mismos en el mismo sitio (semilla = trozo)
  if M.PUDDLES then
    local r = (k * 7919 + 17) % 97
    local count = (r % 3 == 0) and 0 or ((r % 3 == 1) and 1 or 2)
    for j = 1, count do
      local i0 = 3 + ((r * (j + 3) + j * 11) % math.max(1, #P - 8))
      local p, q = P[i0], P[i0 + 2]
      if p and q and not inSnowSection(p.s) and p.h > M.WATER_Z + 0.3 then
        local off = (((r + j * 13) % 5) - 2) * 0.45          -- -0,9 .. 0,9 m a un lado del eje
        local dx, dy = q.ax - p.ax, q.ay - p.ay
        local l = math.sqrt(dx * dx + dy * dy)
        if l > 0.5 then
          local nx, ny = dy / l, -dx / l
          local d = trkDecal(M.PUDDLE_MATERIAL, 4, 12, 'pud')
          c.objs[#c.objs + 1] = d
          local w = 2.0 + ((r + j) % 3) * 0.5
          -- (23-nov, el usuario: «charcos más realistas, con un pequeño orificio con un poco de agua») un hoyo suave en el
          -- terreno (PUDDLE_DEPTH_M en el centro, radio w*0,6, con el borde fundido) y el agua dentro, algo por debajo del borde
          local cx, cy = P[i0 + 1].ax + nx * off, P[i0 + 1].ay + ny * off
          local rim = th(cx, cy)
          local tbp = terrain()
          if rim and tbp and rim > -10 then
            c.pits = c.pits or {}
            local R = w * 0.6
            for gx = math.floor(cx - R), math.ceil(cx + R) do
              for gy = math.floor(cy - R), math.ceil(cy + R) do
                local rr = math.sqrt((gx - cx) ^ 2 + (gy - cy) ^ 2)
                local h0 = th(gx, gy)
                if rr < R and h0 and math.abs(h0 - rim) < 0.4 then
                  local set = h0 - M.PUDDLE_DEPTH_M * (0.5 + 0.5 * math.cos(math.pi * rr / R))
                  pcall(function() tbp:setHeightWs(vec3(gx, gy, 0), set) end)
                  c.pits[#c.pits + 1] = { x = gx, y = gy, h0 = h0, set = set }
                end
              end
            end
            gridUpdate(tbp, nil, nil, nil, nil, false)
          end
          for m, pp in ipairs({ P[i0], P[i0 + 1], P[i0 + 2] }) do
            local x, y = pp.ax + nx * off, pp.ay + ny * off
            d:insertNode(vec3(x, y, (rim or pp.h) - M.PUDDLE_DEPTH_M * 0.4), (m == 2) and w or w * 0.7, m - 1)
          end
        end
      end
    end
  end
  return true
end

-- (23-nov, el usuario: «las rodadas desaparecen y parpadean») un decal cuyo nodo queda por debajo del terreno (el terreno se
-- recargó, subió una rampa o un banco) no se dibuja. Cada segundo, los nodos de los decals cercanos se llevan a la altura del
-- terreno de ahora (+1 cm) si se han separado más de 6 cm.
local function fixDecalZ(objs, budget)
  local fixed = 0
  for _, o in ipairs(objs or {}) do
    local okN, cnt = pcall(function() return o:getNodeCount() end)
    if okN and type(cnt) == 'number' then
      for i = 0, cnt - 1 do
        local okP, pos = pcall(function() return o:getNodePosition(i) end)
        if okP and pos then
          local z = th(pos.x, pos.y)
          -- (10-dic, el usuario: «en el camino de hielo, unas pasadas de ruedas por encima del hielo, para ayudar y dar
          -- realismo»: las rodadas ya iban por todo el tramo, pero aquí se bajaban al fondo del lago, bajo la losa)
          -- sobre el hielo, la cara de la losa. MARK:ruts-on-ice
          local ice = package.loaded['earthRaid/ice']
          local top = ice and ice.topAt and ice.topAt(pos.x, pos.y)
          if top and (not z or top > z) then z = top end
          if z and z > -10 and math.abs(pos.z - (z + 0.01)) > 0.06 then
            pcall(function() o:setNodePosition(i, vec3(pos.x, pos.y, z + 0.01)) end)
            fixed = fixed + 1
            if fixed >= budget then return fixed end
          end
        end
      end
    end
  end
  return fixed
end

function M.trackUpdate(t, along)
  if not alpha.TERRAIN_EDIT then return end   -- (23-nov, ALPHA) rodadas y charcos apagados
  if not (M.TRACKS and t and trkSurfaceOk()) then
    if next(trk) then M.clearTracks() end
    return
  end
  do
    local budget = 60
    local kn = math.floor(along / M.TRK_CHUNK_M)
    for k = kn - 1, kn + 1 do
      local c = trk[k]
      if c and budget > 0 then budget = budget - fixDecalZ(c.objs, budget) end
    end
    for _, sec in ipairs(sections) do
      if budget > 0 and sec.decals and sec.to > along - 60 and sec.from < along + 160 then budget = budget - fixDecalZ(sec.decals, budget) end
    end
  end
  local k0 = math.floor(math.max(0, along - M.TRK_BEHIND_M) / M.TRK_CHUNK_M)
  local k1 = math.floor(math.min(endAt(t), along + M.TRK_AHEAD_M) / M.TRK_CHUNK_M)
  for k in pairs(trk) do if k < k0 or k > k1 then trkClearChunk(k) end end
  for k = math.floor(along / M.TRK_CHUNK_M), k1 do          -- por delante primero; uno por segundo
    if not trk[k] then
      local ok, done = pcall(trkBuild, t, k)
      if not ok then log('W', TAG, 'pathgen tracks: ' .. tostring(done)) trk[k] = { objs = {} } end
      if ok and done == false then return end
      return
    end
  end
  for k = k0, math.floor(along / M.TRK_CHUNK_M) - 1 do
    if not trk[k] then
      local ok, done = pcall(trkBuild, t, k)
      if not ok then trk[k] = { objs = {} } end
      return
    end
  end
end

-- ---- cada segundo ---------------------------------------------------------------------------------------------------------

-- Cada fotograma (22-nov, el usuario: "a veces desaparece el mapeado que hemos generado"): Earth vuelve a mandar su terreno
-- de vez en cuando y pisa el nuestro. Se mira una celda testigo de cada trozo cercano en cada fotograma y, si ya no es la
-- nuestra, el trozo se rehace en ese mismo fotograma (antes se miraba una vez por segundo: se veía desaparecer).
local function verify(t, tb, along)
  local now = os.clock()
  for _, sec in ipairs(sections) do
    if sec.built and sec.probe and (sec.nextCheck or 0) <= now and sec.to > along - 250 and sec.from < along + M.AHEAD_M + 100 then
      -- MARK:verify-rotating (14-dic, medido: Earth pisó 1287 celdas del camino, hasta 0,8 m, lejos de los 2 testigos y
      -- nadie lo vio: «sigue bastante bacheada») además de los testigos, VERIFY_SCAN celdas del trozo por fotograma, en rueda
      local cl = sec.cells
      if cl and #cl > 0 then
        local i0 = sec.scanAt or 1
        for i = i0, math.min(#cl, i0 + M.VERIFY_SCAN - 1) do
          local rec = cl[i]
          if rec.h1 and inBlock(tb, rec.x, rec.y) then
            local cur = th(rec.x, rec.y)
            if cur and math.abs(cur - rec.h1) > 0.08 then
              -- MARK:reapply-batch (14-dic, «genera muchísimo lag») Earth cambia el bloque entero de una vez: todos los
              -- trozos cercanos se reponen en ESTE fotograma y el terreno se refresca UNA vez (antes: un trozo por
              -- fotograma, cada uno con su refresco de terreno y de colisión)
              M.stats.rebuilt = M.stats.rebuilt + 1
              local tot, X0, Y0, X1, Y1 = 0
              for _, s2 in ipairs(sections) do
                if s2.built and s2.cells and s2.to > along - 250 and s2.from < along + M.AHEAD_M + 100 then
                  local ok, n, a0, b0, a1, b1 = pcall(reapply, tb, s2, true)
                  s2.fails = (ok and n and n > 0) and 0 or ((s2 == sec) and ((s2.fails or 0) + 1) or s2.fails)
                  s2.nextCheck = now + ((s2.fails or 0) >= 3 and 10 or 0.25)
                  if ok and n and n > 0 and a0 then
                    tot = tot + n
                    X0, Y0, X1, Y1 = math.min(X0 or a0, a0), math.min(Y0 or b0, b0), math.max(X1 or a1, a1), math.max(Y1 or b1, b1)
                  end
                end
              end
              if tot > 0 then
                gridUpdate(tb, X0, Y0, X1, Y1)
                if os.clock() - lastGrass > 5 then lastGrass = os.clock() M.regrass() end
                log('I', TAG, ('pathgen: Earth changed the ground, %d cells put back'):format(tot))
              end
              return
            end
          end
        end
        sec.scanAt = i0 + M.VERIFY_SCAN
        if sec.scanAt > #cl then sec.scanAt = 1 end
      end
      for _, rec in ipairs(sec.probe) do
        -- (solo testigos dentro del terreno cargado: fuera, la altura que da el juego no vale)
        if inBlock(tb, rec.x, rec.y) then
          local cur = th(rec.x, rec.y)
          local bad = cur and rec.h1 and math.abs(cur - rec.h1) > 0.08
          if not bad and rec.m1 then
            local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(rec.x, rec.y, 0)) end)
            bad = okM and mi ~= rec.m1
          end
          if bad then
            M.stats.rebuilt = M.stats.rebuilt + 1
            local ok, n = pcall(reapply, tb, sec)
            -- si no se ha podido arreglar (0 celdas cambiadas o error), no se insiste en cada fotograma
            sec.fails = (ok and n and n > 0) and 0 or ((sec.fails or 0) + 1)
            sec.nextCheck = now + ((sec.fails or 0) >= 3 and 10 or 0.25)
            return   -- un trozo por fotograma
          end
        end
      end
    end
  end
end

M.VERIFY_SCAN = 60
M.GRAPH_STABLE_S = 3
M.BUILD_NEAR_M = 300
M.BUILD_GAP_S = 0.6
local lastBuild = 0
local graphN, graphAge = -1, 0
M.SWEEP_S = 2
M.SWEEP_ITEMS_MAX = 80
local sweepT = 0
-- NORMA (22-nov, el usuario: "el tema de árboles en la carretera ... hay que limpiar la calzada a toda costa"): el despeje de
-- arriba solo cubre los caminos que generamos. Esto limpia también las CARRETERAS REALES del grafo delante del coche: todo
-- elemento del bosque cuyo tronco (o la parte de su copa que baja) cae dentro de la calzada (radio del grafo) se quita,
-- y se restaura al limpiar el tramo como lo demás. Una consulta de bosque por pasada; lo que no es árbol (farolas, postes,
-- papeleras) solo si está claramente en mitad de la calzada.
-- (9-dic, medido con el usuario conduciendo: la consulta al bosque y su basura eran ~80 de 400 muestras en los
-- fotogramas lentos) radio 110 -> 75 m centrado 70 m por delante (cubre de 0 a 145 m; a 120 km/h se avanzan 66 m entre
-- repasos), y la posición de cada elemento se lee sin crear una función por elemento. MARK:roadsweep-light
-- (10-dic, el usuario: «desaparecen algunos árboles del frente junto a la calzada y el borrado queda a la vista») con
-- el repaso de una sola vez por árbol (roadsweep-once) se puede mirar más lejos: de 70 a 270 m por delante. MARK:roadsweep-far
M.ROAD_SWEEP_R = 100
M.ROAD_SWEEP_AHEAD_M = 170
M.ROAD_MARGIN_M = 0.4
M.ROAD_INSIDE_M = 0.3
-- (9-dic, probador en SS15: este repaso era el tirón más repetido del tramo, 20-54 ms cada 2 s, 36 de 52 tirones) cada
-- árbol u objeto del bosque se mira una sola vez: los ya comprobados (por su posición) se saltan; solo cuestan los que
-- Earth va cargando nuevos. La memoria se vacía al cambiar de tramo. MARK:roadsweep-once
local swept, sweptFor, sweptN = {}, nil, 0
-- buscar los bosques recorre toda la escena (63 de 400 muestras en los fotogramas lentos): la lista se guarda 15 s
local forestList, forestAt = nil, -1e9
local function forestNames()
  local now = os.clock()
  return props.forestsNear()   -- MARK:forests-near
end
-- quita (y apunta para devolverlos al limpiar el tramo) los elementos del bosque de BeamNG.Earth cuyo nombre contiene
-- `pattern` en un círculo. Lo usa el montaje para los quitamiedos de Earth que quedan dentro de una explanada que
-- nosotros perimetramos por el borde de la caída. MARK:forest-remove-named
function M.removeNamed(cx, cy, cz, r, pattern)
  local n = 0
  for _, name in ipairs(forestNames()) do
    local f = scenetree.findObject(name)
    local ok, items = pcall(function() return f:getData():getItemsCircle(vec3(cx, cy, cz or 0), r) end)
    if ok and items then
      for _, it in ipairs(items) do
        pcall(function()
          local dat = it:getData()
          if not tostring(dat:getName()):lower():find(pattern, 1, true) then return end
          local rec = { forest = name, data = dat, tr = copyTr(it), sc = it:getScale() }
          if not sane(rec.tr) then return end
          f:getData():removeItem(it)
          removed[#removed + 1] = rec
          n = n + 1
        end)
      end
    end
  end
  return n
end
M.ROAD_SWEEP_MS = 4
local rsAt = 1
function M.roadSweep(cx, cy, cz)
  local n, seen = 0, 0
  local mp = map.getMap()
  if sweptFor ~= T or sweptN > 60000 then swept, sweptFor, sweptN = {}, T, 0 end
  -- MARK:sweep-ms (14-dic, vigilante: 136 barridos por encima de 12 ms, hasta 89 ms) el barrido para a los ROAD_SWEEP_MS y
  -- el siguiente sigue por el bosque en el que se quedó; con el cupo de objetos nuevos lleno, no sigue recorriendo
  local names = forestNames()
  local tm, nF = hptimer(), #names
  if rsAt > nF then rsAt = 1 end
  for step = 1, nF do
    local name = names[rsAt]
    rsAt = rsAt % nF + 1
    if seen >= M.SWEEP_ITEMS_MAX or tm:stop() > M.ROAD_SWEEP_MS then break end
    local f = scenetree.findObject(name)
    local ok, items = pcall(function() return f:getData():getItemsCircle(vec3(cx, cy, cz or 0), M.ROAD_SWEEP_R) end)
    if ok and items then
      for idx, it in ipairs(items) do
        if seen >= M.SWEEP_ITEMS_MAX or (idx % 100 == 0 and tm:stop() > M.ROAD_SWEEP_MS) then break end
        local okP, ip = pcall(it.getPosition, it)
        local key = okP and ip and (math.floor(ip.x * 2) * 131072 + math.floor(ip.y * 2)) or nil
        -- (12-dic, rendimiento: 5 tirones en pathgen.update en el TSN SS5) como mucho SWEEP_ITEMS_MAX objetos nuevos por
        -- barrido; los demás, en el siguiente (cada SWEEP_S). MARK:sweep-budget
        if key and not swept[key] and seen < M.SWEEP_ITEMS_MAX then
          seen = seen + 1
          local n1, n2, d = map.findClosestRoad(vec3(ip.x, ip.y, ip.z))
          -- (solo se da por mirado con carretera conocida cerca: sin grafo cargado se vuelve a mirar después)
          if d and d < 100 then swept[key] = true sweptN = sweptN + 1 end
          if d and d < 12 then
            local r1 = n1 and mp.nodes[n1] and mp.nodes[n1].radius or 0
            local r2 = n2 and mp.nodes[n2] and mp.nodes[n2].radius or 0
            local hw = math.max(2, math.min(8, math.max(r1, r2)))
            local nm = ''
            pcall(function() nm = tostring(it:getData():getName()):lower() end)
            local tree = not (nm:find('lamp') or nm:find('light') or nm:find('pole') or nm:find('post') or nm:find('sign')
              or nm:find('bin') or nm:find('bench') or nm:find('hydrant'))
            local bad
            -- carretera real: el tronco es lo que se toca (0,5 m de tronco); la copa solo cuenta en los GRUPOS de árboles, que
            -- reparten troncos por todo su radio. Los setos de árboles junto al arcén se quedan
            local reach = nm:find('group') and canopy(it) or 0.5
            -- (9-dic, el usuario: «veo desaparecer quitamiedos; los que te pedí quitar eran los de mitad de la calzada») los
            -- quitamiedos de Earth contaban como árboles y se quitaban los del borde. Solo se quitan los que están DENTRO
            -- de la calzada. MARK:sweep-rails-inside-only
            local rail = nm:find('guardrail', 1, true) ~= nil
            -- (medido en SS15 km 7,6: Earth pone sus quitamiedos a 3,8 m del eje aunque su radio diga 4,6: el radio exagera
            -- la calzada; solo se quita el que está en la mitad central)
            if rail then bad = d < hw * 0.5
            -- (9-dic 14:50, el usuario: «la limpieza de árboles y quitamiedos no debe hacerse a menos que estén estorbando el
            -- paso en la calzada») solo lo que está DENTRO de la calzada: el tronco a más de ROAD_INSIDE_M del borde hacia
            -- dentro. Lo de la cuneta y el arcén se queda. MARK:sweep-only-blocking
            elseif tree then bad = d - reach < hw - M.ROAD_INSIDE_M else bad = d < hw * 0.6 end
            if bad and rail then M.stats.railsInRoad = (M.stats.railsInRoad or 0) + 1 end
            if bad then
              pcall(function()
                local dat = it:getData()
                local rec = { forest = name, data = dat, tr = copyTr(it), sc = it:getScale() }
                if not sane(rec.tr) then return end
                f:getData():removeItem(it)
                removed[#removed + 1] = rec
                n = n + 1
              end)
            end
          end
        end
      end
    end
  end
  M.stats.roadTrees = (M.stats.roadTrees or 0) + n
  return n, seen
end

-- (23-nov, el usuario: «el terreno del río helado es mud»; probado: el coche se quedó parado en 2526 m sobre Mud) Earth vuelve a
-- pintar sus materiales encima del río después de construir el camino y el testigo (altura) no lo ve. Cada 0,4 s se repasan
-- las celdas con material propio (rec.m1) del camino de ±40 m / +120 m alrededor del coche y se repinta lo que no coincide.
local guardT = 0
local function guardMaterials(tb, along, dt)
  guardT = guardT + (dt or 0)
  if guardT < 0.4 then return end
  guardT = 0
  local v = be:getPlayerVehicle(0)
  local cp = v and v:getPosition()
  if not cp then return end
  local fixed = 0
  for _, sec in ipairs(sections) do
    if sec.built and sec.cells and sec.to > along - 60 and sec.from < along + 140 then
      for _, rec in ipairs(sec.cells) do
        if rec.m1 and math.abs(rec.x - cp.x) < 140 and math.abs(rec.y - cp.y) < 140 and inBlock(tb, rec.x, rec.y) then
          local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(rec.x, rec.y, 0)) end)
          if okM and mi ~= 0 and mi ~= rec.m1 then
            pcall(function() tb:setMaterialIdxWs(vec3(rec.x, rec.y, 0), rec.m1) end)
            fixed = fixed + 1
          end
        end
      end
    end
  end
  if fixed > 0 then
    M.stats.matFixed = (M.stats.matFixed or 0) + fixed
    gridUpdate(tb)
  end
end

-- (12-dic, el usuario: «el generador de caminos lo vamos a desactivar donde no genere caminos; si el auditor lo detecta y
-- determina, se activa; si no, se evita, para no quitar objetos innecesariamente y optimizar el rendimiento»). Solo
-- trabaja en los tramos marcados: la lista del mod (earthRaid/pathgen_stages.json, revisada) y la que escribe el auditor
-- cuando decide que un tramo se conduce por camino generado (settings/earthRaid/pathgen_stages.json). En el resto no
-- clasifica, no construye y no barre la calzada. MARK:pathgen-only-marked
M.LIST_MOD, M.LIST_AUDIT = '/earthRaid/pathgen_stages.json', '/settings/earthRaid/pathgen_stages.json'
local activeFor, activeOn = nil, false
-- (14-dic, el usuario, final del SS4 de Suecia: «en el trozo que hay al final sin camino, debemos allanar un poco el
-- terreno para generar un camino que quede natural como los que conecta, bien enlazado») tramos donde los huecos sin
-- carretera también se allanan, aunque no tengan puente ni hielo: lista `edit` de pathgen_stages.json. MARK:pathgen-edit-stages
function M.editMarked(ev, stg)
  if not (ev and stg) then return false end
  local key = tostring(ev) .. '/' .. tostring(stg)
  for _, f in ipairs({ M.LIST_MOD, M.LIST_AUDIT }) do
    local j = jsonReadFile(f)
    for _, k in ipairs(type(j) == 'table' and type(j.edit) == 'table' and j.edit or {}) do if k == key then return true end end
  end
  return false
end
function M.marked(ev, stg)
  if not (ev and stg) then return false end
  local key = tostring(ev) .. '/' .. tostring(stg)
  for _, f in ipairs({ M.LIST_MOD, M.LIST_AUDIT }) do
    local j = jsonReadFile(f)
    local list = type(j) == 'table' and (j.stages or j) or {}
    for _, k in ipairs(list) do if k == key then return true end end
    if type(list) == 'table' and list[key] == true then return true end
  end
  return false
end
-- el auditor lo apunta (o lo quita) según lo que mide
function M.setMarked(ev, stg, on)
  if not (ev and stg) then return end
  local key = tostring(ev) .. '/' .. tostring(stg)
  local j = jsonReadFile(M.LIST_AUDIT) or {}
  local list, out, had = j.stages or {}, {}, false
  for _, k in ipairs(list) do if k == key then had = true if on then out[#out + 1] = k end else out[#out + 1] = k end end
  if on and not had then out[#out + 1] = key end
  jsonWriteFile(M.LIST_AUDIT, { stages = out }, true)
  activeFor = nil
end
function M.update(t, along, dt)
  if postQ[1] then local f = table.remove(postQ, 1) local okQ, eQ = pcall(f) if not okQ then log('W', TAG, 'pathgen step: ' .. tostring(eQ)) end end
  if not M.enabled or not t then return end
  if activeFor ~= t then
    activeFor = t
    pcall(M.earthUnhide)   -- MARK:earth-hider
    local stg = package.loaded['earthRaid/stage']
    local st = stg and stg.state and stg.state()
    activeOn = M.FORCE == true or (st ~= nil and M.marked(st.eventId, st.stageId))
    M.editStage = st ~= nil and M.editMarked(st.eventId, st.stageId) or false
    log('I', TAG, 'pathgen ' .. (activeOn and 'ON' or 'off') .. ' for ' .. tostring(st and st.eventId) .. '/' .. tostring(st and st.stageId))
  end
  if not activeOn then return end
  pcall(M.trackClear, t, along, dt)   -- MARK:track-clear
  -- MARK:forest-strips (14-dic, vigilante: el despeje de un trozo eran hasta 139 ms y repetirlo entero cada fotograma,
  -- 231 fotogramas por encima de 12 ms) el despeje va por tiras: una consulta pequeña (FOREST_STRIP_R m) alrededor de un
  -- punto del eje por fotograma, avanzando FOREST_STRIP_M; un trozo de 200 m son ~10 fotogramas. Las marcas del trozo
  -- (que necesitan saber qué árboles quedan cerca) se ponen al acabar la primera pasada.
  if T == t then
    for _, s2 in ipairs(sections) do
      if s2.cfK and s2.built and s2.S and not s2.void then
        local S2 = s2.S
        local p = S2[math.min(#S2, s2.cfK)]
        local okS, near = pcall(clearForest, S2, s2, { x = p.x, y = p.y, z = p.th or 0, r = M.FOREST_STRIP_R, first = s2.cfFirst })
        if not okS then log('W', TAG, 'pathgen forest: ' .. tostring(near)) near = nil end
        if s2.cfNear and type(near) == 'table' then
          for _, e in ipairs(near) do
            local key = e.i * 4 + (e.side > 0 and 1 or 0)
            if not s2.cfSeen[key] then s2.cfSeen[key] = true s2.cfNear[#s2.cfNear + 1] = e end
          end
        end
        s2.cfK = s2.cfK + M.FOREST_STRIP_PTS
        if s2.cfK > #S2 + M.FOREST_STRIP_PTS / 2 then
          s2.cfK = nil
          if s2.cfFirst then
            s2.cfFirst = nil
            local nearAll = s2.cfNear or {}
            s2.cfNear, s2.cfSeen = nil, nil
            if not s2.marked then
              s2.marked = true
              local okM, err = pcall(mark, S2, s2, nearAll)
              if not okM then log('W', TAG, 'pathgen marks: ' .. tostring(err)) end
            end
            if s2.snow and alpha.TERRAIN_EDIT then
              local okR, errR = pcall(ruts, S2, s2)
              if not okR then log('W', TAG, 'pathgen ruts: ' .. tostring(errR)) end
            end
          end
        end
        break
      end
    end
  end
  if T == t then
    local tb0 = terrain()
    local anyEdit = alpha.TERRAIN_EDIT
    if not anyEdit then for _, sec in ipairs(sections) do if sec.edit then anyEdit = true break end end end
    if tb0 and anyEdit then pcall(verify, t, tb0, along) pcall(guardMaterials, tb0, along, dt) end
  end
  tick = tick + (dt or 0)
  if tick < 1 then return end
  tick = 0
  if T ~= t then M.clear() T = t end
  local a, tb = api(), terrain()
  local v = be:getPlayerVehicle(0)
  if not (a and a.toGame and tb and v and map and map.findClosestRoad and props.roadIndex()) then return end
  local cp = v:getPosition()
  -- NORMA (22-nov; probado: salía un "camino generado" falso de 0 a 104 m encima de una carretera del grafo, porque al
  -- aparecer el grafo de Earth aún estaba a medio cargar): no se clasifica ni se construye nada hasta que el grafo lleva
  -- GRAPH_STABLE_S segundos sin cambiar, y antes de construir un camino se vuelve a comprobar que sigue sin carretera.
  -- (12-dic, rendimiento) contar todos los nodos del grafo cada segundo era caro: con el grafo ya estable, cada 5 s
  local nodes = graphN or 0
  if (graphAge or 0) < M.GRAPH_STABLE_S or (graphAge % 5) == 0 then
    nodes = 0
    for _ in pairs(map.getMap().nodes or {}) do nodes = nodes + 1 end
  end
  if nodes ~= graphN then graphN = nodes graphAge = 0 else graphAge = graphAge + 1 end
  if nodes == 0 or graphAge < M.GRAPH_STABLE_S then return end
  classify(t, tb, along, cp.x, cp.y)
  pcall(M.trackUpdate, t, along)
  -- NORMA (22-nov, el usuario: "siguen apareciendo los árboles en el camino del puerto; elimínalos durante el tramo"):
  -- Earth carga el bosque por zonas DESPUÉS de construir el camino, así que el despeje se repite cada SWEEP_S segundos
  -- en los ~150 m de delante del coche mientras dura el tramo (también replanta lo que quede flotando en el talud).
  sweepT = sweepT + 1
  if sweepT >= M.SWEEP_S then
    sweepT = 0
    local x, y = gpos(t, math.min(endAt(t), along + M.ROAD_SWEEP_AHEAD_M))
    if x then
      local okR, nR = pcall(M.roadSweep, x, y, th(x, y))
      if not okR then log('W', TAG, 'pathgen roadSweep: ' .. tostring(nR)) end
      local sw
      for _, s2 in ipairs(sections) do
        if s2.built and s2.S and not s2.void and s2.to > along - 40 and s2.from < along + 160 then
          if not s2.cfK then s2.cfK = 1 end   -- MARK:forest-strips: otra pasada por tiras
        end
      end
    end
  end
  for _, sec in ipairs(sections) do
    if sec.to > along - 150 and sec.from < along + M.BUILD_NEAR_M then
      if not sec.built and not sec.checked then
        sec.checked = true
        local n, on = 0, 0
        for d = sec.from, sec.to, 5 do
          local x, y = gpos(t, d)
          if x then
            n = n + 1
            local _, _, dd = map.findClosestRoad(vec3(x, y, th(x, y) or 0))
            if dd and dd <= M.ROAD_GRAPH_M then on = on + 1 end
          end
        end
        if n > 0 and on / n > 0.7 then
          sec.built, sec.void = true, true
          log('I', TAG, string.format('pathgen: [%d-%d] descartado, ya hay carretera', sec.from, sec.to))
        end
      end
      if not sec.built then
        -- MARK:one-build (14-dic, «muchísimo lag»: dos trozos en el mismo fotograma, 430 ms) un trozo cada BUILD_GAP_S
        if os.clock() - lastBuild < M.BUILD_GAP_S then return end
        lastBuild = os.clock()
        local ok, done = pcall(build, t, tb, sec)
        if not ok then log('W', TAG, 'pathgen build: ' .. tostring(done)) sec.built = true end
      end
    end
  end
end

-- (13-dic, el usuario, viendo la repetición del shakedown de Umeå: «matorrales en mitad de la carretera, árboles») en la
-- repetición no corre update() (no se toca el terreno: MARK:replay-no-terrain) y BeamNG.Earth vuelve a cargar sus teselas
-- con todo su bosque al mover la repetición: los arbustos que se quitaron en la pasada reaparecían en el camino generado
-- (medido: un arbusto bajo el coche antes del puente, km 1,6, y varios en el km 1,9). Aquí solo se repasa el bosque (ni
-- terreno ni materiales): la calzada del grafo y los caminos generados ya construidos, alrededor del coche de la
-- repetición. La memoria de «ya mirado» de la pasada no vale (las teselas son nuevas): se vacía al empezar y en cada
-- salto de la repetición. MARK:replay-sweep
M.REPLAY_SWEEP_S = 1.5
-- (13-dic, el usuario: «han de quitarse los arbustos y árboles del camino que generamos durante el tramo y la repetición
-- para poder sacar tomas limpias») en la repetición el camino no se genera (no hay secciones) y el despeje no hacía nada;
-- y en el tramo, los árboles que Earth carga después de hacer el camino se quedaban. Barrido propio: los puntos del
-- trazado sin carretera del juego debajo (de 40 m detrás a TRACK_CLEAR_AHEAD_M delante), y fuera lo que tenga el tronco a
-- menos de CLEAR_M o la copa dentro del camino. Una búsqueda en el bosque cada TRACK_CLEAR_S. MARK:track-clear
M.TRACK_CLEAR_S, M.TRACK_CLEAR_AHEAD_M = 3, 220
-- (14-dic, el usuario: «han desaparecido todos los árboles de este camino justo al llegar yo. Esto no se puede permitir,
-- el pasillo de árboles era clave. Solo debes quitar los que estén dentro de la calzada estorbando el paso. Si están a
-- los lados no los toques») NORMA: solo se quita lo que tiene el TRONCO dentro de la calzada (TRACK_CLEAR_M del eje);
-- la copa no cuenta. Y solo en camino generado (en el tramo) o, en la repetición, donde el grafo está cargado y no hay
-- carretera: antes, con el grafo aún sin cargar, un camino de verdad se tomaba por «sin carretera» y se talaba entero.
M.TRACK_CLEAR_M = 2.4
-- (14-dic, el usuario: «sigue habiendo árboles en mitad del camino que estamos generando») BeamNG.Earth ya no guarda
-- su vegetación como elementos sueltos de un Forest que se puedan buscar y quitar (aquí daban 0 de 2639 Forest): la
-- lleva por teselas propias, cada una en su marco. Para lo que otros módulos necesitan ocultar ofrece su gancho
-- `trees.hiders[nombre](grupo, x, y, ancla)` y `trees.refreshNear`; es el que usamos: se apuntan los árboles, arbustos
-- y rocas con el pie a menos de EARTH_HIDE_M del eje del camino generado (su posición en el mundo se saca de la tesela
-- con geotile.apply) y el gancho los oculta. Solo vegetación: ni señales, ni postes, ni quitamiedos. Se quedan
-- ocultos también en la repetición; vuelven al montar otro tramo. Todo entre pcall: si Earth cambia, no se oculta
-- nada y no se rompe nada. MARK:earth-hider
M.EARTH_HIDE_M = 3.0      -- (14-dic: «no quites todos los árboles, solo los que estén dentro del camino») la media anchura, ni un palmo más
M.EARTH_HIDE_SHRUB_M = 4.6   -- los arbustos (no los árboles) se quitan de toda la franja entre las mallas
M.EARTH_HIDE_ENDS_M = 60  -- («en la entrada y salida también hay arbustos») y esto más allá de cada extremo, por el eje del tramo
local hideSet, hideTiles, hideOn, hideN = {}, {}, false, 0
local function vegGroup(g)
  g = tostring(g)
  return (g:find('decid', 1, true) or g:find('conifer', 1, true) or g:find('shrub', 1, true) or g:find('pine', 1, true)
    or g:find('oak', 1, true) or g:find('palm', 1, true) or g:find('juniper', 1, true) or g:find('tropical', 1, true)
    or g:find('mediterr', 1, true) or g:find('clump', 1, true) or g:find('rock', 1, true)) ~= nil
end
local function earthHider(g, x, y, anchor)
  local a = hideSet[anchor]
  if not a then return false end
  local ax = a[x]
  if ax == nil then return false end
  local v = ax[y]
  if v == true then return vegGroup(g) end
  -- MARK:earth-hider (14-dic, «sigo viendo arbustos en la calzada») los arbustos, hasta EARTH_HIDE_SHRUB_M del eje
  return v == 's' and tostring(g):lower():find('shrub', 1, true) ~= nil
end
function M.earthUnhide()
  local okT, trees = pcall(require, 'beamngEarth/trees')
  if okT and trees and trees.hiders then trees.hiders.earthRaid = nil end
  if okT and trees and trees.refreshNear then
    for _, e in pairs(hideTiles) do if e.any then pcall(trees.refreshNear, e.anchor, e.cx, e.cy, 1) end end
  end
  hideSet, hideTiles, hideOn, hideN = {}, {}, false, 0
end
-- pts: { {x, y}, ... } el eje del camino generado, un punto cada ~2 m; ver: cambia cuando hay camino nuevo
function M.earthHide(pts, ver)
  if #pts == 0 then return 0 end
  local okT, trees = pcall(require, 'beamngEarth/trees')
  local okG, gt = pcall(require, 'beamngEarth/geotile')
  if not (okT and okG and type(trees) == 'table' and type(gt) == 'table' and trees.debugTiles and trees.hiders and trees.refreshNear and gt.apply) then return 0 end
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs(pts) do x0, y0, x1, y1 = math.min(x0, p[1]), math.min(y0, p[2]), math.max(x1, p[1]), math.max(y1, p[2]) end
  local R, R2 = M.EARTH_HIDE_SHRUB_M, M.EARTH_HIDE_M ^ 2
  local RS2 = M.EARTH_HIDE_SHRUB_M ^ 2
  x0, y0, x1, y1 = x0 - R, y0 - R, x1 + R, y1 + R
  local n = 0
  for key, t in pairs(trees.debugTiles()) do
    local h = t.half or 128
    if t.f and t.s and t.n and t.cx and t.cx + h >= x0 and t.cx - h <= x1 and t.cy + h >= y0 and t.cy - h <= y1 then
      local id = tostring(t.id or key)
      local sig = tostring(t.n) .. ':' .. tostring(ver)
      local e = hideTiles[id]
      if not e or e.sig ~= sig then
        e = e or { anchor = t.anchor, cx = t.cx, cy = t.cy }
        e.sig = sig
        hideTiles[id] = e
        local pl = t.geo and (t.madePl or t.pl) or nil
        local f, st = t.f, t.s
        local found = 0
        for i = 1, t.n do
          local b = (i - 1) * st
          local x, y, z = f[b + 2], f[b + 3], f[b + 4]
          local wx, wy = x, y
          if pl then wx, wy = gt.apply(pl, x, y, z) end
          if wx >= x0 and wx <= x1 and wy >= y0 and wy <= y1 then
            for k = 1, #pts do
              local q = pts[k]
              local d2 = (q[1] - wx) ^ 2 + (q[2] - wy) ^ 2
              if d2 < RS2 then
                local a = hideSet[t.anchor]
                if not a then a = {} hideSet[t.anchor] = a end
                local ax = a[x]
                if not ax then ax = {} a[x] = ax end
                if not ax[y] then found = found + 1 end
                if d2 < R2 then ax[y] = true break
                elseif ax[y] ~= true then ax[y] = 's' end
              end
            end
          end
        end
        if found > 0 then
          e.any = true
          n = n + found
          if not hideOn then trees.hiders.earthRaid = earthHider hideOn = true end
          pcall(trees.refreshNear, t.anchor, t.cx, t.cy, 1)
        end
      end
    end
  end
  if n > 0 then hideN = hideN + n log('I', TAG, ('pathgen: %d trees and bushes on the generated path hidden (%d in total)'):format(n, hideN)) end
  return n
end
local tcT, tcOff, tcFor = 1e9, {}, nil
function M.trackClear(t, along, dt)
  if not t or not along then return 0 end
  tcT = tcT + (dt or 0)
  if tcT < M.TRACK_CLEAR_S then return 0 end
  tcT = 0
  local a = api()
  if not (a and a.toGame and map and map.findClosestRoad) then return 0 end
  if tcFor ~= t then tcFor, tcOff = t, {} end
  local pts = {}
  for s = math.floor(math.max(0, along - 40) / 4) * 4, math.min(endAt(t), along + M.TRACK_CLEAR_AHEAD_M), 4 do
    local e = tcOff[s]
    if e == nil then
      local x, y = gpos(t, s)
      if x then
        local z = th(x, y) or 0
        if T == t and activeOn then
          -- en el tramo: solo donde hay camino generado
          e = M.gapAt(t, s) and { x, y, z } or false
        else
          local okR, _, _, d = pcall(map.findClosestRoad, vec3(x, y, z))
          if okR and d and d < 80 then e = d >= 3.5 and { x, y, z } or false tcOff[s] = e end   -- sin grafo cerca: no se decide
        end
      end
    end
    if e then pts[#pts + 1] = e end
  end
  -- la vegetación de BeamNG.Earth, por su gancho (MARK:earth-hider)
  pcall(function()
    local P, nb = {}, 0
    for _, s2 in ipairs(sections) do if s2.built then nb = nb + 1 end end
    for s = math.floor(math.max(0, along - 60) / 2) * 2, math.min(endAt(t), along + M.TRACK_CLEAR_AHEAD_M + 60), 2 do
      local c = (T == t) and M.centerAt(t, s) or nil
      if c then P[#P + 1] = { c.x, c.y }
      elseif T == t and (M.gapAt(t, s + M.EARTH_HIDE_ENDS_M) or M.gapAt(t, s - M.EARTH_HIDE_ENDS_M)) then
        local x, y = gpos(t, s)
        if x then P[#P + 1] = { x, y } end
      end
    end
    if #P > 0 then M.earthHide(P, nb) end
  end)
  if #pts == 0 then return 0 end
  local cx, cy = gpos(t, math.min(endAt(t), along + 90))
  if not cx then return 0 end
  local n = 0
  local tcC, tcR = vec3(cx, cy, th(cx, cy) or 0), M.TRACK_CLEAR_AHEAD_M / 2 + 40
  local tcG = axisGrid(pts, 1, 2)
  for _, name in ipairs(forestNames()) do
    local f = scenetree.findObject(name)
    local okD, fd = pcall(f.getData, f)
    local okI, items = pcall(function() return fd:getItemsCircle(tcC, tcR) end)
    if okD and okI and items then
      for _, it in ipairs(items) do
        local okQ, iq = pcall(it.getPosition, it)
        if okQ and iq and inGrid(tcG, iq.x, iq.y) then pcall(function()
          local ip = iq
          local can
          for _, p in ipairs(pts) do
            local d = math.sqrt((ip.x - p[1]) ^ 2 + (ip.y - p[2]) ^ 2)
            if d < M.TRACK_CLEAR_M then
              do
                local rec = { forest = name, data = it:getData(), tr = copyTr(it), sc = it:getScale() }
                if sane(rec.tr) then fd:removeItem(it) removed[#removed + 1] = rec n = n + 1 end
                return
              end
            end
          end
        end) end
      end
    end
  end
  if n > 0 then M.stats.removed = (M.stats.removed or 0) + n end
  return n
end
M.REPLAY_SWEEP_ITEMS = 300
local rpT, rpAlong, rpClock = 0, nil, -1e9
function M.replaySweep(t, along, dt)
  if M.enabled and t and along then pcall(M.trackClear, t, along, dt) end   -- MARK:track-clear
  if not M.enabled or not t or T ~= t or not activeOn or not along then return end
  rpT = rpT + (dt or 0)
  if rpT < M.REPLAY_SWEEP_S then return end
  rpT = 0
  local a, tb = api(), terrain()
  if not (a and a.toGame and tb and map and map.findClosestRoad and props.roadIndex()) then return end
  local now = os.clock()
  if now - rpClock > 10 or (rpAlong and math.abs(along - rpAlong) > 200) then swept, sweptFor, sweptN = {}, T, 0 end
  rpClock, rpAlong = now, along
  local x, y = gpos(t, math.min(endAt(t), along + 60))
  if not x then return end
  local keep = M.SWEEP_ITEMS_MAX
  M.SWEEP_ITEMS_MAX = M.REPLAY_SWEEP_ITEMS
  local okR, nR = pcall(M.roadSweep, x, y, th(x, y))
  M.SWEEP_ITEMS_MAX = keep
  if not okR then log('W', TAG, 'pathgen replay roadSweep: ' .. tostring(nR)) end
  local sw
  for _, s2 in ipairs(sections) do
    if s2.built and s2.S and not s2.void and s2.to > along - 60 and s2.from < along + 180 then
      sw = sw or { x = x, y = y, z = th(x, y), r = 120 }
      local okS, errS = pcall(clearForest, s2.S, s2, sw)
      if not okS then log('W', TAG, 'pathgen replay sweep: ' .. tostring(errS)) end
    end
  end
end

-- el eje del camino generado en `along` (posición del juego), para la línea de guía; nil fuera de un camino generado
function M.centerAt(t, along)
  if t ~= T then return nil end
  for _, sec in ipairs(sections) do
    if sec.built and sec.S and along >= sec.S[1].s and along <= sec.S[#sec.S].s then
      local p = sec.S[math.max(1, math.min(#sec.S, math.floor((along - sec.S[1].s) / M.STEP_M + 0.5) + 1))]
      if p and p.H then return vec3(p.x, p.y, p.H) end
    end
  end
  return nil
end

-- ¿hay (o habrá) camino generado en `along`? también los trozos encontrados aún sin hacer (MARK:crest-not-on-generated)
function M.gapAt(t, along)
  if t ~= T then return false end
  for _, sec in ipairs(sections) do
    if sec.from and sec.to and along >= sec.from - 5 and along <= sec.to + 5 then return true end
  end
  return false
end

-- ¿en `along` el camino generado va por un puente, su rampa o agua? (ahí la línea de guía va por el camino generado)
function M.bridgeAt(t, along)
  if t ~= T then return false end
  for _, sec in ipairs(sections) do
    if sec.built and sec.S and along >= sec.S[1].s and along <= sec.S[#sec.S].s then
      local p = sec.S[math.max(1, math.min(#sec.S, math.floor((along - sec.S[1].s) / M.STEP_M + 0.5) + 1))]
      return p and (p.bridge or p.ramp or p.water or p.ice) and true or false
    end
  end
  return false
end
function M.sections() return sections end
-- ¿hay celda del camino generado en esta casilla entera? (los bancos de nieve no la tocan)
function M.hasCell(x, y) return cells[math.floor(x + 0.5) .. ':' .. math.floor(y + 0.5)] ~= nil end

-- MARK:deferred-restore (14-dic, dos cierres del juego: «A crash has happened in C++ code on secondary thread» 45 y 150 ms
-- después de retirar un tramo). Al retirar se devolvían de golpe, en un solo fotograma, miles de celdas del terreno y
-- miles de elementos del bosque, justo mientras el juego rehacía la colisión por los objetos que se borran. Ahora eso se
-- encola: empieza RESTORE_WAIT_S después y va por tandas pequeñas, un fotograma cada una (M.idleTick, desde main).
M.RESTORE_WAIT_S, M.RESTORE_CELLS, M.RESTORE_ITEMS = 1.5, 1200, 150
M.RESTORE_ON_CLEAR = false
local pendingQ = {}
function M.restorePending() return #pendingQ end
function M.idleTick()
  local q = pendingQ[1]
  if not q or os.clock() < q.at then return end
  local tb = terrain()
  if q.ci <= #q.cells then
    local last = math.min(#q.cells, q.ci + M.RESTORE_CELLS - 1)
    if tb then
      for k = q.ci, last do
        local rec = q.cells[k]
        local cur = th(rec.x, rec.y)
        if cur and rec.h1 and inBlock(tb, rec.x, rec.y) and math.abs(cur - rec.h1) < 0.06 then
          pcall(function() tb:setHeightWs(vec3(rec.x, rec.y, 0), rec.h0) end)
          if rec.m0 ~= nil then pcall(function() tb:setMaterialIdxWs(vec3(rec.x, rec.y, 0), rec.m0) end) end
          q.x0, q.y0 = math.min(q.x0 or rec.x, rec.x), math.min(q.y0 or rec.y, rec.y)
          q.x1, q.y1 = math.max(q.x1 or rec.x, rec.x), math.max(q.y1 or rec.y, rec.y)
        end
      end
    end
    q.ci = last + 1
    if q.ci > #q.cells and tb and q.x0 then
      gridUpdate(tb, q.x0, q.y0, q.x1, q.y1)
      M.regrass()
    end
    return
  end
  if q.ai <= #q.added then
    local last = math.min(#q.added, q.ai + M.RESTORE_ITEMS - 1)
    for k = q.ai, last do
      local r = q.added[k]
      pcall(function()
        local f = scenetree.findObject(r.forest)
        if f then f:getData():removeItem(r.item) end
      end)
    end
    q.ai = last + 1
    return
  end
  if q.ri <= #q.removed then
    local last = math.min(#q.removed, q.ri + M.RESTORE_ITEMS - 1)
    for k = q.ri, last do
      local r = q.removed[k]
      pcall(function()
        local f = scenetree.findObject(r.forest)
        if f and type(r.tr) == 'table' and sane(r.tr) then newItem(f:getData(), r.data, matrixOf(r.tr), r.sc) end
      end)
    end
    q.ri = last + 1
    return
  end
  table.remove(pendingQ, 1)
  -- por si acaso: ningún elemento corrupto en el bosque al acabar
  pcall(M.purgeCorrupt)
  log('I', TAG, ('pathgen: ground and forest put back (%d cells, %d + %d forest items)'):format(#q.cells, #q.added, #q.removed))
end

-- al retirar el tramo: el terreno y el bosque, como estaban (por tandas: MARK:deferred-restore)
function M.clear()
  pcall(M.clearTracks)
  local list = {}
  for _, rec in pairs(cells) do if rec.h1 then list[#list + 1] = rec end end
  -- MARK:no-restore (14-dic, tercer cierre del juego del día, 9 s después de retirar el tramo y con la devolución del
  -- bosque a medias: 7644 elementos volviendo a los Forest de BeamNG.Earth mientras Earth, tras recolocar al jugador,
  -- recargaba esas mismas teselas). El terreno y el bosque son de Earth y él los vuelve a cargar solo (el terreno en cada
  -- cambio de bloque, los árboles por teselas): al retirar el tramo ya NO se devuelve nada (RESTORE_ON_CLEAR = false).
  if M.RESTORE_ON_CLEAR and (#list > 0 or #added > 0 or #removed > 0) then
    pendingQ[#pendingQ + 1] = { at = os.clock() + M.RESTORE_WAIT_S, cells = list, added = added, removed = removed, ci = 1, ai = 1, ri = 1 }
  end
  for _, sec in ipairs(sections) do
    for _, r in ipairs(sec.decals or {}) do pcall(function() r:delete() end) end
  end
  for k = #postQ, 1, -1 do postQ[k] = nil end
  T, status, scanK, run, sections, cells, removed, tick = nil, {}, 0, nil, {}, {}, {}, 0
  offs, added = {}, {}
  lastRad, lastNarrow = nil, -1e9
end

return M
