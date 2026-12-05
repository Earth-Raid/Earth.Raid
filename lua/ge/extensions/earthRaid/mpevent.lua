-- Earth.Raid · eventos online en BeamMP, lado del juego (fase E1, 5-dic-2026). Diseño: doc del Proyecto
-- `claude/diseno-eventos-beammp.md`; el plugin del servidor está en `online/beammp/EarthRaidEvents/main.lua`.
--
-- El plugin dirige el evento: manda «erEvent» con el tramo y la hora de salida de este piloto (reloj del servidor) y
-- «erBoard» con la tabla. Aquí:
--   - al recibir «erEvent» se abre ese tramo (main.uiStart) con la sesión y la hora de salida: stage.lua, al fichar en el
--     TC, usa esa hora en lugar del siguiente minuto (stage.pendingMP). El semáforo, el reloj y el HUD no cambian.
--   - al cruzar la meta (main.lua → M.onFinished) se manda «erResult» al plugin; la pasada va además a la clasificación
--     online con la sesión si el piloto tiene el companion y apodo (eso ya lo hace main.lua).
-- La hora se pasa a hora local con la diferencia que dice el propio servidor (startAt - serverNow): no importa que los
-- relojes de los ordenadores no coincidan.
local M = {}
local TAG = 'earthRaid.mp'

local registered = false
local current = nil          -- el evento de este piloto: { session, eventId, stageId, reverse, startAt (hora local), slot, total }
local boardData = nil        -- la última tabla del plugin

local function inMp()
  local mp = rawget(_G, 'MPCoreNetwork')
  if type(mp) ~= 'table' or type(mp.isMPSession) ~= 'function' then return false end
  local ok, v = pcall(mp.isMPSession)
  return ok and v == true
end
M.inMp = inMp

local function decode(s)
  local ok, d = pcall(jsonDecode, s or '')
  return ok and type(d) == 'table' and d or nil
end

local function hhmmss(secs)
  secs = math.floor((secs or 0) % 86400)
  return string.format('%02d:%02d:%02d', math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60)
end

local function publish()
  local main = rawget(_G, 'earthRaid_main')
  if main and main.publishState then pcall(main.publishState) end
  guihooks.trigger('EarthRaidMP', M.model())
end

local function onEvent(data)
  local d = decode(data)
  if not d or type(d.eventId) ~= 'string' or type(d.stageId) ~= 'string' or type(d.session) ~= 'string' then return end
  local geo = require('earthRaid/geo')
  local stage = require('earthRaid/stage')
  local rel = (tonumber(d.startAt) or 0) - (tonumber(d.serverNow) or 0)
  local startLocal = (geo.dayClock() + rel) % 86400
  current = { session = d.session, eventId = d.eventId, stageId = d.stageId, reverse = d.reverse == true,
    startAt = startLocal, slot = tonumber(d.slot), total = tonumber(d.total) }
  stage.pendingMP = { session = d.session, stageId = d.stageId, startAt = startLocal }
  log('I', TAG, ('event %s: %s/%s, start %s (%d/%d)'):format(d.session, d.eventId, d.stageId, hhmmss(startLocal),
    current.slot or 0, current.total or 0))
  local main = rawget(_G, 'earthRaid_main')
  if main and main.uiStart then
    -- (si ya está en ese tramo, no se reinicia: solo se le da la hora; si no, se abre)
    local S = stage.state and stage.state()
    local same = S and S.eventId == d.eventId and tostring(S.stageId):sub(1, #d.stageId) == d.stageId
    if not same then pcall(main.uiStart, d.eventId, d.stageId, d.reverse == true) end
    if main.toast then
      local es = main.isSpanish and main.isSpanish()
      main.toast((es == false and 'Online event: you start at %s (%d of %d). Go to the TC.' or
        'Evento online: sales a las %s (%d de %d). Ve al TC.'):format(hhmmss(startLocal), current.slot or 0, current.total or 0), 10)
    end
  end
  publish()
end

local function onBoard(data)
  local d = decode(data)
  if not d then return end
  boardData = d
  if d.state == 'done' and current and current.session == d.session then
    local stage = require('earthRaid/stage')
    stage.pendingMP = nil
    current = nil
  end
  publish()
end

-- main.lua lo llama en cada fotograma: registra los mensajes de BeamMP en cuanto existen (el mod de BeamMP se carga
-- aparte) y pide al plugin la hora por si el evento ya había empezado
local acc = 0
function M.tick(dt)
  if registered then return end
  acc = acc + (dt or 0)
  if acc < 2 then return end
  acc = 0
  if not inMp() then return end
  if type(AddEventHandler) ~= 'function' or type(TriggerServerEvent) ~= 'function' then return end
  AddEventHandler('erEvent', onEvent)
  AddEventHandler('erBoard', onBoard)
  registered = true
  pcall(TriggerServerEvent, 'erHello', '')
  log('I', TAG, 'BeamMP: listening to Earth.Raid events')
end

-- main.lua, al cruzar la meta (antes de mirar el companion): la pasada al plugin si es del evento
function M.onFinished(run)
  if not (registered and current and run and run.session == current.session) then return end
  pcall(TriggerServerEvent, 'erResult', jsonEncode({ session = run.session, stageId = run.stageId, total = run.total,
    time = run.time, penalty = run.penalty, class = run.class, vehicle = run.vehicle }))
end

function M.model()
  return { mp = inMp(), registered = registered, current = current and { session = current.session, eventId = current.eventId,
    stageId = current.stageId, startAt = current.startAt, startText = hhmmss(current.startAt), slot = current.slot,
    total = current.total } or nil, board = boardData }
end

return M
