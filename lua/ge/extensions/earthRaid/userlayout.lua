-- Earth.Raid: montaje marcado a mano por el usuario en un tramo (campo `layout` del tramo en el paquete).
-- (3-dic, Córdoba SS1, el usuario en capturas): vallas publicitarias por las aceras, paredes de neumáticos con flechas,
-- maceteros (anillo de neumáticos) en las rotondas de la avenida, y el salto con rampa, arco FINISH y confeti.
--   layout = {
--     fences    = { { pts = { {lat,lon}, ... } }, ... },                 -- vallas a lo largo de la polilínea, publicidad al tramo
--     tirewalls = { { a = {lat,lon}, b = {lat,lon}, arrive = {lat,lon}, arrow = 'L'|'R' }, ... }, -- lona hacia quien llega desde `arrive`
--     pots      = { { pos = {lat,lon}, r = 3, n = 12 }, ... },           -- anillo de pilas de neumáticos
--     jump      = { pos = {lat,lon}, toward = {lat,lon}, arch = true, confetti = true },
--     walls     = { { pos = {lat,lon}, dir = {dx,dy}, arrow = 'L'|'R' }, ... },   -- pared de neumáticos tal cual la puso el usuario
--     vehicles  = { { model, config, pos = {lat,lon}, dz, q = {x,y,z,w} }, ... }, -- objetos con física del juego (cinta, bidón,
--                                                                                -- flechas): se crean con el coche a < 230 m
--   }
-- (8-dic, Montecarlo SS15 km 11,7, el usuario montó el cruce a mano en F11 y pidió que se quede así y sirva de ejemplo)
-- MARK:user-layout
local M = {}
local TAG = 'earthRaid_layout'

local props = require('earthRaid/props')

local function api() return rawget(_G, 'beamngEarth_api') end
local function toGame(ll) local a = api() if not (a and ll) then return nil end return a.toGame(ll[1], ll[2]) end
local function toGeo(x, y) local a = api() return a.toGeo(x, y) end

M.FENCE_PITCH_M = 2.75
M.FENCE_KINDS = { 'fenceNgrc', 'fenceBlastr', 'fenceRotopad', 'fenceApm', 'fenceApmSpecial' }
M.TIREWALL_LEN_M = 5.2
M.ARCH_SHAPE = '/levels/Utah/art/shapes/race/race_rally_gate_finish.dae'
-- (3-dic, el usuario: «el salto es demasiado grande y te estampas contra el cartel») un lomo suave como el del vídeo de la
-- superespecial: dos rampas bajas (0,58 m, unos 8 m de largo) espalda con espalda y el arco justo encima de la cresta
M.RAMP_MODEL, M.RAMP_CONFIG = 'metal_ramp', 'vehicles/metal_ramp/er_kicker.pc'
M.CONFETTI_S = 4
M.POT_SCALE_XY, M.POT_SCALE_Z = 10, 3.5        -- la maceta mide 0,6 x 0,5 m
M.POT_TREE_SCALE, M.POT_TREE_DZ = 0.9, 1.45
M.POT_RING_M = 4.0                             -- el anillo de neumáticos, alrededor de la maceta

local S = nil   -- { ramp = vid, arch = obj, archX, archY, fx = obj, fxT, fired }

-- puntos del tramo en coordenadas del juego, para orientar la publicidad de las vallas hacia él
local function trackPts(t)
  local geo = require('earthRaid/geo')
  local a = api()
  local out = {}
  for al = 0, t.total, 4 do
    local x, y = geo.at(t, al)
    local la, lo = geo.toGeo(t, x, y)
    local gx, gy = a.toGame(la, lo)
    if gx then out[#out + 1] = { gx, gy } end
  end
  return out
end
local function nearest(P, x, y)
  local best, bx, by = math.huge, nil, nil
  for _, p in ipairs(P) do
    local d = (p[1] - x) ^ 2 + (p[2] - y) ^ 2
    if d < best then best, bx, by = d, p[1], p[2] end
  end
  return bx, by
end

-- una valla del usuario: fija (ni el repaso de la calzada ni el guardián del borde la quitan: cierra calles a propósito)
local mine = {}
local potXY = {}   -- centros de los maceteros (coordenadas del juego)
local function addFence(n, la, lo, ux, uy, yaw)
  local it = props.add(M.FENCE_KINDS[n % #M.FENCE_KINDS + 1], la, lo, ux, uy, yaw, { row = true, noPush = true, chord = true })
  if it then it.userFixed, it.roadOk, it.edgeOk, it.userLayout = true, true, true, true mine[#mine + 1] = it end
end

local function fences(list, P, t)
  local n = 0
  local geo = require('earthRaid/geo')
  local dressing = require('earthRaid/dressing')
  for _, f in ipairs(list or {}) do
    if f.from and f.to and f.side then
      -- (3-dic, el usuario: «vallas mal orientadas, no alineadas») por el tramo: siguen la curva del bordillo, a la
      -- anchura de la calle más 0,9 m, con la publicidad hacia la calzada. MARK:fence-track
      local sg = (f.side == 'R') and 1 or -1
      for al = math.min(f.from, f.to), math.max(f.from, f.to), M.FENCE_PITCH_M do
        local x, y = geo.at(t, al)
        local dx, dy = geo.dirAt(t, al)
        local okH, hw = pcall(dressing.hwAt, t, al)
        local off = (f.off or ((okH and hw or 3.5) + 0.9)) * sg
        local la, lo = geo.toGeo(t, x + dy * off, y - dx * off)
        local a = api()
        local gx, gy = a.toGame(la, lo)
        local g2x, g2y = a.toGame(geo.toGeo(t, x + dy * off + dx, y - dx * off + dy))
        local ux, uy = g2x - gx, g2y - gy
        local L = math.sqrt(ux * ux + uy * uy)
        if L > 0 then addFence(n, la, lo, ux / L, uy / L, sg > 0 and 0 or 180) n = n + 1 end
      end
    else
      local G = {}
      for _, ll in ipairs(f.pts or {}) do local x, y = toGame(ll) if x then G[#G + 1] = { x, y } end end
      local carry = M.FENCE_PITCH_M / 2
      for i = 1, #G - 1 do
        local ax, ay, bx, by = G[i][1], G[i][2], G[i + 1][1], G[i + 1][2]
        local L = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
        if L > 0.1 then
          local ux, uy = (bx - ax) / L, (by - ay) / L
          local s = carry
          while s <= L do
            local x, y = ax + ux * s, ay + uy * s
            local px, py = nearest(P, x, y)
            -- el tramo a la izquierda de la pieza: la valla queda a la derecha de quien va en +u → giro 0 (como fenceRow)
            local left = px and (ux * (py - y) - uy * (px - x)) > 0
            local la, lo = toGeo(x, y)
            addFence(n, la, lo, ux, uy, left and 0 or 180)
            n = n + 1
            s = s + M.FENCE_PITCH_M
          end
          carry = s - L
        end
      end
    end
  end
  return n
end

-- (3-dic, el usuario: «en la salida se amontonan demasiados objetos; solo los necesarios») cuando la salida ya está montada,
-- fuera las vallas del usuario que pisan un cartel, el semáforo, un sensor... o que doblan una valla del propio montaje
M.DEDUPE_OBJ_M, M.DEDUPE_FENCE_M = 1.6, 2.0
M.POT_CLEAR_M = 16
M.POT_CLEAR_KINDS = { plasticBarrier = true, plasticBarrierW = true, meshBarricade = true, hayBale = true, hayBale2 = true, cone = true, coneS = true, coneY = true, barrel = true }
function M.dedupe()
  local others = {}
  for _, it in ipairs(props.all()) do
    if it.obj and not it.hidden and not it.userLayout and it.lat and it.kind ~= 'line' then others[#others + 1] = it end
  end
  local n = 0
  for _, f in ipairs(mine) do
    if f.obj and not f.hidden then
      local k = math.cos(math.rad(f.lat)) * 111195
      for _, o in ipairs(others) do
        local d = math.sqrt(((o.lat - f.lat) * 111195) ^ 2 + ((o.lon - f.lon) * k) ^ 2)
        local lim = (o.kind or ''):find('^fence') and M.DEDUPE_FENCE_M or M.DEDUPE_OBJ_M
        if d < lim then props.hide(f) n = n + 1 break end
      end
    end
  end
  if n > 0 then log('I', TAG, ('user layout: %d fences removed (on top of other objects)'):format(n)) end
  -- (3-dic, pasada de prueba: daños en las vueltas a los maceteros) las barreras de curva que el montaje pone por fuera de
  -- las horquillas caían a 2 m del eje dentro de la vuelta: alrededor de un macetero sobran (la vuelta usa toda la calle)
  local a, m = api(), 0
  for _, o in ipairs(others) do
    if not o.hidden and M.POT_CLEAR_KINDS[o.kind] then
      local x, y = a.toGame(o.lat, o.lon)
      for _, p in ipairs(potXY) do
        if x and (x - p[1]) ^ 2 + (y - p[2]) ^ 2 < M.POT_CLEAR_M ^ 2 then props.hide(o) m = m + 1 break end
      end
    end
  end
  if m > 0 then log('I', TAG, ('user layout: %d barriers removed around the pots'):format(m)) end
  return n
end

local function tirewalls(list)
  local n = 0
  for _, w in ipairs(list or {}) do
    local ax, ay = toGame(w.a)
    local bx, by = toGame(w.b)
    local cx, cy = toGame(w.arrive)
    if ax and bx then
      local L = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
      local qx, qy = (bx - ax) / L, (by - ay) / L
      -- sentido de llegada: perpendicular a la pared, desde el lado de `arrive`
      local ux, uy = qy, -qx
      local mx, my = (ax + bx) / 2, (ay + by) / 2
      if cx and ((cx - mx) * ux + (cy - my) * uy) > 0 then ux, uy = -ux, -uy end
      local k = w.pieces or 1   -- (3-dic, el usuario: «con 1 es suficiente») una pared, centrada
      local step = L / k
      for i = 0, k - 1 do
        local s = step * (i + 0.5)
        local la, lo = toGeo(ax + qx * s, ay + qy * s)
        local it = props.add(w.arrow == 'R' and 'tireArrowsR' or 'tireArrowsL', la, lo, ux, uy, 0)
        if it then it.roadOk = true it.closure = true end
        n = n + 1
      end
    end
  end
  return n
end

-- pared de neumáticos exacta: `face` es hacia dónde mira la lona (hacia quien llega). MARK:user-walls
local function walls(list)
  local n = 0
  for _, w in ipairs(list or {}) do
    -- `dir`: el eje Y del objeto tal cual quedó colocado (lo que props usa para girarlo); `face` (antiguo) = hacia la lona
    local d = w.dir or (w.face and { -w.face[1], -w.face[2] })
    if w.pos and d then
      local it = props.add(w.arrow == 'L' and 'tireArrowsL' or 'tireArrowsR', w.pos[1], w.pos[2], d[1], d[2], 0)
      if it then it.roadOk, it.closure, it.userFixed, it.edgeOk, it.userLayout = true, true, true, true, true end
      n = n + 1
    end
  end
  return n
end

-- (9-dic, Montecarlo SS15 km 17,0: el usuario colocó a mano el cordón de 22 barreras por el borde de la caída de la
-- horquilla y movió un panel) objetos fijos cualesquiera tal cual los dejó el usuario: `props = {{kind, pos, dir}}`,
-- con `dir` = eje Y del objeto. Lo automático no pone nada igual a menos de USER_SAME_M, ni barreras a menos de
-- USER_BARRIER_M de un cordón del usuario. MARK:user-props
M.USER_SAME_M, M.USER_BARRIER_M = 12, 45
local userProps = {}
local function isBarrier(kind) return kind == 'plasticBarrier' or kind == 'plasticBarrierW' or kind == 'meshBarricade' end
function M.near(lat, lon, r, barrier, kind)
  local k = math.cos(math.rad(lat)) * 111195
  for _, u in ipairs(userProps) do
    if (barrier and u.barrier) or (kind and u.kind == kind) then
      local dx, dy = (u.lon - lon) * k, (u.lat - lat) * 111195
      if dx * dx + dy * dy < r * r then return true end
    end
  end
  return false
end
local removedSpots = {}
props.userGuard = function(kind, lat, lon)
  -- lo que el usuario quitó o movió de su sitio no se vuelve a poner allí (MARK:user-capture)
  if #removedSpots > 0 then
    local k = math.cos(math.rad(lat)) * 111195
    for _, r in ipairs(removedSpots) do
      if r.kind == kind then
        local dx, dy = (r.lon - lon) * k, (r.lat - lat) * 111195
        if dx * dx + dy * dy < M.REMOVED_M * M.REMOVED_M then return true end
      end
    end
  end
  if #userProps == 0 then return false end
  -- una ambulancia del usuario cerca: la automática no se pone
  if kind == 'ambulance' then return M.near(lat, lon, 200, false, 'ambulance') end
  if isBarrier(kind) then return M.near(lat, lon, M.USER_BARRIER_M, true) end
  return M.near(lat, lon, M.USER_SAME_M, false, kind)
end
local function fixedProps(list, removed)
  local n = 0
  for _, w in ipairs(list or {}) do
    local gone = false
    for _, r in ipairs(removed or {}) do
      if r.kind == w.kind and r.pos and math.abs(r.pos[1] - w.pos[1]) < 4e-6 and math.abs(r.pos[2] - w.pos[2]) < 5e-6 then gone = true break end
    end
    if w.kind and w.pos and w.dir and not gone then
      -- (11-dic, TSN SS5: la meta que el usuario dejó a mano) `yaw` (las barreras van a 90, su largo es el eje X) y `scale`
      local it = props.add(w.kind, w.pos[1], w.pos[2], w.dir[1], w.dir[2], tonumber(w.yaw) or 0, { user = true, scale = tonumber(w.scale) })
      if it then
        it.roadOk, it.closure, it.userFixed, it.edgeOk, it.userLayout = true, true, true, true, true
        userProps[#userProps + 1] = { kind = w.kind, lat = w.pos[1], lon = w.pos[2], barrier = isBarrier(w.kind) }
        n = n + 1
      end
    end
  end
  return n
end
-- objetos con física del juego tal cual los dejó el usuario (vehículos de cinta, bidón, flechas...). MARK:user-vehicles
M.VEH_NEAR_M = 450
local function groundZ(x, y, zHint)
  local top = (zHint or 0) + 60
  local h = Engine.castRay(vec3(x, y, top), vec3(x, y, top - 400), true, false)
  if h and h.pt then return h.pt.z end
  local tz = core_terrain and core_terrain.getTerrainHeight(vec3(x, y, 0))
  return tz
end
-- (9-dic, el usuario: «las flechas indicadoras con físicas las vamos a obviar si son problemáticas y no cargan») los
-- objetos con física del montaje del usuario que no tienen equivalente fijo no se crean: cada uno era un tirón de
-- 200-900 ms y no siempre llegaban a verse. MARK:user-vehicles-off
M.PHYSICS_OBJECTS = false
local function vehTick()
  if not M.PHYSICS_OBJECTS then return end
  if not (S and S.V) then return end
  local pv = getPlayerVehicle and getPlayerVehicle(0)
  local pp = pv and pv:getPosition()
  if not pp then return end
  for _, d in ipairs(S.V) do
    local x, y = toGame(d.pos)
    if x then
      local d2 = (x - pp.x) ^ 2 + (y - pp.y) ^ 2
      if not d.id and d2 < M.VEH_NEAR_M ^ 2 then
        local z = groundZ(x, y, pp.z)
        if z then
          pcall(function()
            -- (8-dic, flechas del km 11,7 al revés) al crear un vehículo con el giro leído de getRotation() sale girado
            -- 180°: se compensa. MARK:user-vehicles-yaw
            local q = d.q or { 0, 0, 0, 1 }
            local v = core_vehicles.spawnNewVehicle(d.model, { config = d.config, pos = vec3(x, y, z + (d.dz or 0.05)),
              rot = quat(q[1], q[2], q[3], q[4]) * quatFromEuler(0, 0, math.pi), autoEnterVehicle = false, cling = true })
            if v then d.id = v:getID() pcall(function() v.playerUsable = false end) end
          end)
          return   -- de uno en uno: el siguiente, en la pasada siguiente
        end
      elseif d.id and d2 > (M.VEH_NEAR_M + 60) ^ 2 then
        pcall(function() local v = be:getObjectByID(d.id) if v then v:delete() end end)
        d.id = nil
      end
    end
  end
end

local function pots(list)
  local n = 0
  for _, p in ipairs(list or {}) do
    local x, y = toGame(p.pos)
    if x then
      local r, k = math.max(p.r or 0, M.POT_RING_M), p.n or 0   -- (3-dic) sin anillo de neumáticos salvo que se pida
      for i = 0, k - 1 do
        local a = 2 * math.pi * i / k
        local la, lo = toGeo(x + r * math.cos(a), y + r * math.sin(a))
        local it = props.add('tireStack', la, lo, 0, 1, math.deg(a))
        if it then it.roadOk = true end
        n = n + 1
      end
      -- en el centro, el macetero gigante (maceta redonda de Italia, ~6 m y ~1,75 m de alto) con un olivo encima. MARK:giant-pot
      potXY[#potXY + 1] = { x, y }
      local la, lo = toGeo(x, y)
      local it = props.add('potPlant', la, lo, 0, 1, 0, { scaleXY = M.POT_SCALE_XY, scaleZ = M.POT_SCALE_Z })
      if it then it.roadOk = true end
      local it2 = props.add('potTree', la, lo, 0, 1, 0, { scale = M.POT_TREE_SCALE, dz = M.POT_TREE_DZ })
      if it2 then it2.roadOk = true end
    end
  end
  return n
end

local function spawnJump()
  local J = S and S.J
  if not J then return end
  local x, y, ux, uy = J.x, J.y, J.ux, J.uy
  local z = props.trueGround(x, y)
  if not z then return end
  J.done = true
  -- las rampas: el vehículo del juego (objeto con física). La de subida mira a la marcha y la de bajada al revés. Al
  -- crearlas el juego las aparta si se solapan y su origen no está centrado (medido: 0,8 m de lado), así que se crean
  -- separadas y luego se cuadran por su caja: centradas en el eje del salto y con los extremos altos juntos en la
  -- cresta, sin hueco (3-dic, el usuario: «alinear las plataformas y el cartel, y juntarlas, como en el rally real»).
  -- (3-dic, pasada de prueba: creadas con el jugador en el TC, sin el suelo cargado, caían al vacío) se crean al
  -- acercarse, con el suelo ya cargado. MARK:jump-hump
  S.ramps = {}
  local rots = {}
  for i, sgn in ipairs({ 1, -1 }) do
    pcall(function()
      local dx, dy = ux * sgn, uy * sgn
      -- medido: un vehículo con giro z = psi mira a (-sin psi, -cos psi); con el signo de los TSStatic quedaba torcido 9° (MARK:ramp-yaw)
      local rot = quatFromEuler(0, 0, math.atan2(-dx, -dy))
      local px, py = x + ux * (i == 1 and -25 or 25), y + uy * (i == 1 and -25 or 25)
      local v = core_vehicles.spawnNewVehicle(M.RAMP_MODEL, { config = M.RAMP_CONFIG, pos = vec3(px, py, z + 0.05), rot = rot,
        autoEnterVehicle = false, cling = true })
      if v then S.ramps[i] = v:getID() rots[i] = rot end
    end)
  end
  -- se cuadran por el centro de su caja actual (el origen no está centrado y la caja de aparición se queda en el sitio
  -- donde nació): cada pasada lleva ese centro al sitio pedido, así que repetirla no lo mueve más
  local function square()
    for i, sgn in ipairs({ 1, -1 }) do
      local v = S and S.ramps and S.ramps[i] and be:getObjectByID(S.ramps[i])
      if v then
        local wb, p, hl = v:getWorldBox(), v:getPosition(), v:getSpawnWorldOOBB():getHalfExtents().y
        local c = wb:getCenter()
        -- centro deseado: la de subida mira a la marcha y su cuerpo va hacia atrás, medio largo antes de la cresta; la de
        -- bajada, medio largo después
        local wx, wy = x - ux * sgn * hl, y - uy * sgn * hl
        local q = rots[i]
        v:setPositionRotation(p.x + wx - c.x, p.y + wy - c.y, z + 0.05, q.x, q.y, q.z, q.w)
      end
    end
  end
  pcall(square)
  pcall(function() core_jobsystem.create(function(job) job.sleep(0.6) pcall(square) job.sleep(0.6) pcall(square) end, 1) end)
  if J.arch ~= false then
    pcall(function()
      local o = createObject('TSStatic')
      o:setField('shapeName', 0, M.ARCH_SHAPE)
      o:setField('collisionType', 0, 'Collision Mesh')
      o.canSave = false
      o:setPosition(vec3(x, y, z))   -- el arco, sobre la cresta
      local rq = quatFromEuler(0, 0, -math.atan2(ux, uy) + math.rad(J.archYaw or 0))
      o:setField('rotation', 0, ('%f %f %f %f'):format(rq.x, rq.y, rq.z, rq.w))
      o:registerObject('earthRaid_jumpArch_' .. os.time())
      if scenetree.MissionGroup then scenetree.MissionGroup:addObject(o) end
      S.arch, S.archX, S.archY, S.archZ = o, x, y, z
    end)
  end
  log('I', TAG, ('jump built at %.0f, %.0f, %.1f'):format(x, y, z))
end

local function jump(j)
  if not j then return end
  local x, y = toGame(j.pos)
  local tx, ty = toGame(j.toward)
  if not (x and tx) then return end
  local L = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
  S = S or {}
  S.J = { x = x, y = y, ux = (tx - x) / L, uy = (ty - y) / L, arch = j.arch, archYaw = j.archYaw }
  S.confetti = j.confetti ~= false
  S.jT = 0
end

M.jump = jump
M.pots = pots

-- (12-dic, el usuario: «he modificado las vallas como quiero que queden», «he movido la ambulancia a una calle donde no
-- molesta», «he quitado vallas naranjas donde no son necesarias»; al acabar el tramo se perdía todo). Al cerrar un tramo,
-- lo que el usuario movió o quitó en el editor se guarda en settings/earthRaid/userlayout/<evento>/<tramo>.json y la
-- próxima vez se monta así: lo movido como objeto fijo en su sitio nuevo, y lo quitado (y el sitio de antes de lo movido)
-- no se vuelve a poner. Se suma al `layout` del paquete. MARK:user-capture
M.REMOVED_M = 1.5
M.CAPTURE_MOVE_M, M.CAPTURE_TURN_DEG = 0.6, 12
M.CAPTURE_SKIP = { line = true, warm = true, lamp = true }
local function capFile(ev, stg) return ('/settings/earthRaid/userlayout/%s/%s.json'):format(ev, stg) end
local function rotDir(dx, dy, yaw)
  local r = math.rad(yaw or 0)
  local c, s2 = math.cos(r), math.sin(r)
  return dx * c + dy * s2, -dx * s2 + dy * c
end
local function r7(v) return tonumber(('%.7f'):format(v)) end
local function r3(v) return tonumber(('%.3f'):format(v)) end
function M.capture()
  local st = package.loaded['earthRaid/stage']
  local L = st and st.last
  local a = api()
  if not (L and L.eventId and L.stageId and a) then return 0 end
  local phys = package.loaded['earthRaid/phys']
  local moved, removed, checked = {}, {}, 0
  for _, it in ipairs(props.all()) do
    if it.lat and it.obj and not it.dead and not it.capturedGone and not M.CAPTURE_SKIP[it.kind] and not tostring(it.kind):find('^snd') then
      local nm
      pcall(function() nm = it.obj:getName() end)
      local ob = nm and scenetree.findObject(nm)
      local live = phys and phys.liveOf and phys.liveOf(it)
      local veh = live and live.vid and be:getObjectByID(live.vid)
      checked = checked + 1
      if not ob and not veh then
        removed[#removed + 1] = { kind = it.kind, pos = { r7(it.lat), r7(it.lon) } }
        it.capturedGone = true   -- (se guarda una vez: al cerrar el editor y al cerrar el tramo)
      else
        local p, yx, yy
        if veh and it.kind == 'ambulance' then
          p = veh:getPosition()
          local fwd = veh:getDirectionVector()
          yx, yy = -fwd.x, -fwd.y      -- un vehículo mira a -Y
        else
          p = ob:getPosition()
          local c1 = ob:getTransform():getColumn(1)
          yx, yy = c1.x, c1.y
        end
        local x0, y0 = it.px, it.py
        if not x0 then x0, y0 = a.toGame(it.lat, it.lon, 0) end
        local ex, ey = rotDir(it.dx or 0, it.dy or 1, it.yaw or 180)
        -- (12-dic) el giro real con el que se colocó (las barreras inclinadas a la pendiente no tienen su Y donde dice
        -- rotDir: salían 280 barreras «movidas» sin que el usuario las tocara)
        if it.capYx then ex, ey = it.capYx, it.capYy
        elseif it.c1x then ex, ey = it.c1x, it.c1y
        elseif false then
          local qx, qy, qz, qw = it.qx, it.qy, it.qz, it.qw
          local tx, ty, tz = 2 * (qy * 0 - qz * 1), 2 * (qz * 0 - qx * 0), 2 * (qx * 1 - qy * 0)
          ex = 0 + qw * tx + (qy * tz - qz * ty)
          ey = 1 + qw * ty + (qz * tx - qx * tz)
        end
        local d = math.sqrt((p.x - x0) ^ 2 + (p.y - y0) ^ 2)
        local ln = math.sqrt(yx * yx + yy * yy)
        local turn = 0
        if ln > 1e-6 then
          local el = math.sqrt(ex * ex + ey * ey)
          if el > 1e-6 then turn = math.deg(math.acos(math.max(-1, math.min(1, (yx * ex + yy * ey) / (ln * el))))) end
        end
        if d > M.CAPTURE_MOVE_M or turn > M.CAPTURE_TURN_DEG then
          local la, lo = a.toGeo(p.x, p.y, p.z)
          local yaw = tonumber(it.yaw) or 0
          if it.kind:find('^plasticBarrier') then yaw = 90 elseif yaw ~= 90 then yaw = 0 end
          local dx, dy = rotDir(yx / ln, yy / ln, -yaw)
          local w = { kind = it.kind, pos = { r7(la), r7(lo) }, dir = { r3(dx), r3(dy) } }
          if yaw ~= 0 then w.yaw = yaw end
          local sc = ob and ob:getScale()
          if sc and math.abs(sc.x - 1) > 0.05 then w.scale = r3(sc.x) end
          moved[#moved + 1] = w
          removed[#removed + 1] = { kind = it.kind, pos = { r7(it.lat), r7(it.lon) } }
          -- desde ahora su sitio es el nuevo (una segunda captura no lo duplica)
          it.lat, it.lon, it.px, it.py, it.dx, it.dy, it.yaw = la, lo, p.x, p.y, dx, dy, yaw
          it.capYx, it.capYy = yx, yy
        end
      end
    end
  end
  if #moved == 0 and #removed == 0 then return 0 end
  -- (12-dic) válvula: si casi todo sale «movido», es un fallo de la comparación, no del usuario (se vio con todo el
  -- tramo «movido»): no se guarda nada
  if #moved > 20 and #moved > 0.4 * math.max(1, checked) then
    log('W', TAG, ('user edits NOT saved: %d of %d objects look moved (comparison fault)'):format(#moved, checked))
    return 0
  end
  -- (15-dic, Montecarlo SS15: 534 objetos «quitados» de una vez —el tramo entero— y al reiniciar no había ni salida) lo
  -- mismo con lo quitado: si faltan muchos de golpe es que la escena ya estaba desmontada, no que el usuario los borrara
  if #removed - #moved > 25 then
    log('W', TAG, ('user edits NOT saved: %d of %d objects look removed (scene torn down)'):format(#removed - #moved, checked))
    return 0
  end
  local f = capFile(L.eventId, L.stageId)
  local old = jsonReadFile(f) or {}
  local out = { props = old.props or {}, removed = old.removed or {} }
  -- lo que se vuelve a mover deja su entrada de antes
  for _, r in ipairs(removed) do
    for i = #out.props, 1, -1 do
      local w = out.props[i]
      if w.kind == r.kind and math.abs(w.pos[1] - r.pos[1]) < 4e-6 and math.abs(w.pos[2] - r.pos[2]) < 5e-6 then table.remove(out.props, i) end
    end
  end
  for _, w in ipairs(moved) do out.props[#out.props + 1] = w end
  for _, r in ipairs(removed) do out.removed[#out.removed + 1] = r end
  jsonWriteFile(f, out, true)
  log('I', TAG, ('user edits saved: %d moved, %d removed -> %s'):format(#moved, #removed, f))
  M.lastCapture = { moved = #moved, removed = #removed, file = f }
  return #moved + #removed
end

function M.build(t, st, ev, stg)
  M.clear()
  local L0 = st and st.layout
  -- el montaje del paquete + lo que el usuario cambió en el editor (settings)
  local cap = ev and stg and jsonReadFile(capFile(ev, stg))
  if not cap and not ev then
    local stg = package.loaded['earthRaid/stage']
    local last = stg and stg.last
    if last and last.eventId and last.stageId then cap = jsonReadFile(capFile(last.eventId, last.stageId)) end
  end
  local L = L0
  if type(cap) == 'table' then
    L = {}
    for k, v in pairs(type(L0) == 'table' and L0 or {}) do L[k] = v end
    local P2 = {}
    for _, w in ipairs(L.props or {}) do P2[#P2 + 1] = w end
    for _, w in ipairs(cap.props or {}) do P2[#P2 + 1] = w end
    local R2 = {}
    for _, r in ipairs(L.removed or {}) do R2[#R2 + 1] = r end
    for _, r in ipairs(cap.removed or {}) do R2[#R2 + 1] = r end
    L.props, L.removed = P2, R2
  end
  removedSpots = {}
  for _, r in ipairs(type(L) == 'table' and L.removed or {}) do
    if r.pos then removedSpots[#removedSpots + 1] = { kind = r.kind, lat = r.pos[1], lon = r.pos[2] } end
  end
  if type(L) ~= 'table' then return end
  S = {}
  local P = trackPts(t)
  mine, potXY = {}, {}
  local nf = fences(L.fences, P, t)
  local nt = tirewalls(L.tirewalls)
  local np = pots(L.pots)
  local nw = walls(L.walls)
  local nx = fixedProps(L.props, L.removed)
  S.rails = L.clearRails
  log('I', TAG, ('user layout: %d fixed props'):format(nx))
  -- (9-dic, el usuario: tirones serios y «en el cruce no han aparecido los objetos»; medido: 24 tirones por minuto y
  -- hasta 615 ms al llegar al cruce del km 11,7, uno por cada vehículo con física creado a 230 m) las cintas, mallas y
  -- bidones del montaje del usuario se ponen como objetos fijos del juego (los mismos del resto del tramo), creados al
  -- empezar; solo lo que no tiene equivalente fijo (las flechas grandes) sigue siendo un vehículo, creado de lejos y de
  -- uno en uno. MARK:user-vehicles-static
  S.V = {}
  local nStatic = 0
  for _, d in ipairs(L.vehicles or {}) do
    local cfg = tostring(d.config or '')
    local kind = (d.model == 'trafficbarrel' and 'barrel') or (cfg:find('roadclosed_6m') and 'tape6') or (cfg:find('roadclosed_10m') and 'tape10') or (cfg:find('roadclosed') and 'tape')
      or (cfg:find('safetymesh') and 'meshBarricade') or nil
    local q = d.q or { 0, 0, 0, 1 }
    local ax = quat(q[1], q[2], q[3], q[4]) * vec3(1, 0, 0)   -- el largo de la cinta es el eje X del vehículo; el del objeto fijo, su eje Y
    if kind and d.pos then
      local it = props.add(kind, d.pos[1], d.pos[2], ax.x, ax.y, 0)
      if it then it.roadOk, it.closure, it.userFixed, it.edgeOk, it.userLayout = true, true, true, true, true end
      nStatic = nStatic + 1
    else
      S.V[#S.V + 1] = { model = d.model, config = d.config, pos = d.pos, dz = d.dz, q = d.q }
    end
  end
  log('I', TAG, ('user layout: %d walls, %d physics objects'):format(nw, #S.V))
  jump(L.jump)
  log('I', TAG, ('user layout: %d fences, %d tire walls, %d tire stacks, jump %s'):format(nf, nt, np, tostring(L.jump ~= nil)))
end

-- confeti al pasar el coche bajo el arco
M.JUMP_BUILD_M = 260
-- (9-dic, SS15 km 17,0, el usuario: «los quitamiedos mal colocados, si podemos quitarlos sería genial»; contados: 34
-- piezas de Earth a menos de 35 m, sueltas por la explanada y con huecos) `clearRails = {{center, r}}`: los quitamiedos
-- de BeamNG.Earth dentro del círculo se quitan (Earth los carga tarde: se repasa cada 3 s con el jugador a menos de
-- 350 m) y vuelven al limpiar el tramo. MARK:user-clear-rails
local railsT = 0
local function railsTick(dt)
  railsT = railsT + (dt or 0)
  if railsT < 3 or not (S and S.rails) then return end
  railsT = 0
  local pv = getPlayerVehicle and getPlayerVehicle(0)
  local pp = pv and pv:getPosition()
  local pg = package.loaded['earthRaid/pathgen']
  if not (pp and pg and pg.removeNamed) then return end
  for _, c in ipairs(S.rails) do
    local x, y = toGame(c.center)
    if x and (x - pp.x) ^ 2 + (y - pp.y) ^ 2 < 350 ^ 2 then
      local z = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0)) or pp.z
      local ok, n = pcall(pg.removeNamed, x, y, z, c.r or 10, 'guardrail')
      if ok then M.railsRemoved = (M.railsRemoved or 0) + (n or 0) end
    end
  end
end
function M.update(dt)
  railsTick(dt)
  -- el montaje del tramo se hace por delante del coche: el repaso (dedupe) se repite cada pocos segundos
  if S then
    S.dT = (S.dT or 0) + (dt or 0)
    if S.dT >= 4 then S.dT = 0 pcall(M.dedupe) end
  end
  -- el salto se monta al acercarse el jugador (con el suelo cargado)
  if S and S.J and not S.J.done then
    S.jT = (S.jT or 0) + (dt or 0)
    if S.jT >= 1 then
      S.jT = 0
      local v = getPlayerVehicle and getPlayerVehicle(0)
      local p = v and v:getPosition()
      if p and (p.x - S.J.x) ^ 2 + (p.y - S.J.y) ^ 2 < M.JUMP_BUILD_M ^ 2 then pcall(spawnJump) end
    end
  end
  if S then S.vT = (S.vT or 0) + (dt or 0) if S.vT >= 1 then S.vT = 0 pcall(vehTick) end end
  if not (S and S.arch and S.confetti) then return end
  if S.fx then
    S.fxT = S.fxT - (dt or 0)
    if S.fxT <= 0 then for _, o in ipairs(S.fx) do pcall(function() o:delete() end) end S.fx = nil end
    return
  end
  local v = getPlayerVehicle and getPlayerVehicle(0)
  if not v then return end
  local p = v:getPosition()
  local d2 = (p.x - S.archX) ^ 2 + (p.y - S.archY) ^ 2
  if d2 < 64 and not S.fired then
    S.fired = true
    -- (3-dic, pasada de prueba: un solo emisor se veía pequeño) tres, a lo largo del travesaño, a la altura del arco
    S.fx = {}
    local px, py = -S.J.uy, S.J.ux
    for k, off in ipairs({ -3.2, 0, 3.2 }) do
      pcall(function()
        local o = createObject('ParticleEmitterNode')
        o:setPosition(vec3(S.archX + px * off, S.archY + py * off, S.archZ + 6.5))
        o.scale = vec3(1, 1, 1)
        o:setField('rotation', 0, '1 0 0 0')
        o:setField('emitter', 0, 'BNGP_confetti')
        o:setField('dataBlock', 0, 'lightExampleEmitterNodeData1')
        o.canSave = false
        o:registerObject(('earthRaid_confetti_%d_%d'):format(os.time(), k))
        if scenetree.MissionGroup then scenetree.MissionGroup:addObject(o) end
        S.fx[#S.fx + 1] = o
      end)
    end
    S.fxT = M.CONFETTI_S
    S.fireCount = (S.fireCount or 0) + 1
    log('I', TAG, 'jump: confetti')
  elseif d2 > 900 then
    S.fired = false
  end
end

function M.clear()
  userProps = {}
  removedSpots = {}
  if not S then return end
  for _, id in pairs(S.ramps or {}) do pcall(function() local v = be:getObjectByID(id) if v then v:delete() end end) end
  if S.arch then pcall(function() S.arch:delete() end) end
  for _, o in ipairs(S.fx or {}) do pcall(function() o:delete() end) end
  for _, d in ipairs(S.V or {}) do if d.id then pcall(function() local v = be:getObjectByID(d.id) if v then v:delete() end end) end end
  S = nil
end

return M
