-- Earth.Raid · eventos online en BeamMP (plugin del servidor, fase E1, 5-dic-2026)
--
-- Va en Resources/Server/EarthRaidEvents/main.lua del servidor BeamMP (v3, Lua 5.3). El mod Earth.Raid tiene que estar en
-- Resources/Client (el earth_raid.zip de la release) y BeamNG.Earth con su propio plugin.
--
-- Un tramo, salida por orden cada INTERVALO segundos (decisión del usuario, 5-dic: como un rally real, cada minuto) y
-- coches normales con colisión. Comandos de chat (los de organizar, solo para los ADMINS de config.json):
--   /er ayuda                         la lista de comandos
--   /er evento <evento> <tramo> [inv] prepara el evento (ids del mod, p. ej. imp-rally-sweden-2027 shakedown-umea-city)
--   /er inscribir                     te apuntas (cualquier jugador); /er baja para quitarte
--   /er salida [segundos]             cierra la lista y da las horas: el primero sale a los [segundos] (120 si no se dice)
--   /er tabla                         la tabla del evento en el chat
--   /er fin                           cierra el evento
-- A cada piloto se le manda «erEvent» con su hora; el mod abre el tramo, le lleva al TC y le da la salida a esa hora. Al
-- terminar, el mod manda «erResult»; el plugin lleva la tabla y la reparte («erBoard» y el chat). Cada pasada lleva la
-- sesión del evento: con el companion Earth.Raid Online, va también a la clasificación online (tabla de la sesión).

local PLUGIN = "EarthRaidEvents"
local INTERVAL = 60          -- segundos entre salidas
local LEAD_DEFAULT = 120     -- del «/er salida» a la primera salida (para llegar al TC)
local DNF_AFTER = 3600       -- sin resultado una hora después de su salida: abandono

local cfg = { admins = {} }
local EV = nil               -- el evento en curso

local function log(msg) print("[" .. PLUGIN .. "] " .. msg) end

local function loadConfig()
  local path = "Resources/Server/" .. PLUGIN .. "/config.json"
  local f = io.open(path, "r")
  if not f then
    log("sin config.json: cualquiera puede organizar (crea config.json con {\"admins\": [\"TuNombre\"]})")
    return
  end
  local ok, data = pcall(Util.JsonDecode, f:read("*a"))
  f:close()
  if ok and type(data) == "table" then
    cfg.admins = type(data.admins) == "table" and data.admins or {}
    if tonumber(data.interval) then INTERVAL = math.max(20, math.floor(tonumber(data.interval))) end
  end
end

local function isAdmin(pid)
  if #cfg.admins == 0 then return true end
  local name = MP.GetPlayerName(pid)
  for _, a in ipairs(cfg.admins) do if a == name then return true end end
  return false
end

local function say(pid, text) MP.SendChatMessage(pid, "[Earth.Raid] " .. text) end

local function clock(sec)
  if not sec then return "--:--.--" end
  local m = math.floor(sec / 60)
  return string.format("%d:%05.2f", m, sec - m * 60)
end

local function sessionId(eventId)
  local base = (eventId or "evento"):lower():gsub("[^a-z0-9._-]", "-"):sub(1, 40)
  return ("mp-%s-%s"):format(os.date("!%Y%m%d-%H%M"), base)
end

local function board()
  local rows = {}
  for _, e in ipairs(EV and EV.entries or {}) do
    rows[#rows + 1] = { name = e.name, slot = e.slot, startAt = e.startAt, total = e.total, time = e.time, penalty = e.penalty,
      class = e.class, vehicle = e.vehicle, dnf = e.dnf == true }
  end
  table.sort(rows, function(a, b)
    if a.total and b.total then return a.total < b.total end
    if a.total or b.total then return a.total ~= nil end
    return (a.slot or 999) < (b.slot or 999)
  end)
  return { session = EV and EV.session, eventId = EV and EV.eventId, stageId = EV and EV.stageId, state = EV and EV.state, rows = rows }
end

local function shareBoard()
  if not EV then return end
  MP.TriggerClientEventJson(-1, "erBoard", board())
end

local function entryOf(pid)
  for _, e in ipairs(EV and EV.entries or {}) do if e.pid == pid then return e end end
end

local function sendEvent(e)
  MP.TriggerClientEventJson(e.pid, "erEvent", { session = EV.session, eventId = EV.eventId, stageId = EV.stageId,
    reverse = EV.reverse, startAt = e.startAt, serverNow = os.time(), slot = e.slot, total = #EV.entries })
end

local function printBoard(pid)
  local b = board()
  say(pid, ("%s / %s (%s)"):format(b.eventId or "?", b.stageId or "?", b.state or "?"))
  for i, r in ipairs(b.rows) do
    local what = r.total and clock(r.total) or (r.dnf and "abandono" or (r.startAt and ("sale a las " .. os.date("%H:%M:%S", r.startAt)) or "inscrito"))
    say(pid, ("%d. %s  %s%s"):format(i, r.name, what, r.total and r.class and (" · " .. r.class) or ""))
  end
end

-- ---- comandos -------------------------------------------------------------------------------------------------------

local function cmd(pid, args)
  local c = args[1] or "ayuda"
  if c == "ayuda" then
    say(pid, "/er evento <evento> <tramo> [inv] · /er inscribir · /er baja · /er salida [s] · /er tabla · /er fin")
    return
  end
  if c == "inscribir" then
    if not EV or EV.state ~= "open" then return say(pid, "no hay inscripción abierta") end
    if entryOf(pid) then return say(pid, "ya estás inscrito") end
    EV.entries[#EV.entries + 1] = { pid = pid, name = MP.GetPlayerName(pid) }
    say(-1, ("%s se inscribe (%d)"):format(MP.GetPlayerName(pid), #EV.entries))
    return shareBoard()
  end
  if c == "baja" then
    if not EV or EV.state ~= "open" then return say(pid, "la lista ya está cerrada") end
    for i, e in ipairs(EV.entries) do if e.pid == pid then table.remove(EV.entries, i) say(-1, e.name .. " se da de baja") break end end
    return shareBoard()
  end
  if c == "tabla" then return printBoard(pid) end
  if not isAdmin(pid) then return say(pid, "solo los organizadores pueden hacer eso") end
  if c == "evento" then
    local eventId, stageId = args[2], args[3]
    if not eventId or not stageId then return say(pid, "uso: /er evento <evento> <tramo> [inv]") end
    EV = { eventId = eventId, stageId = stageId, reverse = args[4] == "inv", session = sessionId(eventId), state = "open", entries = {} }
    say(-1, ("evento abierto: %s / %s%s. Escribe /er inscribir para apuntarte"):format(eventId, stageId, EV.reverse and " (inverso)" or ""))
    log("evento " .. EV.session)
    return shareBoard()
  end
  if c == "salida" then
    if not EV or EV.state ~= "open" then return say(pid, "no hay un evento con la inscripción abierta") end
    if #EV.entries == 0 then return say(pid, "no hay nadie inscrito") end
    local lead = math.max(30, math.floor(tonumber(args[2]) or LEAD_DEFAULT))
    local t0 = os.time() + lead
    for i, e in ipairs(EV.entries) do
      e.slot, e.startAt = i, t0 + (i - 1) * INTERVAL
      sendEvent(e)
    end
    EV.state = "running"
    say(-1, ("lista cerrada: %d pilotos, salidas cada %d s desde las %s (hora del servidor)"):format(#EV.entries, INTERVAL, os.date("%H:%M:%S", t0)))
    printBoard(-1)
    return shareBoard()
  end
  if c == "fin" then
    if not EV then return say(pid, "no hay evento") end
    EV.state = "done"
    say(-1, "evento terminado. Resultado final:")
    printBoard(-1)
    shareBoard()
    EV = nil
    return
  end
  say(pid, "comando desconocido: /er ayuda")
end

function erOnChat(pid, name, message)
  if type(message) ~= "string" or message:sub(1, 3) ~= "/er" then return 0 end
  local args = {}
  for w in message:sub(4):gmatch("%S+") do args[#args + 1] = w end
  local ok, err = pcall(cmd, pid, args)
  if not ok then log("error en el comando: " .. tostring(err)) say(pid, "error: " .. tostring(err)) end
  return 1   -- (el comando no sale en el chat)
end

-- ---- resultados del mod ---------------------------------------------------------------------------------------------

function erOnResult(pid, data)
  local ok, r = pcall(Util.JsonDecode, data or "")
  if not ok or type(r) ~= "table" or not EV then return end
  if r.session ~= EV.session then return end
  local e = entryOf(pid)
  if not e then return end
  local total = tonumber(r.total)
  if not total or total <= 0 then return end
  -- (la mejor del piloto, por si repite)
  if not e.total or total < e.total then
    e.total, e.time, e.penalty = total, tonumber(r.time), tonumber(r.penalty) or 0
    e.class, e.vehicle = tostring(r.class or ""), tostring(r.vehicle or "")
  end
  say(-1, ("%s: %s%s"):format(e.name, clock(total), (e.penalty or 0) > 0 and (" (+" .. e.penalty .. " s)") or ""))
  shareBoard()
end

-- el mod pide su hora otra vez (al entrar tarde o tras recargar)
function erOnHello(pid, data)
  if not EV then return end
  local e = entryOf(pid)
  if e and e.startAt then sendEvent(e) end
  MP.TriggerClientEventJson(pid, "erBoard", board())
end

function erOnLeave(pid)
  local e = entryOf(pid)
  if e and not e.total then e.dnf = true shareBoard() end
end

function erTick()
  if not EV or EV.state ~= "running" then return end
  local now = os.time()
  for _, e in ipairs(EV.entries) do
    if not e.total and not e.dnf and e.startAt and now > e.startAt + DNF_AFTER then e.dnf = true shareBoard() end
  end
end

loadConfig()
MP.RegisterEvent("onChatMessage", "erOnChat")
MP.RegisterEvent("onPlayerDisconnect", "erOnLeave")
MP.RegisterEvent("erResult", "erOnResult")
MP.RegisterEvent("erHello", "erOnHello")
MP.RegisterEvent("erTick", "erTick")
MP.CreateEventTimer("erTick", 10000)
log("cargado (salidas cada " .. INTERVAL .. " s)")
