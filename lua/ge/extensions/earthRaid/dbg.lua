-- Earth.Raid: modo de pruebas (22-nov). Atajos para comprobar un tramo sin conducirlo entero, desde la consola del juego
-- (o por MCP):  local d = require('earthRaid/dbg')
--   d.status()        fase, metros, línea de guía (propia o no, longitud, desvío máximo del trazado), caminos generados
--   d.go(metros)      lleva el coche a ese punto del tramo, en el CENTRO de la calzada y mirando en el sentido de marcha
--   d.run()           pasa de la fase actual hacia la carrera (control horario → línea de salida → cuenta atrás); llamarlo
--                     cada pocos segundos hasta que status() diga 'running'
--   d.handBack()      deja el coche como lo tenía el jugador: IA y guiado por script apagados (si quedan activos el juego
--                     anula el force feedback del volante), cámara del coche. LLAMARLO SIEMPRE AL ACABAR UNA PRUEBA.
-- NORMA: una prueba nunca deja el coche con la IA activa, la cámara libre ni mirando a un obstáculo.
local geo = require('earthRaid/geo')
local M = {}

local function api() return rawget(_G, 'beamngEarth_api') end
local function stage() return require('earthRaid/stage') end

local function gpos(t, s)
  local a = api()
  local la, lo = geo.toGeo(t, geo.at(t, math.max(0, math.min(t.total, s))))
  return a.toGame(la, lo, 0)
end

function M.go(along, back)
  local st = stage().state()
  local v = be:getPlayerVehicle(0)
  if not (st and st.track and v) then return false end
  local t = st.track
  local x, y = gpos(t, along)
  local x2, y2 = gpos(t, along + 8)
  local dx, dy = x2 - x, y2 - y
  local z = core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0
  local n1, n2, d = map.findClosestRoad(vec3(x, y, z))
  local m = map.getMap()
  if n1 and n2 and d and d < 15 and m.nodes[n1] and m.nodes[n2] then
    local A, B = m.nodes[n1].pos, m.nodes[n2].pos
    local sx, sy = B.x - A.x, B.y - A.y
    local L2 = sx * sx + sy * sy
    if L2 > 0.01 then
      local u = math.max(0, math.min(1, ((x - A.x) * sx + (y - A.y) * sy) / L2))
      x, y = A.x + sx * u, A.y + sy * u
      if sx * dx + sy * dy < 0 then sx, sy = -sx, -sy end
      dx, dy = sx, sy
    end
  end
  local l = math.sqrt(dx * dx + dy * dy)
  if l < 0.01 then return false end
  dx, dy = dx / l, dy / l
  x, y = x - dx * (back or 0), y - dy * (back or 0)
  z = core_terrain.getTerrainHeight(vec3(x, y, 0)) or z
  local q = quatFromDir(vec3(-dx, -dy, 0), vec3(0, 0, 1))
  v:setPositionRotation(x, y, z + 0.5, q.x, q.y, q.z, q.w)
  return true
end

-- (9-dic, «envíame al kilómetro 10») salto a un punto del tramo en marcha: el viaje lo hace BeamNG.Earth (carga la zona
-- y deja el coche en la carretera) y el tramo sigue contando desde ahí (avance e índice del trazado). MARK:dbg-seek
function M.seek(along)
  local st = stage().state()
  local a = api()
  if not (st and st.track and a and a.teleport) then return false end
  local t = st.track
  along = math.max(0, math.min(t.total - 5, along))
  local geo = require('earthRaid/geo')
  local x, y = geo.at(t, along)
  local la, lo = geo.toGeo(t, x, y)
  local _, _, i = geo.project(t, x, y, 1, 0, #t.pts)
  if not a.teleport(la, lo, 'earthRaid') then return false end
  st.along, st.hint = along, i or 1
  -- las notas de atrás no se cantan y la cola de voz se vacía (MARK:notes-skip-passed)
  if st.notes and st.noteIdx then
    local k = st.noteIdx
    while st.notes[k] and st.notes[k].at < along - 10 do k = k + 1 end
    st.noteIdx = k
  end
  pcall(function() require('earthRaid/audio').clear() end)
  return true
end

function M.run()
  local s = stage()
  local st = s.state()
  if not st then return 'sin tramo' end
  if st.phase == 'tc' then s.skipWait() M.go(0, 2.6) return 'a la línea de salida'
  elseif st.phase == 'approach' or (st.phase == 'staging' and not st.staged) then M.go(0, 2.6) return 'colocando'
  elseif st.phase == 'staging' then s.skipWait() return 'cuenta atrás' end
  return tostring(st.phase)
end

-- (28-nov) objetos del montaje que caen sobre el trazado entre dos puntos (pacas, barreras, cintas, vallas, bidones a
-- menos de `r` m del eje, por defecto 2,2). El montaje se hace por delante del coche: para revisar un tramo entero,
-- M.go() a cada trozo, esperar ~15 s y llamar aquí. Devuelve la lista.
function M.blockers(lo, hi, r)
  local st = stage().state()
  if not (st and st.track) then return {} end
  local geo, props, t = require('earthRaid/geo'), require('earthRaid/props'), st.track
  lo, hi, r = lo or 0, hi or t.total, r or 2.2
  local pts = {}
  for d = math.max(0, lo - 150), math.min(t.total, hi + 150), 2 do local x, y = geo.at(t, d) pts[#pts + 1] = { x, y, d } end
  local res = {}
  for _, it in ipairs(props.all()) do
    local k = tostring(it.kind)
    if k:find('hay') or k:find('lasticBarrier') or k:find('^tape') or k:find('arrel') or k:find('fence') or k:find('meshBarricade') then
      local x, y = geo.toLocal(t, it.lat, it.lon)
      local bd, ba = 1e9, 0
      for _, p in ipairs(pts) do local dd = (p[1] - x) ^ 2 + (p[2] - y) ^ 2 if dd < bd then bd, ba = dd, p[3] end end
      bd = math.sqrt(bd)
      if bd < r and ba >= lo and ba <= hi then res[#res + 1] = string.format('%s %.1fm@%.0f', k, bd, ba) end
    end
  end
  return res
end

function M.status()
  local st = stage().state()
  if not st then return 'sin tramo' end
  local t = st.track
  local a = api()
  local rp = core_groundMarkers and core_groundMarkers.routePlanner
  local n, worst = rp and rp.path and #rp.path or 0, 0
  for i = 1, n do
    local q = rp.path[i].pos
    local la, lo = a.toGeo(q.x, q.y, q.z)
    local lx, ly = geo.toLocal(t, la, lo)
    local _, lat = geo.project(t, lx, ly, 1, 0, #t.pts)
    if lat > worst then worst = lat end
  end
  local pg = package.loaded['earthRaid/pathgen']
  local secs = {}
  for _, s2 in ipairs(pg and pg.sections() or {}) do secs[#secs + 1] = ('%.0f-%.0f%s'):format(s2.from, s2.to, s2.built and '' or '?') end
  return ('fase=%s along=%.0f/%.0f linea=%d pts propia=%s largo=%.0fm desvio=%.0fm caminos=[%s]'):format(tostring(st.phase), st.along or -1,
    t.total, n, tostring(rp and rp.path and rp.path._earthRaid == true), rp and rp.distance or 0, worst, table.concat(secs, ' '))
end

-- la IA y el guiado por script del coche del jugador, apagados (con cualquiera activo el juego deja el volante sin fuerza)
function M.aiOff()
  local v = be:getPlayerVehicle(0)
  if v then
    v:queueLuaCommand("if ai then pcall(ai.stopFollowing) pcall(ai.scriptStop) if ai.mode ~= 'disabled' then pcall(ai.setState, { mode = 'disabled' }) end end")
  end
end

-- (7-dic, el usuario: «va dando golpes de gas y freno, se ve y se oye raro») el guiado por trayectoria del juego pisa a
-- fondo o suelta de golpe para clavar la hora de cada punto. Mientras conduce el piloto, el gas y el freno que pide pasan
-- por un filtro en el coche: suben y bajan poco a poco (el freno, algo más deprisa al pisar). MARK:pilot-smooth
M.SMOOTH = { gasUp = 0.05, gasDown = 0.09, brakeUp = 0.14, brakeDown = 0.07 }
local function smoothInputs(on)
  local v = be:getPlayerVehicle(0)
  if not v then return end
  if not on then
    v:queueLuaCommand("if __erSm then __erSm.on = false end")
    return
  end
  local k = M.SMOOTH
  v:queueLuaCommand(([[
    if not __erSm then
      __erSm = { t = 0, b = 0 }
      local ev = input.event
      __erSm.ev = ev
      input.event = function(name, val, ...)
        local s = __erSm
        if s.on and type(val) == 'number' then
          if name == 'throttle' then
            s.t = s.t + (val - s.t) * (val > s.t and s.gu or s.gd)
            val = s.t
          elseif name == 'brake' then
            s.b = s.b + (val - s.b) * (val > s.b and s.bu or s.bd)
            val = s.b
          end
        end
        return ev(name, val, ...)
      end
    end
    __erSm.on, __erSm.t, __erSm.b = true, 0, 0
    __erSm.gu, __erSm.gd, __erSm.bu, __erSm.bd = %g, %g, %g, %g
  ]]):format(k.gasUp, k.gasDown, k.brakeUp, k.brakeDown))
end

-- (7-dic, noche: «parece que solo va en primera»; en Kefalari se quedó en punto muerto) el volante del usuario tiene una
-- palanca H (botones gear1..gear8, gearR) y el pedal de embrague: la palanca manda la marcha aunque conduzca la IA (en
-- primera = solo primera; en punto muerto = parado con el motor a tope). Mientras conduce el piloto se bloquean las
-- acciones de marchas, embrague y pedales del jugador; al devolver el coche se desbloquean. MARK:pilot-block-player
M.PLAYER_ACTIONS = { 'gear1', 'gear2', 'gear3', 'gear4', 'gear5', 'gear6', 'gear7', 'gear8', 'gearR', 'gearN', 'shiftUp',
  'shiftDown', 'clutch', 'accelerate', 'brake', 'accelerate_brake', 'parkingbrake', 'steering', 'steer_left', 'steer_right' }
local blocked = false
local function blockPlayer(on)
  local f = rawget(_G, 'core_input_actionFilter')
  if not (f and f.setGroup and f.addAction) then return end
  if on == blocked then return end
  pcall(function()
    if on then f.setGroup('earthRaid_pilot', M.PLAYER_ACTIONS) end
    f.addAction(0, 'earthRaid_pilot', on)
  end)
  blocked = on
  -- y la caja en automático (arcade): al tocar la palanca H el juego la pasa a «realista» y la IA no cambia de marcha
  -- (se quedaba en primera o en punto muerto); al devolver el coche, el modo que tenía el jugador
  local v = be:getPlayerVehicle(0)
  if v then
    if on then
      v:queueLuaCommand("local mc = controller and controller.mainController if mc and mc.setGearboxMode then "
        .. "__erGbMode = __erGbMode or electrics.values.gearboxMode pcall(mc.setGearboxMode, 'arcade') end")
    else
      v:queueLuaCommand("local mc = controller and controller.mainController if mc and mc.setGearboxMode and __erGbMode then "
        .. "pcall(mc.setGearboxMode, __erGbMode) end __erGbMode = nil")
    end
  end
end
M.blockPlayer = blockPlayer

local P
function M.handBack()
  -- (28-nov) el piloto de pruebas seguía replanificando tras devolver el coche: se apaga también
  if P then P.on = false end
  blockPlayer(false)
  smoothInputs(false)
  M.aiOff()
  if commands and commands.isFreeCamera and commands.isFreeCamera() then pcall(core_camera.setByName, 0, 'orbit') end
  return true
end

-- ---- piloto de pruebas ------------------------------------------------------------------------------------------------
-- (22-nov, el usuario: "una conducción de prueba como un piloto profesional, para ver si la inteligencia del juego puede
-- añadir otros coches competitivos"). La IA normal del juego necesita carreteras en su grafo y el tramo tiene trozos sin
-- ellas, así que se usa el guiado por trayectoria del juego (scriptai): se le da la línea del tramo (la misma de la guía)
-- con una hora para cada punto, calculada con un perfil de velocidad de piloto: en cada punto, lo que permite el radio de
-- la curva (agarre lateral `alat`), frenando antes (`brake`) y acelerando después (`acc`), con tope `vmax`. Se replanifica
-- cada REPLAN_M desde la posición y velocidad reales. Se mide: tiempo, velocidad media, separación máxima de la línea,
-- segundos y veces fuera del camino, daños.
M.REPLAN_M = 120
M.PLAN_AHEAD_M = 450
M.OFF_M = 3.0
M.RESCUE_S = 10          -- atascado más de esto: rescate al centro de la calzada
function M.pilot(opts)
  opts = opts or {}
  -- (6-dic, rodaje en SS1 Umeå: frenaba como en asfalto (4 m/s²) y entraba recto a las barreras de la horquilla del
  -- km 0,35, dos veces) perfil prudente para rodar: `safe = true` (o `snow = true`) frena pronto y suave, pasa las curvas
  -- despacio y no baja de 3 m/s en las horquillas. En nieve usar siempre el prudente. MARK:pilot-safe
  -- perfiles de rodaje: dbg.pilot({ profile = 'snow' | 'gravel' | 'asphalt' }) (6-dic, tarde: en nieve con 1,5 m/s² de
  -- lateral aún se dio en el km 1,2 de SS1 Umeå; se baja a 1,2). `vmax` se puede dar aparte, sin pasar del tope del perfil.
  local fast = opts.fast == true
  local prof = opts.profile or ((opts.safe or opts.snow) and 'snow') or nil
  -- (6-dic, 16 h: en nieve con 1,2 iba a 20 km/h de media, sin ritmo para el vídeo; asfalto con 3,0 se salió en Obejo)
  local PROF = { snow = { 1.6, 1.6, 1.6, 17 }, gravel = { 1.9, 2.0, 2.4, 20 }, asphalt = { 2.5, 2.4, 3.4, 23 } }
  if prof and PROF[prof] then
    local q = PROF[prof]
    opts = { alat = q[1], acc = q[2], brake = q[3], vmax = math.min(opts.vmax or q[4], q[4] + 3), safe = true }
  end
  -- (7-dic, «para pasadas impresionantes debería ir rápido») dbg.pilot({ profile = ..., fast = true }): un 30 % más de
  -- agarre lateral, aceleración y frenada, y un 35 % más de velocidad punta que el perfil prudente. MARK:pilot-fast
  if fast and opts.alat and opts.acc and opts.brake and opts.vmax then
    opts.alat, opts.acc, opts.brake, opts.vmax = opts.alat * 1.3, opts.acc * 1.3, opts.brake * 1.3, opts.vmax * 1.35
  end
  smoothInputs(opts.smooth ~= false)
  blockPlayer(true)
  P = { on = true, safe = opts.safe, alat = opts.alat or 3.0, acc = opts.acc or 2.2, brake = opts.brake or 4.0, vmax = opts.vmax or 30,
    maxOff = 0, offTime = 0, offEvents = 0, time = 0, dist = 0, plans = 0, worst = {}, vTop = 0 }
  return true
end
function M.pilotStop()
  if P then P.on = false end
  M.handBack()
end
function M.pilotReport()
  if not P then return 'sin piloto' end
  local w = {}
  for _, e in ipairs(P.worst) do w[#w + 1] = ('%.0fm:%.1f'):format(e[1], e[2]) end
  return ('piloto on=%s fin=%s desatascos=' .. tostring(P.unstuck or 0) .. ' tiempo=%.1fs dist=%.0fm media=%.0f km/h punta=%.0f km/h planes=%d sepMax=%.1fm fuera=%.1fs (%d veces) daño=%s crono=%s rescates=%s | peores: %s')
    :format(tostring(P.on), tostring(P.finished), P.time, P.dist, P.time > 0 and P.dist / P.time * 3.6 or 0, P.vTop * 3.6, P.plans, P.maxOff,
      P.offTime, P.offEvents, tostring(P.damage), tostring(P.stageTime), P.rescues and table.concat(P.rescues, ',') or '0', table.concat(w, ' '))
end

local function trackPoint(a, t, s, z)
  local x, y = geo.at(t, s)
  local la, lo = geo.toGeo(t, x, y)
  local gx, gy = a.toGame(la, lo, 0)
  if not gx then return nil end
  return vec3(gx, gy, z or 0)
end
local function obstacles(a, cp)
  local out = {}
  for _, it in ipairs(require('earthRaid/props').all()) do
    if it.lat and it.kind ~= 'line' and it.kind ~= 'cone' then
      local x, y = a.toGame(it.lat, it.lon, 0)
      if x and (x - cp.x) ^ 2 + (y - cp.y) ^ 2 < 700 * 700 then out[#out + 1] = { x, y } end
    end
  end
  return out
end
local function nearObstacle(list, p, r)
  local r2 = r * r
  for i = 1, #list do
    local o = list[i]
    if (o[1] - p.x) ^ 2 + (o[2] - p.y) ^ 2 < r2 then return true end
  end
  return false
end

local function plan(st, veh, along)
  local obst
  local t = st.track
  local a = api()
  local guide = require('earthRaid/guide')
  local dressing = require('earthRaid/dressing')
  local cp = veh:getPosition()
  local pts = { vec3(cp.x, cp.y, cp.z) }
  local toEnd = false
  for s = along + 4, along + M.PLAN_AHEAD_M, 2.5 do
    local p
    if s <= t.total then
      p = guide.linePoint(a, t, s)
      -- (6-dic, SS1 Umeå km 0,33: la línea de la guía se iba 5 m al lado de las barreras de la curva y el piloto se las
      -- comía) si la guía se separa del trazado y por ella hay un objeto del montaje, se va por el trazado. MARK:pilot-clear-line
      local tp = trackPoint(a, t, s, p.z)
      if tp and (tp.x - p.x) ^ 2 + (tp.y - p.y) ^ 2 > 4 then
        obst = obst or obstacles(a, cp)
        if nearObstacle(obst, p, 2.6) and not nearObstacle(obst, tp, 1.2) then p = tp end
      end
    else
      -- pasada la meta: hasta el control STOP, donde se para
      local over = s - t.total
      local sa = dressing.stopAt(t)
      if over > sa - 4 then toEnd = true break end
      local la, lo = dressing.lineAt(t, t.total, over)
      if la then
        local x, y = a.toGame(la, lo, 0)
        if x then p = vec3(x, y, core_terrain.getTerrainHeight(vec3(x, y, 0)) or cp.z) end
      end
    end
    if p and p:squaredDistance(pts[#pts]) > 2.25 then pts[#pts + 1] = p end
  end
  local n = #pts
  if n < 4 then return false end
  -- velocidad que permite la curva en cada punto (radio por tres puntos separados ~7,5 m)
  local v = {}
  for i = 1, n do
    local p0, p1, p2 = pts[math.max(1, i - 3)], pts[i], pts[math.min(n, i + 3)]
    local ax, ay, bx, by = p1.x - p0.x, p1.y - p0.y, p2.x - p1.x, p2.y - p1.y
    local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
    local vi = P.vmax
    if la > 0.5 and lb > 0.5 then
      local cross = math.abs(ax * by - ay * bx) / (la * lb)
      local dot = (ax * bx + ay * by) / (la * lb)
      local ang = math.atan2(cross, dot)
      if ang > 0.01 then
        local R = (la + lb) / 2 / ang
        vi = math.min(P.vmax, math.sqrt(P.alat * R))
      end
    end
    v[i] = math.max(P.safe and 3 or 5, vi)
  end
  -- (7-dic) el radio medido punto a punto sale con dientes de sierra y el coche aceleraba y frenaba entre dos puntos
  -- seguidos: en cada punto, lo más lento de sus vecinos (±2) y después una media (±2). MARK:pilot-smooth-speed
  do
    local m = {}
    for i = 1, n do
      local lo = v[i]
      for j = math.max(1, i - 2), math.min(n, i + 2) do if v[j] < lo then lo = v[j] end end
      m[i] = lo
    end
    for i = 1, n do
      local sum, c = 0, 0
      for j = math.max(1, i - 2), math.min(n, i + 2) do sum, c = sum + m[j], c + 1 end
      v[i] = sum / c
    end
  end
  -- al final de lo planificado: parado si es el STOP; si no, una velocidad prudente (aún no se ve lo que viene)
  v[n] = toEnd and 0.5 or math.min(v[n], 12)
  local vel = veh:getVelocity()
  v[1] = math.max(1, math.sqrt(vel.x * vel.x + vel.y * vel.y))
  local ds = {}
  for i = 2, n do ds[i] = pts[i]:distance(pts[i - 1]) end
  for i = n - 1, 2, -1 do v[i] = math.min(v[i], math.sqrt(v[i + 1] ^ 2 + 2 * P.brake * ds[i + 1])) end
  for i = 2, n do v[i] = math.min(v[i], math.sqrt(v[i - 1] ^ 2 + 2 * P.acc * ds[i])) end
  local tt = 0
  local parts = { ('{x=%.2f,y=%.2f,z=%.2f,t=0}'):format(pts[1].x, pts[1].y, pts[1].z) }
  for i = 2, n do
    tt = tt + ds[i] / math.max(0.5, (v[i] + v[i - 1]) / 2)
    parts[#parts + 1] = ('{x=%.2f,y=%.2f,z=%.2f,t=%.3f}'):format(pts[i].x, pts[i].y, pts[i].z, tt)
  end
  veh:queueLuaCommand('ai.startFollowing({' .. table.concat(parts, ',') .. '}, 0, 1, "neverReset")')
  P.pts, P.planAt, P.plans, P.toEnd = pts, along, P.plans + 1, toEnd
  return true
end

-- (8-dic, el usuario: «el piloto sigue la línea literal sin seguir la carretera… quiero verlo al 100 % y cambiando de
-- marcha») piloto de carreras: la IA del propio juego (modo manual) por una ruta de nodos del grafo de carreteras que
-- sigue el tramo. Conduce por la calzada aunque la línea se despiste, decide frenada y marchas ella sola. La ruta se
-- rehace cada R_REPLAN_M con los nodos que BeamNG.Earth tenga cargados alrededor del coche. Donde no hay carretera
-- (tramo en obras) se usa el piloto por trayectoria. dbg.racer({ aggr = 1.0 }) / dbg.racerStop(). MARK:pilot-racer
local R
M.R_STEP_M, M.R_AHEAD_M, M.R_REPLAN_M, M.R_SNAP_M = 60, 600, 150, 9
local function racerRoute(st, along)
  local a, t, g = api(), st.track, require('earthRaid/guide')
  local m = map.getMap()
  local wps, last = {}, nil
  for s = along + 15, math.min(t.total + 60, along + M.R_AHEAD_M), M.R_STEP_M do
    local p = g.linePoint(a, t, math.min(s, t.total))
    local n1, n2, d = map.findClosestRoad(p)
    if not n1 or not d or d > M.R_SNAP_M then break end
    local A, B = m.nodes[n1], m.nodes[n2]
    local nid = (A and B and (A.pos:squaredDistance(p) <= B.pos:squaredDistance(p))) and n1 or n2
    if nid ~= last then wps[#wps + 1], last = nid, nid end
  end
  if #wps < 2 then return nil end
  -- unir con el camino más corto del grafo: entre puntos a 60 m es la propia carretera del tramo
  local route = { wps[1] }
  for i = 2, #wps do
    local seg = map.getPath(wps[i - 1], wps[i])
    if not seg or #seg < 2 then break end
    local len = 0
    for j = 2, #seg do len = len + m.nodes[seg[j - 1]].pos:distance(m.nodes[seg[j]].pos) end
    if len > 2.5 * m.nodes[wps[i - 1]].pos:distance(m.nodes[wps[i]].pos) + 40 then break end -- rodeo: no es el tramo
    for j = 2, #seg do route[#route + 1] = seg[j] end
  end
  return #route >= 3 and route or nil
end
function M.racer(opts)
  opts = opts or {}
  local veh = be:getPlayerVehicle(0)
  if not veh then return 'sin coche' end
  if P then P.on = false end
  blockPlayer(true)
  R = { on = true, aggr = opts.aggr or (({ snow = 0.35, gravel = 0.5 })[(package.loaded['earthRaid/dressing'] or {}).surface] or 0.65), planAt = nil, time = 0, dist = 0, vTop = 0, plans = 0, fallback = 0, shifts = 0, gearMax = 0 }
  veh:queueLuaCommand("local mc = controller and controller.mainController if mc and mc.setGearboxMode then pcall(mc.setGearboxMode, 'arcade') end")
  return true
end
function M.racerStop()
  if R then R.on = false end
  if P then P.on = false end
  M.handBack()
end
function M.racerReport()
  if not R then return 'sin piloto de carreras' end
  return ('carreras on=%s fin=%s tiempo=%.1fs dist=%.0fm media=%.0f km/h punta=%.0f km/h rutas=%d tramosSinCarretera=%d marchaMax=%d rescates=' .. tostring(R.rescues or 0) .. ' crono=%s')
    :format(tostring(R.on), tostring(R.finished), R.time, R.dist, R.time > 0 and R.dist / R.time * 3.6 or 0, R.vTop * 3.6, R.plans,
      R.fallback, R.gearMax, tostring(R.stageTime))
end
local function racerTick(dt)
  local st = stage().state()
  local veh = be:getPlayerVehicle(0)
  if not (st and veh) then R.on = false return end
  if st.phase ~= 'running' and st.phase ~= 'toStop' then
    if R.started then R.on, R.finished, R.stageTime = false, true, st.time pcall(M._testerSave) M.handBack() end
    return
  end
  R.started = true
  local vel = veh:getVelocity()
  local sp = math.sqrt(vel.x * vel.x + vel.y * vel.y)
  R.time, R.dist = R.time + dt, R.dist + sp * dt
  if R.skipTop then R.skipTop = R.skipTop - dt if R.skipTop <= 0 then R.skipTop = nil end elseif sp > R.vTop then R.vTop = sp end
  R.gq = (R.gq or 0) + dt
  if R.gq > 1 then
    R.gq = 0
    veh:queueLuaCommand("obj:queueGameEngineLua('local d=package.loaded[\"earthRaid/dbg\"] if d and d._gear then d._gear(' .. tostring(electrics.values.gearIndex or 0) .. ') end')")
  end
  local along = st.along or 0
  -- accidente o atasco: parado más de 5 s → al centro de la carretera unos metros más adelante y ruta nueva
  if st.phase == 'running' and R.time > 6 and R.mode ~= 'script' then
    if sp < 1.0 then R.lowT = (R.lowT or 0) + dt else R.lowT = 0 end
    if R.lowT > 5 then
      R.lowT, R.rescues = 0, (R.rescues or 0) + 1
      if R.test then R.test.issue('rescate', along, 'parado 5 s (accidente o atasco)') end
      local g, a = require('earthRaid/guide'), api()
      local p = g.linePoint(a, st.track, along + 8)
      local q = g.linePoint(a, st.track, along + 18)
      local n1, n2 = map.findClosestRoad(p)
      local m = map.getMap()
      if n1 and n2 and m.nodes[n1] and m.nodes[n2] then
        local A, B = m.nodes[n1].pos, m.nodes[n2].pos
        local ab = B - A local L = ab:squaredLength()
        if L > 0 then local u = math.max(0, math.min(1, (p - A):dot(ab) / L)) p = A + ab * u end
      end
      local dir = (q - p) dir.z = 0 dir:normalize()
      local h = Engine.castRay(p + vec3(0, 0, 4), p - vec3(0, 0, 10), true, false)
      local z = (h and h.pt.z or p.z) + 0.6
      veh:queueLuaCommand('ai.setState({mode="disabled"})')
      veh:resetBrokenFlexMesh() -- (8-dic: volvía con la rueda arrancada) se repara como al recuperar
      veh:queueLuaCommand('obj:requestReset(RESET_PHYSICS)')
      R.skipTop = 2
      spawn.safeTeleport(veh, vec3(p.x, p.y, z), quatFromDir(dir, vec3(0, 0, 1)), true)
      R.planAt, R.hold = nil, 1.5 -- el reinicio de físicas del coche apaga la IA: la ruta se da después
      return
    end
  end
  if R.hold then R.hold = R.hold - dt if R.hold > 0 then return end R.hold = nil end
  if st.phase == 'toStop' then
    -- pasada la meta: el piloto de siempre lo lleva al STOP
    R.finished, R.stageTime = true, st.time
    pcall(M._testerSave)
    if not (P and P.on) then R.on = false M.pilot({ profile = 'asphalt' }) end
    return
  end
  if R.mode == 'script' then
    -- sin carretera: piloto por trayectoria hasta que vuelva a haber grafo
    R.tryT = (R.tryT or 0) + dt
    if R.tryT < 2 then return end
    R.tryT = 0
    local route = racerRoute(st, along)
    if not route then return end
    -- (9-dic, probador en SS15 km 1,8: al volver del piloto por trayectoria la IA se quedaba parada y encadenó 60
    -- rescates) se deja el coche como al empezar: piloto antiguo fuera, mandos limpios, y la ruta se da 1 s después.
    if P then P.on = false end
    pcall(M.handBack)
    pcall(blockPlayer, true)
    veh:queueLuaCommand("local mc = controller and controller.mainController if mc and mc.setGearboxMode then pcall(mc.setGearboxMode, 'arcade') end")
    R.mode, R.planAt, R.hold = nil, nil, 1
    return
  end
  if R.planAt and along - R.planAt < M.R_REPLAN_M then return end
  local route = racerRoute(st, along)
  if not route then
    R.mode, R.fallback = 'script', R.fallback + 1
    if R.test then R.test.issue('sin_carretera', along, 'sin carretera en el mapa: piloto por trayectoria') end
    M.pilot({ profile = 'asphalt', fast = true })
    return
  end
  local parts = {}
  for i = 1, #route do parts[#parts + 1] = string.format('%q', route[i]) end
  veh:queueLuaCommand(("ai.setState({mode='manual'}) ai.driveUsingPath({wpTargetList={%s}, aggression=%.2f, avoidCars='off', driveInLane='off', routeSpeedMode='off'})")
    :format(table.concat(parts, ','), R.aggr))
  R.planAt, R.plans = along, R.plans + 1
end
-- (9-dic, el usuario: «necesitamos algo que pruebe rápido como un jugador y se encuentre los mismos problemas») probador:
-- el piloto de carreras recorre el tramo entero y apunta, con su km, lo que le pasaría a un jugador: rescates (accidente
-- o atasco), tramos sin carretera, tirones del mod (> TEST_SPIKE_MS), objetos dentro de la calzada, línea de guía fuera de
-- la carretera y carreteras rotas detectadas. Guarda /settings/earthRaid/probador.json. dbg.tester() / dbg.testerReport().
-- MARK:tester
M.TEST_SPIKE_MS = 30
local function testerSave()
  if not (R and R.test) then return end
  local T = R.test
  pcall(function()
    jsonWriteFile('/settings/earthRaid/probador.json', { event = T.event, stage = T.stage, started = T.started, km = T.km, timeS = R.time,
      avgKmh = R.time > 0 and R.dist / R.time * 3.6 or 0, finished = R.finished == true, stageTime = R.stageTime, counts = T.counts,
      issues = T.issues, spikeWorstMs = T.spikeWorst, spikesBy = T.by }, true)
  end)
end
function M.tester(opts)
  local st = stage().state()
  if not st then return 'sin tramo' end
  local ok = M.racer(opts)
  if ok ~= true then return ok end
  local T = { issues = {}, counts = {}, seen = {}, event = st.eventId, stage = st.stageId, started = os.date('%Y-%m-%d %H:%M'), km = 0, spikeWorst = 0, t = 0 }
  function T.issue(kind, along, text, key)
    key = key or (kind .. math.floor((along or 0) / 50))
    if T.seen[key] then return end
    T.seen[key] = true
    T.counts[kind] = (T.counts[kind] or 0) + 1
    if #T.issues < 400 then T.issues[#T.issues + 1] = { kind = kind, km = math.floor((along or 0)) / 1000, text = text } end
  end
  R.test = T
  -- tirones del mod: se mide stage.update
  local S = stage()
  if not S.__testWrapped then
    local up = S.update
    S.__testWrapped = up
    -- quién gasta el tiempo: se miden las partes del mod que trabajan dentro del fotograma
    local parts = {}
    for _, pr in ipairs({ { 'ice', 'update' }, { 'winter', 'update' }, { 'dressing', 'runJobsNear' }, { 'dressing', 'collision' },
      { 'props', 'pump' }, { 'props', 'reground' }, { 'steps', 'update' }, { 'pathgen', 'update' }, { 'userlayout', 'update' },
      { 'guide', 'tick' }, { 'bridges', 'update' }, { 'vhud', 'update' }, { 'ghost', 'update' } }) do
      local Mo = package.loaded['earthRaid/' .. pr[1]]
      local f = Mo and Mo[pr[2]]
      if type(f) == 'function' then
        local name = pr[1] .. '.' .. pr[2]
        Mo[pr[2]] = function(...)
          local t0 = os.clockhp()
          local a1, a2, a3, a4 = f(...)
          parts[name] = (parts[name] or 0) + (os.clockhp() - t0) * 1000
          return a1, a2, a3, a4
        end
      end
    end
    S.update = function(a, b)
      for k in pairs(parts) do parts[k] = nil end
      local t0 = os.clockhp()
      local r = up(a, b)
      local ms = (os.clockhp() - t0) * 1000
      if R and R.on and R.test and ms > M.TEST_SPIKE_MS then
        local s2 = S.state()
        if ms > R.test.spikeWorst then R.test.spikeWorst = ms end
        local top, topMs = 'stage', 0
        for k, v in pairs(parts) do if v > topMs then top, topMs = k, v end end
        -- (winter.update incluye a ice.update: si el hielo es casi todo, se nombra el hielo)
        if top == 'winter.update' and (parts['ice.update'] or 0) > 0.7 * topMs then top = 'ice.update' end
        R.test.by = R.test.by or {}
        R.test.by[top] = (R.test.by[top] or 0) + 1
        R.test.issue('tiron', s2 and s2.along or 0, ('%.0f ms en un fotograma, sobre todo %s (%.0f ms)'):format(ms, top, topMs))
      end
      return r
    end
  end
  return true
end
local function testerTick(dt)
  local T = R.test
  T.t = T.t + dt
  if T.t < 1 then return end
  T.t = 0
  local st = stage().state()
  if not (st and st.phase == 'running') then return end
  local along = st.along or 0
  T.km = along / 1000
  local a, g = api(), require('earthRaid/guide')
  local m = map.getMap()
  -- línea de guía fuera de la carretera
  pcall(function()
    local p = g.linePoint(a, st.track, along + 30)
    local _, _, d = map.findClosestRoad(p)
    if R.mode ~= 'script' and d and d > 3 and d < 100 then T.issue('linea_fuera', along + 30, ('la línea de guía va a %.0f m de la carretera'):format(d)) end
  end)
  -- objetos dentro de la calzada, por delante
  pcall(function()
    local veh = be:getPlayerVehicle(0)
    local cp = veh:getPosition()
    for _, it in ipairs(require('earthRaid/props').all()) do
      if it.obj and not it.hidden and it.lat and it.kind ~= 'line' and it.kind ~= 'sensor' and not it.park and not it.closure and not it.userLayout then
        local x, y = a.toGame(it.lat, it.lon)
        if x and (x - cp.x) ^ 2 + (y - cp.y) ^ 2 < 70 * 70 then
          local n1, n2, d = map.findClosestRoad(vec3(x, y, cp.z))
          local r = n1 and m.nodes[n1] and m.nodes[n1].radius or 3
          -- solo cuenta la carretera DEL TRAMO (no una calle lateral cortada): el objeto tiene que estar junto a la línea
          local okS, sO = pcall(function() local lx, ly = require('earthRaid/geo').toLocal(st.track, it.lat, it.lon) return (require('earthRaid/geo').project(st.track, lx, ly, 1, 0, #st.track.pts)) end)
          local lp = okS and sO and g.linePoint(a, st.track, sO)
          local dl = lp and math.sqrt((lp.x - x) ^ 2 + (lp.y - y) ^ 2) or 99
          if d and d < r - 0.3 and dl < r - 0.3 then
            T.issue('objeto_en_calzada', along, ('%s a %.1f m del centro (calzada de %.1f m)'):format(tostring(it.kind), d, r), 'obj' .. tostring(it.kind) .. math.floor(x) .. '_' .. math.floor(y))
          end
        end
      end
    end
  end)
  -- carreteras rotas que ha visto el mod
  pcall(function()
    for _, f in ipairs(require('earthRaid/steps').debug().found or {}) do T.issue('carretera_rota', along, tostring(f), 'rota' .. tostring(f):sub(1, 12)) end
  end)
  T.saveT = (T.saveT or 0) + 1
  if T.saveT >= 20 then T.saveT = 0 testerSave() end
end
function M.testerReport()
  if not (R and R.test) then return 'sin probador' end
  local T = R.test
  local c = {}
  for k, n in pairs(T.counts) do c[#c + 1] = k .. '=' .. n end
  table.sort(c)
  local by = {}
  for k, n in pairs(T.by or {}) do by[#by + 1] = k .. '=' .. n end
  return ('probador km %.1f | %s | peor tirón %.0f ms [%s] | %s'):format(T.km, table.concat(c, ' '), T.spikeWorst, table.concat(by, ' '), M.racerReport())
end
M._testerTick, M._testerSave = testerTick, testerSave

-- (9-dic, el usuario: «déjame conducir y pon al piloto a aprender de mí y de mis errores») mientras conduce el jugador
-- (sin piloto), se graba su pasada: cada LEARN_STEP_M metros del tramo, la velocidad, la posición respecto a la línea
-- (lado y distancia) y la marcha; y aparte sus errores con su km: recuperaciones (R), paradas, golpes (daño que sube) y
-- salidas de la calzada. Se guarda en /settings/earthRaid/aprendizaje/<rally>_<tramo>.json (se queda la mejor velocidad
-- limpia de cada punto entre pasadas). El piloto lo usará como ritmo y trazada de referencia. MARK:pilot-learn
M.LEARN, M.LEARN_STEP_M = true, 5
local Lr
local function learnFile(st) return ('/settings/earthRaid/aprendizaje/%s_%s.json'):format(tostring(st.eventId or 'evento'), tostring(st.stageId or 'tramo')) end
local function learnSave()
  if not (Lr and Lr.n > 0) then return end
  pcall(function()
    local old = jsonReadFile(Lr.file) or {}
    local pts = old.pts or {}
    for k, v in pairs(Lr.pts) do
      local o = pts[k]
      -- entre pasadas: la más rápida que no acabó en error en los 60 m siguientes
      if not o or (not v.bad and (o.bad or v.v > o.v)) then pts[k] = v end
    end
    local errs = old.errors or {}
    for _, e in ipairs(Lr.errors) do errs[#errs + 1] = e end
    while #errs > 500 do table.remove(errs, 1) end
    jsonWriteFile(Lr.file, { step = M.LEARN_STEP_M, passes = (old.passes or 0) + (Lr.counted and 0 or 1), updated = os.date('%Y-%m-%d %H:%M'), pts = pts, errors = errs }, true)
    Lr.counted = true
    Lr.errors = {}
  end)
end
local function learnErr(kind, along, text)
  Lr.errors[#Lr.errors + 1] = { kind = kind, km = math.floor(along) / 1000, text = text, t = os.date('%H:%M:%S') }
  Lr.nErr = (Lr.nErr or 0) + 1
  -- lo grabado en los 60 m anteriores no vale como referencia: llevó a un error
  for k = math.floor((along - 60) / M.LEARN_STEP_M), math.floor(along / M.LEARN_STEP_M) do
    local v = Lr.pts[tostring(k)]
    if v then v.bad = true end
  end
end
local function learnTick(dt)
  local st = stage().state()
  local veh = be:getPlayerVehicle(0)
  if not (st and veh and st.phase == 'running') then
    if Lr and Lr.n > 0 and not Lr.saved then Lr.saved = true learnSave() end
    if not st then Lr = nil end
    return
  end
  if not Lr or Lr.track ~= st.track then
    Lr = { track = st.track, file = learnFile(st), pts = {}, errors = {}, n = 0, last = -1, t = 0, slow = 0 }
  end
  Lr.saved = false
  local along = st.along or 0
  local vel = veh:getVelocity()
  local sp = math.sqrt(vel.x * vel.x + vel.y * vel.y)
  local k = math.floor(along / M.LEARN_STEP_M)
  if k ~= Lr.last then
    Lr.last = k
    local cp = veh:getPosition()
    local okL, lat = pcall(function()
      local a, g = api(), require('earthRaid/guide')
      local p = g.linePoint(a, st.track, along)
      local q = g.linePoint(a, st.track, along + 2)
      local dx, dy = q.x - p.x, q.y - p.y
      local l = math.sqrt(dx * dx + dy * dy)
      if l < 0.1 then return 0 end
      return ((cp.x - p.x) * dy - (cp.y - p.y) * dx) / l   -- + a la derecha de la línea
    end)
    Lr.pts[tostring(k)] = { v = math.floor(sp * 36) / 10, lat = okL and math.floor(lat * 10) / 10 or 0, g = Lr.gear or 0 }
    Lr.n = Lr.n + 1
  end
  -- errores
  Lr.t = Lr.t + dt
  if sp < 1 and along > 30 then Lr.slow = Lr.slow + dt else Lr.slow = 0 Lr.slowSaid = nil end
  if Lr.slow > 3 and not Lr.slowSaid then Lr.slowSaid = true learnErr('parada', along, 'parado más de 3 s') end
  local pen = tonumber(st.penalty) or 0
  if Lr.pen and pen > Lr.pen then learnErr('recuperacion', along, 'recuperó el coche (+' .. tostring(pen - Lr.pen) .. ' s)') end
  Lr.pen = pen
  if Lr.t >= 0.5 then
    Lr.t = 0
    local dmg = map.objects[veh:getId()] and map.objects[veh:getId()].damage or 0
    if Lr.dmg and dmg > Lr.dmg + 400 then learnErr('golpe', along, ('golpe a %.0f km/h (daño +%.0f)'):format(sp * 3.6, dmg - Lr.dmg)) end
    Lr.dmg = dmg
    local cp = veh:getPosition()
    local n1, _, d = map.findClosestRoad(cp)
    local m = map.getMap()
    local r = n1 and m.nodes[n1] and m.nodes[n1].radius or 3
    local off = d and d < 100 and d > r + 1.5
    if off and not Lr.off then learnErr('salida', along, ('fuera de la calzada a %.0f km/h'):format(sp * 3.6)) end
    Lr.off = off
    veh:queueLuaCommand("obj:queueGameEngineLua('local d=package.loaded[\"earthRaid/dbg\"] if d and d._lgear then d._lgear(' .. tostring(electrics.values.gearIndex or 0) .. ') end')")
    Lr.saveT = (Lr.saveT or 0) + 1
    if Lr.saveT >= 60 then Lr.saveT = 0 learnSave() end
  end
end
function M._lgear(g) if Lr then Lr.gear = g end end
function M.learnReport()
  if not Lr then return 'sin grabación' end
  return ('aprendizaje: %d puntos grabados, %d errores, archivo %s'):format(Lr.n, Lr.nErr or 0, Lr.file)
end
function M.learnSave() learnSave() return M.learnReport() end
M._learnTick = learnTick

function M._gear(g) if R then R.gearMax = math.max(R.gearMax, g or 0) end end

function M.tick(dt)
  if M.LEARN and not (R and R.on) and not (P and P.on) then pcall(M._learnTick, dt) end   -- MARK:pilot-learn
  if R and R.on then pcall(racerTick, dt) if R.test then pcall(M._testerTick, dt) end end
  if M.directTick then pcall(M.directTick, dt) end
  if M.camTick then pcall(M.camTick, dt) end
  if M.cineGuard then pcall(M.cineGuard, dt) end
  if not (P and P.on) then return end
  local st = stage().state()
  local veh = be:getPlayerVehicle(0)
  if not (st and veh) then P.on = false return end
  if st.phase ~= 'running' and st.phase ~= 'toStop' then
    if P.started then P.on, P.finished = false, true P.stageTime = st.time M.handBack() end
    return
  end
  P.started = true
  local along = st.along or 0
  if st.phase == 'toStop' then along = math.max(along, st.track.total) + (P.afterD or 0) end
  local cp = veh:getPosition()
  local vel = veh:getVelocity()
  local sp = math.sqrt(vel.x * vel.x + vel.y * vel.y)
  if st.phase == 'running' then
    P.time, P.dist = P.time + dt, P.dist + sp * dt
    if sp > P.vTop then P.vTop = sp end
  else
    P.afterD = (P.afterD or 0) + sp * dt
    if P.toEnd and sp < 0.6 then P.on, P.finished = false, true P.stageTime = st.time M.handBack() return end
  end
  -- separación de la línea planificada
  if P.pts then
    local best = 1e9
    for i = 2, #P.pts do
      local d = cp:squaredDistanceToLineSegment(P.pts[i - 1], P.pts[i])
      if d < best then best = d end
    end
    local off = math.sqrt(best)
    if st.phase == 'running' then
      if off > P.maxOff then P.maxOff = off end
      if off > M.OFF_M then
        P.offTime = P.offTime + dt
        if not P.isOff then
          P.isOff, P.offEvents = true, P.offEvents + 1
          if #P.worst < 12 then P.worst[#P.worst + 1] = { along, off } end
        elseif P.worst[#P.worst] and off > P.worst[#P.worst][2] then P.worst[#P.worst][2] = off end
      else P.isOff = false end
    end
  end
  -- (23-nov, el usuario: «si el piloto se queda atascado más de 10 s fuera de la calzada, devuélvelo al centro») atascado =
  -- casi parado o fuera de la línea más de RESCUE_S segundos seguidos en carrera: se coloca en el centro de la calzada, unos
  -- metros por delante, mirando en el sentido de marcha, y se vuelve a planificar. Cada rescate queda en el informe.
  -- (7-dic, noche, pasada en Kefalari km 0,59: el coche se quedó en punto muerto a 7400 rpm con el gas a fondo y no
  -- avanzaba; el rescate lo movía 6 m y volvía a pasar) parado más de 3 s con gas: se suelta todo, se mete primera y se
  -- vuelve a planificar 1,5 s después, como haría un piloto. Si a la tercera sigue igual, el rescate de siempre.
  -- MARK:pilot-unstick
  if P.hold then
    P.hold = P.hold - dt
    if P.hold > 0 then return end
    P.hold, P.planAt = nil, nil
  end
  if st.phase == 'running' and P.time > 4 then
    if sp < 0.8 then P.lowT = (P.lowT or 0) + dt else P.lowT, P.unsticks = 0, 0 end
    if P.lowT > 3 and (P.unsticks or 0) < 3 then
      P.lowT, P.unsticks = 0, (P.unsticks or 0) + 1
      M.aiOff()
      veh:queueLuaCommand("input.event('throttle', 0, 2) input.event('brake', 0, 2) "
        .. "local mc = controller and controller.mainController if mc and mc.setGearboxMode then pcall(mc.setGearboxMode, 'arcade') end "
        .. "if mc and mc.shiftToGearIndex then pcall(mc.shiftToGearIndex, 1) end")
      P.hold = 1.5
      P.unstuck = (P.unstuck or 0) + 1
      return
    end
  end
  if st.phase == 'running' and P.time > 8 then
    local off = P.pts and (function()
      local best = 1e9
      for i = 2, #P.pts do local d = cp:squaredDistanceToLineSegment(P.pts[i - 1], P.pts[i]) if d < best then best = d end end
      return math.sqrt(best)
    end)() or 0
    if sp < 1.0 or off > M.OFF_M then P.stuckT = (P.stuckT or 0) + dt else P.stuckT = 0 end
    if P.stuckT > M.RESCUE_S then
      P.stuckT = 0
      local ok, al = pcall(function()
        local a = api()
        local la, lo = a.toGeo(cp.x, cp.y, cp.z)
        local lx, ly = geo.toLocal(st.track, la, lo)
        local al = geo.project(st.track, lx, ly, 1, 0, #st.track.pts)
        M.go(math.min(st.track.total, al + 6), 0)
        return al
      end)
      P.rescues = P.rescues or {}
      P.rescues[#P.rescues + 1] = ok and ('%.0f'):format(al) or 'err'
      P.planAt = nil
      return
    end
  end
  pcall(function() local o = map.objects[veh:getID()] if o then P.damage = math.floor(o.damage or 0) end end)
  if not P.planAt or along > P.planAt + M.REPLAN_M then
    if not (P.toEnd and st.phase == 'toStop') then pcall(plan, st, veh, along) end
  end
end

-- ---- modo cine (rodaje) -------------------------------------------------------------------------------------------------
-- (6-dic, el usuario: «el mod de la línea verde abre su propia ventana y OBS deja de grabar», «oculta las líneas azul y
-- verde, la interfaz lo más limpia posible»). `dbg.cine(true)`:
--  · las ventanas ImGui (la de «Racing Line Assist») dejan de poder salir a una ventana propia de Windows: era lo que
--    hacía que OBS capturase esa ventanita en negro en vez del juego;
--  · fuera la línea de carrera (Racing Line descargado y el mod no lo vuelve a cargar) y la línea azul y las flechas del GPS;
--  · fuera el contador de FPS.
-- `dbg.cine(false)` lo devuelve todo como estaba. MARK:cine-mode
M.BLUR = 0.6
local C
-- (7-dic) en la pasada de Suecia se coló un trozo de línea verde: el mod Racing Line se volvió a cargar con el modo cine
-- puesto. Mientras dure el modo cine se comprueba cada segundo y se descarga otra vez. MARK:cine-guard
local guardT = 0
function M.cineGuard(dt)
  if not C then return end
  guardT = guardT + (dt or 0)
  if guardT < 1 then return end
  guardT = 0
  -- la app del propio mod lo vuelve a cargar enseguida, así que descargarlo no basta: además se le borra la línea
  local rl = rawget(_G, 'racingline')
  if rl and rl.uiAction then pcall(rl.uiAction, 'clear') end
end
function M.cine(on)
  local guide = require('earthRaid/guide')
  if on then
    if C then return 'ya estaba' end
    C = {}
    pcall(function()
      local im = ui_imgui
      local io = im.GetIO()
      local flag = im.ConfigFlags_ViewportsEnable or 1024
      C.imFlags = tonumber(io.ConfigFlags)
      io.ConfigFlags = bit.band(C.imFlags, bit.bnot(flag))
    end)
    -- (7-dic, el usuario: «añádele desenfoque de movimiento, más cinematográfico») desenfoque de movimiento del juego
    -- mientras dure el modo cine: el fondo y las ruedas se emborronan con la velocidad, el coche se queda nítido.
    -- dbg.BLUR = fuerza (0 = no tocarlo). MARK:cine-blur
    pcall(function()
      if (M.BLUR or 0) <= 0 then return end
      C.blur = { settings.getValue('PostFXMotionBlurEnabled'), settings.getValue('PostFXMotionBlurStrength'),
        settings.getValue('PostFXMotionBlurPlayerVehicle') }
      settings.setValue('PostFXMotionBlurEnabled', true)
      settings.setValue('PostFXMotionBlurStrength', M.BLUR)
      settings.setValue('PostFXMotionBlurPlayerVehicle', false)
    end)
    C.rlLoaded = extensions.isExtensionLoaded('racingline') == true
    C.rlAvail = guide.racingLineAvailable
    guide.racingLineAvailable = function() return false end
    pcall(function() extensions.unload('racingline') end)
    pcall(guide.hideNav, true)
    -- la línea azul es el GPS de BeamNG.Earth: el tramo la vuelve a pedir cada poco; mientras dure el modo cine esas
    -- peticiones no hacen nada (6-dic: de tres fotos en marcha solo una salía sin línea)
    pcall(function()
      local a = api()
      C.gps = { a.gpsSet, a.gpsSetRoute }
      a.gpsSet = function() return true end
      a.gpsSetRoute = function() return true end
      if a.gpsClear then a.gpsClear() end
      if core_groundMarkers and core_groundMarkers.setPath then
        C.gmSet = core_groundMarkers.setPath
        core_groundMarkers.setPath(nil)
        core_groundMarkers.setPath = function() end
      end
      -- y la línea que el mod entrega ya hecha al dibujante del juego (guide.inject escribe la ruta directamente)
      C.inject = guide.inject
      guide.inject = function() return true end
      local gm = core_groundMarkers
      if gm and gm.routePlanner then gm.routePlanner.path = {} if gm.sendToApp then gm.sendToApp() end end
    end)
    pcall(function()
      C.fps = core_metrics and core_metrics.currentMode
      local n = 0
      while core_metrics and core_metrics.currentMode ~= 0 and n < 8 do core_metrics.toggle() n = n + 1 end
    end)
    return 'cine on'
  end
  if not C then return 'no estaba' end
  pcall(function()
    if C.imFlags then ui_imgui.GetIO().ConfigFlags = C.imFlags end
  end)
  pcall(function()
    local a = api()
    if C.gps then a.gpsSet, a.gpsSetRoute = C.gps[1], C.gps[2] end
    if C.gmSet then core_groundMarkers.setPath = C.gmSet end
    if C.inject then guide.inject = C.inject end
  end)
  M.direct(false)
  M.cam('off')
  pcall(function()
    if not C.blur then return end
    settings.setValue('PostFXMotionBlurEnabled', C.blur[1] == true)
    if C.blur[2] ~= nil then settings.setValue('PostFXMotionBlurStrength', C.blur[2]) end
    settings.setValue('PostFXMotionBlurPlayerVehicle', C.blur[3] == true)
  end)
  if C.rlAvail then guide.racingLineAvailable = C.rlAvail end
  if C.rlLoaded then pcall(extensions.load, 'racingline') end
  pcall(guide.hideNav, false)
  pcall(function()
    local n = 0
    while core_metrics and C.fps and core_metrics.currentMode ~= C.fps and n < 8 do core_metrics.toggle() n = n + 1 end
  end)
  C = nil
  return 'cine off'
end
function M.cineOn() return C ~= nil end

-- ---- cámaras de rodaje (6-dic) ------------------------------------------------------------------------------------------
-- dbg.cam(modo, opciones): cámara libre movida cada fotograma, con suavizado tipo steadycam.
--   'chase'  detrás y baja            { back = 6.5, side = 1.6, h = 0.9, fov = 42 }
--   'side'   en paralelo al coche     { side = 5, ahead = 1.5, h = 0.8, fov = 38 }
--   'front'  por delante, mirando atrás { ahead = 9, side = 1.5, h = 0.7, fov = 35 }
--   'drone'  alta y girando despacio  { r = 16, h = 9, spin = 8 (°/s), fov = 55 }
--   'tripod' fija en la cuneta        { ahead = 45, side = 4, h = 1.0, fov = 30 }  (por delante del coche ahora mismo)
--   'off'    devuelve la cámara del coche
-- Altura del suelo por rayo (con parches de BeamNG.Earth la del terreno deja la cámara bajo tierra). MARK:rig-cam
local K
local function groundZ(x, y, zHint)
  local from = vec3(x, y, (zHint or 0) + 60)
  local d = castRayStatic(from, vec3(0, 0, -1), 200)
  if d and d > 0 and d < 200 then return from.z - d end
  return zHint or 0
end
-- ¿se ve b desde a? (rayo contra lo estático: muros, guardarraíles, taludes, edificios)
local function sees(a, b)
  local d = b - a
  local len = d:length()
  if len < 0.5 then return true end
  local hit = castRayStatic(a, d / len, len)
  return not (hit and hit > 0 and hit < len - 0.6)
end
function M.cam(mode, o)
  if mode == 'off' or not mode then
    if K then K = nil pcall(core_camera.setByName, 0, 'orbit') end
    -- (7-dic, el usuario: «cuando vayamos a hacer tomas se active el modo cine y desactive cuando termine») si el modo
    -- cine lo puso una toma, se quita al acabar; si lo puso alguien a mano, se queda. MARK:cine-auto
    if C and C.auto and not C.closing then C.closing = true M.cine(false) end
    return 'cam off'
  end
  local veh = be:getPlayerVehicle(0)
  if not veh then return 'sin coche' end
  if not C then M.cine(true) if C then C.auto = true end end
  o = o or {}
  K = { mode = mode, o = o, t = 0 }
  if mode == 'tripod' then
    local p, d = veh:getPosition(), veh:getDirectionVector()
    d.z = 0 d:normalize()
    local r = vec3(d.y, -d.x, 0)
    local st = stage().state()
    local a = api()
    local base
    if st and st.track and st.along and a then
      local tp = trackPoint(a, st.track, math.min(st.track.total, st.along + (o.ahead or 45)), p.z)
      local tq = trackPoint(a, st.track, math.min(st.track.total, st.along + (o.ahead or 45) + 4), p.z)
      if tp and tq then
        local dd = (tq - tp) dd.z = 0 dd:normalize()
        base = tp + vec3(dd.y, -dd.x, 0) * (o.side or 4)
      end
    end
    base = base or (p + d * (o.ahead or 45) + r * (o.side or 4))
    base.z = groundZ(base.x, base.y, p.z) + (o.h or 1.0)
    -- (6-dic, tarde: un trípode quedó detrás de un talud y otro disparó sin coche) el sitio tiene que ver el trazado
    -- por donde llega el coche (25 m y 8 m antes de la cámara): se prueba el lado pedido, el otro y más alto.
    -- MARK:cam-los
    if st and st.track and st.along and a then
      local ah = o.ahead or 45
      local s0 = math.min(st.track.total, st.along + ah)
      local t1 = trackPoint(a, st.track, math.max(0, s0 - 25), p.z)
      local t2 = trackPoint(a, st.track, math.max(0, s0 - 8), p.z)
      local tp = trackPoint(a, st.track, s0, p.z)
      local tq = trackPoint(a, st.track, math.min(st.track.total, s0 + 4), p.z)
      if t1 and t2 and tp and tq then
        t1.z = groundZ(t1.x, t1.y, p.z) + 0.9
        t2.z = groundZ(t2.x, t2.y, p.z) + 0.9
        local dd = (tq - tp) dd.z = 0 dd:normalize()
        local rr = vec3(dd.y, -dd.x, 0)
        local found
        for _, h in ipairs({ o.h or 1.0, 2.2, 3.8 }) do
          for _, sd in ipairs({ o.side or 4, -(o.side or 4), (o.side or 4) * 0.55, -(o.side or 4) * 0.55 }) do
            local c = tp + rr * sd
            c.z = groundZ(c.x, c.y, p.z) + h
            if sees(c, t1) and sees(c, t2) then found = c break end
          end
          if found then break end
        end
        if found then base = found else K.blind = true end
      end
    end
    K.pos = base
  end
  pcall(commands.setFreeCamera)
  return 'cam ' .. mode
end
local function camTick(dt)
  if not K then return end
  local veh = be:getPlayerVehicle(0)
  if not veh then return end
  local o = K.o
  K.t = K.t + dt
  local p, d = veh:getPosition(), veh:getDirectionVector()
  -- (6-dic, el usuario: «la imagen va dando saltos, el coche avanza y retrocede») la posición del coche llega a golpes
  -- de la física, no en cada fotograma: seguirla tal cual hacía temblar la imagen. Se sigue una posición propia que
  -- avanza con la velocidad del coche y solo se corrige poco a poco hacia la real; igual con el rumbo. MARK:cam-smooth
  local vel = veh:getVelocity()
  if K.sp and (p - K.sp):length() < 8 then
    K.sp = K.sp + vel * dt
    K.sp = K.sp + (p - K.sp) * math.min(1, dt * 5)
  else
    K.sp = vec3(p)
  end
  p = vec3(K.sp)
  d.z = 0
  if d:length() < 0.01 then return end
  d:normalize()
  if K.sd then
    K.sd = K.sd + (d - K.sd) * math.min(1, dt * 4)
    if K.sd:length() > 0.01 then K.sd:normalize() end
  else
    K.sd = vec3(d)
  end
  d = vec3(K.sd)
  local r = vec3(d.y, -d.x, 0)
  local want, look = nil, p + vec3(0, 0, 0.7)
  if K.mode == 'chase' then
    want = p - d * (o.back or 6.5) + r * (o.side or 1.6)
    want.z = math.max(groundZ(want.x, want.y, p.z) + 0.35, p.z + (o.h or 0.9))
    look = p + d * 3 + vec3(0, 0, 0.6)
  elseif K.mode == 'side' then
    want = p + r * (o.side or 5) + d * (o.ahead or 1.5)
    want.z = math.max(groundZ(want.x, want.y, p.z) + 0.35, p.z + (o.h or 0.8))
  elseif K.mode == 'front' then
    want = p + d * (o.ahead or 9) + r * (o.side or 1.5)
    want.z = math.max(groundZ(want.x, want.y, p.z) + 0.35, p.z + (o.h or 0.7))
  elseif K.mode == 'drone' then
    local ang = math.rad((o.start or 150) + (o.spin or 8) * K.t)
    local back = d * math.cos(ang) + r * math.sin(ang)
    want = p + back * (o.r or 16)
    want.z = math.max(groundZ(want.x, want.y, p.z) + 2, p.z + (o.h or 9))
  elseif K.mode == 'tripod' then
    want = K.pos
  end
  if not want then return end
  -- (6-dic, tarde: el lateral rodaba detrás de un guardarraíl) cada medio segundo se mira si la cámara ve el coche;
  -- si no, el lateral y el frontal cambian de lado y la de persecución sube
  if K.mode ~= 'tripod' and K.mode ~= 'drone' then
    K.losT = (K.losT or 0) - dt
    if K.losT <= 0 then
      K.losT = 0.5
      if not sees(want, p + vec3(0, 0, 0.9)) then
        if K.mode == 'chase' then o.h = math.min((o.h or 0.9) + 0.8, 4)
        else o.side = -(o.side or ({ side = 5, front = 1.5 })[K.mode] or 2) end
      end
    end
  end
  -- steadycam: la posición y el punto de mira siguen al objetivo con retraso (más suave cuanto menor es `stiff`)
  local kp = 1 - math.exp(-dt * (K.mode == 'tripod' and 50 or (o.stiff or 9)))
  local kl = 1 - math.exp(-dt * (o.lookStiff or 7))
  K.cur = K.cur and (K.cur + (want - K.cur) * kp) or want
  K.look = K.look and (K.look + (look - K.look) * kl) or look
  local dir = K.look - K.cur
  if dir:length() < 0.1 then return end
  local q = quatFromDir(dir:normalized(), vec3(0, 0, 1))
  local fov = o.fov or ({ chase = 42, side = 38, front = 35, drone = 55, tripod = 30 })[K.mode] or 45
  if K.mode == 'tripod' and o.zoom ~= false then
    -- zoom que acompaña: más cerrado con el coche lejos
    fov = math.max(8, math.min(fov, math.deg(2 * math.atan((o.frame or 4.5) / math.max(4, dir:length())))))
    K.fov = K.fov and (K.fov + (fov - K.fov) * kl) or fov
    fov = K.fov
  end
  pcall(core_camera.setPosRot, 0, K.cur.x, K.cur.y, K.cur.z, q.x, q.y, q.z, q.w)
  pcall(core_camera.setFOV, 0, fov)
end
M.camTick = camTick

-- realización automática (6-dic): dbg.direct(true) va cambiando de cámara sola, como en la tele; dbg.direct(false) para.
-- dbg.direct(true, { { 'chase', {…}, segundos }, … }) con una lista propia. Un trípode sin visión se salta. MARK:cam-director
M.DIRECT_SEQ = {
  { 'chase', { back = 6.5, side = 2, h = 0.8, fov = 42 }, 7 },
  { 'tripod', { ahead = 85, side = 4.5, h = 1.0, fov = 28 }, 8 },
  { 'side', { side = -7, ahead = 1.5, h = 0.7, fov = 44 }, 6 },
  { 'drone', { r = 17, h = 9, spin = 9, start = 150, fov = 55 }, 8 },
  { 'front', { ahead = 9, side = 2.4, h = 0.5, fov = 36 }, 6 },
  { 'tripod', { ahead = 95, side = -4.5, h = 1.2, fov = 26 }, 8 },
}
-- (6-dic, el usuario: «las fotos muy alejadas, apenas se ve el coche; enfoca al coche y al nombre de Earth.Raid, que es
-- lo que promocionamos») lista publicitaria: el coche llena el encuadre (60–75 % del ancho), teleobjetivo y cámara
-- baja, con los laterales y el tres cuartos donde se lee EARTH.RAID. dbg.direct(true, dbg.HERO_SEQ). MARK:cam-hero
-- (7-dic) planos de velocidad: cámara baja y cerca del suelo, gran angular en persecución y frontal, trípode pegado a
-- la calzada. Con el desenfoque de movimiento el suelo y el fondo corren. dbg.direct(true, dbg.SPEED_SEQ). MARK:cam-speed
M.SPEED_SEQ = {
  { 'chase', { back = 4.4, side = 1.3, h = 0.5, fov = 62 }, 5 },
  { 'tripod', { ahead = 55, side = 2.6, h = 0.4, fov = 28, frame = 3.2 }, 6 },
  { 'side', { side = -6.5, ahead = 0.8, h = 0.5, fov = 42 }, 5 },
  { 'front', { ahead = 5.8, side = 1.6, h = 0.42, fov = 58 }, 5 },
  { 'tripod', { ahead = 60, side = -2.8, h = 0.45, fov = 30, frame = 3.2 }, 6 },
  { 'chase', { back = 5.5, side = -2.6, h = 0.7, fov = 50 }, 5 },
  { 'drone', { r = 8, h = 3.2, spin = 16, start = 150, fov = 50 }, 6 },
}
M.HERO_SEQ = {
  { 'side', { side = -10, ahead = 0.6, h = 0.75, fov = 32 }, 6 },          -- lateral con el rótulo
  { 'front', { ahead = 7.5, side = 3.6, h = 0.55, fov = 34 }, 6 },         -- tres cuartos delantero
  { 'chase', { back = 5.2, side = 3.2, h = 0.85, fov = 36 }, 6 },          -- tres cuartos trasero
  { 'tripod', { ahead = 70, side = 4.5, h = 0.8, fov = 22, frame = 3.0 }, 8 }, -- teleobjetivo desde la cuneta
  { 'side', { side = 10, ahead = 0.6, h = 0.75, fov = 32 }, 6 },           -- el otro lateral
  { 'drone', { r = 9, h = 4.2, spin = 12, start = 120, fov = 46 }, 7 },    -- dron cercano
}
local D
function M.direct(on, seq)
  if not on then
    local was = D ~= nil
    D = nil
    if was and K then M.cam('off') end   -- MARK:cine-auto (al parar el director se acaba la toma)
    return 'director off'
  end
  D = { i = 0, t = 0, seq = seq or M.DIRECT_SEQ }
  return 'director on'
end
function M.directing() return D and D.name or nil end
local function directTick(dt)
  if not D then return end
  D.t = D.t - dt
  if D.t > 0 and not (K and K.blind) then return end
  for _ = 1, #D.seq do
    D.i = D.i % #D.seq + 1
    local sh = D.seq[D.i]
    local o = {}
    for k, v in pairs(sh[2] or {}) do o[k] = v end
    M.cam(sh[1], o)
    D.t, D.name = sh[3] or 7, sh[1]
    if not (K and K.blind) then break end
  end
end
M.directTick = directTick

-- MARK:perf-watch: la tabla del vigilante de rendimiento (las peores funciones del mod en este tramo)
function M.perf(n) local ok, pf = pcall(require, 'earthRaid/perf') return ok and pf.text(n) or 'sin vigilante' end

return M
