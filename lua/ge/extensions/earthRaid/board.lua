-- Earth.Raid · clasificaciones online (F3b, 5-dic-2026)
--
-- Tres cosas, sin estado del tramo propio (stage.lua llama aquí y main.lua envía):
--   1. La clase del coche: 'stock' o 'open'. Stock = una configuración que el juego marca como Rally ('Config Type'),
--      oficial (Source 'BeamNG - Official'), con su .pc y las piezas montadas leídos del juego (no de la carpeta de
--      usuario ni de un mod que las sustituya) y sin tocar: mismas piezas y mismos reglajes que el .pc (la pintura no cuenta). Todo lo
--      demás es Open. Es la misma lista que el filtro «Rally» del selector de vehículos (el usuario, 5-dic).
--   2. La traza de la pasada: {lat, lon, t} cada ~50 m dentro del tramo (el servidor la comprueba: salida y meta, saltos,
--      velocidad, longitud y duración; ver online/worker checkRun).
--   3. El paquete que se envía al companion (run.submit).
local M = {}

M.STEP_M = 50            -- un punto de la traza cada tantos metros
M.MAX_POINTS = 2900      -- el servidor guarda 3000 como mucho: en tramos muy largos el paso crece

-- ---- 1. clase del coche ---------------------------------------------------------------------------------------------

local function lower(s) return tostring(s or ''):lower():gsub('\\', '/') end

-- el archivo existe y no viene de la carpeta de usuario (mods, configuraciones guardadas, archivos sueltos)
local function fromGame(path)
  local fs = rawget(_G, 'FS')
  if not fs then return false end
  local okR, real = pcall(fs.getFileRealPath, fs, path)
  if not okR or type(real) ~= 'string' or real == '' then return false end
  local okU, user = pcall(fs.getUserPath, fs)
  if not okU or type(user) ~= 'string' or user == '' then return false end
  return lower(real):sub(1, #lower(user)) ~= lower(user)
end

-- cada pieza montada sale de un .jbeam del juego (un mod puede añadir piezas nuevas sin problema, pero no sustituir
-- las que lleva el coche: una pieza redefinida en un archivo de mod lo pasa a Open)
local function partsFromGame(vd, flat)
  local okIo, io = pcall(require, 'jbeam/io')
  if not okIo or type(io.getPart) ~= 'function' or not vd.ioCtx then return false end
  local seen = {}
  local names = { vd.config.partsTree and vd.config.partsTree.chosenPartName }
  for _, n in pairs(flat) do names[#names + 1] = n end
  for _, n in ipairs(names) do
    if type(n) == 'string' and n ~= '' and not seen[n] then
      seen[n] = true
      local ok, part, file = pcall(io.getPart, vd.ioCtx, n)
      if not ok or not part or type(file) ~= 'string' then return false end
      -- los ocupantes (piloto y copiloto) son estéticos: el mod hotw («Hand on the Wheel») los cambia por sus personajes
      if seen[file] == nil then seen[file] = fromGame(file) or lower(file):find('/vehicles/common/passengers/', 1, true) ~= nil end
      if not seen[file] then return false end
    end
  end
  return true
end

local function flatParts(node, out)
  for slot, ch in pairs(type(node) == 'table' and node.children or {}) do
    out[slot] = ch.chosenPartName or ''
    flatParts(ch, out)
  end
  return out
end

-- { class = 'stock'|'open', vehicle = modelo, config = clave del .pc, why = motivo si es open, sig = firma }
function M.classify()
  local vm = rawget(_G, 'core_vehicle_manager')
  local okD, vd = pcall(function() return vm.getPlayerVehicleData() end)
  local c = okD and type(vd) == 'table' and vd.config or nil
  if not c then return { class = 'open', why = 'no vehicle' } end
  local model = tostring(c.model or '')
  local fn = tostring(c.partConfigFilename or '')
  local key = fn:match('([^/\\]+)%.pc$')
  local out = { class = 'open', vehicle = model, config = key or '', id = okD and vd.id or nil }
  if not key then out.why = 'no config' return out end
  local okI, info = pcall(function() return core_vehicles.getConfig(model, key) end)
  info = okI and type(info) == 'table' and info or {}
  if info['Config Type'] ~= 'Rally' then out.why = 'not rally' return out end
  if info.Source ~= 'BeamNG - Official' then out.why = 'not official' return out end
  if not fromGame(fn) then out.why = 'files' return out end
  local pc = jsonReadFile(fn)
  if type(pc) ~= 'table' or type(pc.parts) ~= 'table' then out.why = 'pc' return out end
  local cur = flatParts(c.partsTree, {})
  if not partsFromGame(vd, cur) then out.why = 'files' return out end
  for slot, part in pairs(pc.parts) do
    -- (un hueco que el coche no tiene se ignora, como hace el juego: algunos .pc oficiales traen restos, p. ej.
    -- vivace/gravel_SQ con vivace_undertray; quitar el hueco exige cambiar la pieza que lo contiene, y eso sí se ve)
    local now = cur[slot]
    if now ~= nil and now ~= (part or '') then out.why = 'parts' return out end
  end
  for k, v in pairs(type(pc.vars) == 'table' and pc.vars or {}) do
    local now = tonumber((c.vars or {})[k])
    if not now or math.abs(now - (tonumber(v) or 0)) > 1e-6 then out.why = 'tuning' return out end
  end
  out.class = 'stock'
  return out
end

-- ---- 2. traza -------------------------------------------------------------------------------------------------------

local trace, last, step = nil, nil, M.STEP_M

local function meters(a1, o1, a2, o2)
  local x = (o2 - o1) * 111195 * math.cos(math.rad((a1 + a2) / 2))
  local y = (a2 - a1) * 111195
  return math.sqrt(x * x + y * y)
end

local function r6(v) return math.floor(v * 1e6 + 0.5) / 1e6 end
local function r2(v) return math.floor(v * 100 + 0.5) / 100 end

function M.traceStart(lat, lon, totalM)
  trace, last = nil, nil
  if not (lat and lon) then return end
  step = math.max(M.STEP_M, (tonumber(totalM) or 0) / M.MAX_POINTS)
  trace = { { r6(lat), r6(lon), 0 } }
  last = { lat, lon }
end

function M.traceSample(lat, lon, t)
  if not (trace and last and lat and lon) then return end
  if meters(last[1], last[2], lat, lon) >= step and #trace < M.MAX_POINTS then
    trace[#trace + 1] = { r6(lat), r6(lon), r2(t) }
    last = { lat, lon }
  end
end

function M.traceEnd(lat, lon, t)
  if not trace then return nil end
  if lat and lon then trace[#trace + 1] = { r6(lat), r6(lon), r2(t) } end
  local out = trace
  trace, last = nil, nil
  return out
end

function M.traceStop() trace, last = nil, nil end

-- ---- 3. la pasada para el servidor ----------------------------------------------------------------------------------

-- r: { eventId, stageId, time, penalty, split, trace, hardcore, modVersion, session }; cls: el resultado de classify() al salir
-- (y fin: el de la meta). Si el coche cambió por el camino, Open.
function M.run(r, cls, fin)
  local same = cls and fin and cls.class == 'stock' and fin.class == 'stock' and cls.vehicle == fin.vehicle
    and cls.config == fin.config and cls.id == fin.id
  return {
    eventId = r.eventId, stageId = r.stageId, class = same and 'stock' or 'open',
    vehicle = (fin or cls or {}).vehicle, config = (fin or cls or {}).config,
    time = r2(r.time), penalty = r2(r.penalty or 0), total = r2(r.time) + r2(r.penalty or 0),
    split = r.split and r2(r.split) or nil, trace = r.trace, hardcore = r.hardcore == true, modVersion = r.modVersion,
    session = r.session,   -- (sesión de un evento online; nil en pasadas libres)
  }
end

return M
