-- Earth.Raid · coche fantasma (7-dic-2026)
--
-- Corre contra el mejor tiempo del tramo: el del líder online (Earth.Raid Online, /v1/ghost) si es mejor que el tuyo,
-- si no tu mejor pasada guardada en este PC. El fantasma es tu mismo coche, semitransparente y sin colisiones, que
-- avanza por el centro de la calzada al ritmo de esa pasada (metros recorridos del tramo frente al tiempo).
--
--  · Grabación: durante el tramo (fase 'running') se guarda {metros, segundos} cada M.STEP_S. Al acabar con mejor
--    tiempo se escribe /settings/earthRaid/ghosts/<evento>__<tramo>.json.
--  · Online: la traza (lat, lon, t) del mejor tiempo confirmado se proyecta sobre el trazado del tramo.
--  · Coche: se crea al montar el tramo (con la pantalla de carga, para no dar tirones), invisible hasta la salida.
--  · No en circuitos (vueltas) ni en tramos invertidos sin fantasma propio. Ajuste «ghost» (Ajustes) lo apaga.
-- No se toca el HUD (bloqueado): el fantasma se ve en la carretera; al empezar se avisa contra quién corres.

local M = {}
local TAG = 'earthRaid.ghost'
local geo = require('earthRaid/geo')

M.STEP_S = 0.25          -- cada cuánto se graba el avance
M.ALPHA = 0.35           -- transparencia del coche fantasma
M.DIR = '/settings/earthRaid/ghosts/'
M.MAX_LEAD_M = 400       -- si el fantasma se va a más de esto, se esconde (no distrae a lo lejos)

local G = nil   -- { key, samples = {{m, s}...}, total, who, veh (id), shown, rec = {...}, lastRec }

local function fileOf(eventId, key) return M.DIR .. tostring(eventId):gsub('[^%w%-_]', '_') .. '__' .. tostring(key):gsub('[^%w%-_@]', '_') .. '.json' end
local function keyOf(S) return S.stageId .. (S.reverse and 'R' or '') end

-- metros recorridos -> tiempo es monótono; aquí el inverso: dado un tiempo, los metros (búsqueda binaria)
local function alongAt(samples, t)
  local n = #samples
  if n == 0 then return 0 end
  if t <= samples[1][2] then return samples[1][1] end
  if t >= samples[n][2] then return samples[n][1] end
  local lo, hi = 1, n
  while hi - lo > 1 do
    local mid = math.floor((lo + hi) / 2)
    if samples[mid][2] <= t then lo = mid else hi = mid end
  end
  local a, b = samples[lo], samples[hi]
  local f = (b[2] > a[2]) and (t - a[2]) / (b[2] - a[2]) or 0
  return a[1] + (b[1] - a[1]) * f
end

-- la traza online (lat, lon, t) a {metros, segundos} sobre el trazado del tramo
local function fromTrace(t, trace)
  local out, hint = {}, 1
  for _, p in ipairs(trace) do
    local x, y = geo.toLocal(t, p[1], p[2])
    local along, _, i = geo.project(t, x, y, hint, 10, 80)
    hint = i
    local last = out[#out]
    if not last or (along >= last[1] and p[3] > last[2]) then out[#out + 1] = { along, p[3] } end
  end
  return out
end

local function removeCar()
  if G and G.veh then
    local v = be:getObjectByID(G.veh)
    if v then pcall(function() v:delete() end) end
    G.veh = nil
  end
end

-- (9-dic, el usuario: «bastante bajón de rendimiento», sonido roto; medido en SS15 con su mejor tiempo ya guardado:
-- 163 ms por fotograma con el coche fantasma y 23 ms sin él, y «PhysicsAndVLUA» 145 ms) el fantasma es un coche con
-- física completa que se recoloca en cada fotograma: cada recolocación reinicia su física entera. APAGADO hasta
-- rehacerlo sin física. Los tiempos se siguen grabando y guardando igual. MARK:ghost-car-off
M.CAR = false
local function spawnCar(t)
  if not M.CAR then return end
  local pv = be:getPlayerVehicle(0)
  if not pv then return end
  local okA, api = pcall(function() return beamngEarth_api end)
  if not (okA and api and api.toGame) then return end
  local x, y, dx, dy = geo.at(t, 0)
  local lat, lon = geo.toGeo(t, x, y)
  local gx, gy, gz = api.toGame(lat, lon)
  local p = type(gx) == 'number' and vec3(gx, gy, gz or 0) or vec3(gx)
  -- debajo del terreno mientras espera (invisible y lejos de las colisiones del jugador)
  local rot = quatFromDir(vec3(dx, dy, 0):normalized(), vec3(0, 0, 1))
  local ok, v = pcall(core_vehicles.spawnNewVehicle, pv:getJBeamFilename(),
    { config = pv.partConfig, pos = vec3(p.x, p.y, p.z - 60), rot = rot, autoEnterVehicle = false, cling = false })
  if not ok or not v then log('W', TAG, 'no se pudo crear el fantasma: ' .. tostring(v)) return end
  G.veh = v:getID()
  pcall(function() v:setField('name', 0, 'earthRaid_ghost') end)
  pcall(function() v:setMeshAlpha(0, '', false) end)
  pcall(function() v:queueLuaCommand('obj:setGhostEnabled(true)') end)
end

-- Al montar el tramo: la pasada contra la que correr (local ya; la online llega después si es mejor) y el coche.
function M.prepare(S, opts)
  M.clear()
  if not S or S.circuit or (S.laps or 1) > 1 or (opts and opts.enabled == false) then return end
  local t = S.track
  if not t then return end
  G = { key = keyOf(S), eventId = S.eventId, rec = {}, lastRec = -1 }
  local d = jsonReadFile(fileOf(S.eventId, G.key))
  if type(d) == 'table' and type(d.samples) == 'table' and #d.samples > 2 then
    G.samples, G.total, G.who = d.samples, tonumber(d.total), 'local'
  end
  -- online: el mejor confirmado del tramo en la clase del coche (si es mejor que el propio, manda)
  pcall(function()
    local online = require('earthRaid/online')
    local cls = 'open'
    pcall(function() cls = require('earthRaid/board').classify().class or 'open' end)
    online.request('ghost.get', { event = S.eventId, stage = G.key, class = cls }, function(r)
      if not (G and r and r.ok and r.found and type(r.trace) == 'table') then return end
      local tot = tonumber(r.time)   -- sin sanciones, como el propio (S.time)
      if G.total and tot and tot >= G.total then return end
      local smp = fromTrace(t, r.trace)
      if #smp > 2 then G.samples, G.total, G.who, G.nick = smp, tot, 'online', r.nick end
    end)
  end)
  pcall(spawnCar, t)
end

-- Cada fotograma en la fase 'running' (stage.lua): graba el avance y mueve el fantasma.
function M.tick(S, t)
  if not G then return end
  if S.time - G.lastRec >= M.STEP_S then
    G.rec[#G.rec + 1] = { math.floor(S.along * 10 + 0.5) / 10, math.floor(S.time * 100 + 0.5) / 100 }
    G.lastRec = S.time
  end
  local v = G.veh and be:getObjectByID(G.veh)
  if not (v and G.samples) then return end
  if not G.shown then
    G.shown = true
    pcall(function() v:setMeshAlpha(M.ALPHA, '', false) end)
    local who = G.who == 'online' and (G.nick or '?') or nil
    pcall(function()
      local es = Lua and Lua.getSelectedLanguage and tostring(Lua:getSelectedLanguage()):sub(1, 2) == 'es'
      local tot = G.total and string.format('%d:%04.1f', math.floor(G.total / 60), G.total % 60) or ''
      local msg = who and ((es and 'Fantasma: ' or 'Ghost: ') .. who .. ' · ' .. tot) or ((es and 'Fantasma: tu mejor tiempo · ' or 'Ghost: your best · ') .. tot)
      guihooks.trigger('toastrMsg', { type = 'info', title = 'Earth.Raid', msg = msg, config = { timeOut = 4000 } })
    end)
  end
  local along = alongAt(G.samples, S.time)
  if along >= t.total - 0.5 or math.abs(along - S.along) > M.MAX_LEAD_M then
    if not G.hidden then pcall(function() v:setMeshAlpha(0, '', false) end) G.hidden = true end
    if along >= t.total - 0.5 then return end
  elseif G.hidden then
    pcall(function() v:setMeshAlpha(M.ALPHA, '', false) end) G.hidden = false
  end
  local x, y = geo.at(t, along)
  local dx, dy = geo.dirAt(t, along, 4)
  local lat, lon = geo.toGeo(t, x, y)
  local gx, gy, gz = beamngEarth_api.toGame(lat, lon)
  local p = type(gx) == 'number' and vec3(gx, gy, gz or 0) or vec3(gx)
  local d = castRayStatic(vec3(p.x, p.y, p.z + 200), vec3(0, 0, -1), 600)
  local z = (d and d < 600) and (p.z + 200 - d) or p.z
  -- la dirección del trazado (este, norte) es la del mundo del juego en BeamNG.Earth (x = este, y = norte)
  local rot = quatFromDir(vec3(dx, dy, 0), vec3(0, 0, 1))
  v:setPositionRotation(p.x, p.y, z + 0.05, rot.x, rot.y, rot.z, rot.w)
end

-- Al cruzar la meta: si es el mejor tiempo propio, se guarda la pasada para la próxima vez.
function M.finish(S, newBest)
  if not G then return end
  if newBest and #G.rec > 2 then
    G.rec[#G.rec + 1] = { math.floor(S.along * 10 + 0.5) / 10, math.floor(S.time * 100 + 0.5) / 100 }
    pcall(function()
      FS:directoryCreate(M.DIR, true)
      jsonWriteFile(fileOf(S.eventId, G.key), { version = 1, event = S.eventId, stage = G.key, total = S.time,
        vehicle = (be:getPlayerVehicle(0) or {}).partConfig, samples = G.rec }, false)
    end)
  end
  removeCar()
end

function M.clear()
  removeCar()
  G = nil
end

function M.active() return G ~= nil end

return M
