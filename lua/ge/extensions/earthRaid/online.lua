-- Earth.Raid Online (F1, 4-dic-2026): el enlace con el companion earth_raid_online.py (online/ del repositorio).
-- El Lua del juego no puede salir a internet (sus sockets solo llegan a este PC y a la red local, sin HTTPS), así que
-- habla con el companion en 127.0.0.1:PORT, una línea JSON por petición y por respuesta, y el companion habla con el
-- servidor. Socket no bloqueante (timeout 0): nada de esto frena un fotograma. Apagado hasta que el jugador activa
-- «Online» en Ajustes (opt-in): antes no se conecta ni se envía nada.
-- Idea basada en Earth Rally de DeRamp (MIT).
local M = {}

M.HOST, M.PORT = '127.0.0.1', 47830
M.PROTO = 1
M.RECONNECT_S = 5          -- reintento de conexión con el companion
M.CONNECT_TIMEOUT_S = 2
M.REQUEST_TIMEOUT_S = 45   -- (F2b) un paquete puede tardar más que una consulta
M.HELLO_EVERY_S = 10       -- el estado del companion (y del servidor) se pide de nuevo cada tanto
M.MOD_VERSION = nil        -- lo pone main.lua
M.onChange = nil           -- function(): el estado visible cambió (main.lua republica el menú)

local socket = nil
local sock = nil
local conn = 'off'         -- 'off' | 'down' | 'connecting' | 'up'
local enabled = false
local timer, clock, connectAt, helloAt = 0, 0, 0, -1e9
local inbuf, outbuf = '', ''
local nextId = 0
local pending = {}         -- id -> { cb, at }
local hello = nil          -- la última respuesta de hello
local lastErr = nil
local lastSig = nil

local function logW(msg) local lg = rawget(_G, 'log') if lg then lg('W', 'earthRaid', 'online: ' .. msg) end end
local function enc(v) return (rawget(_G, 'jsonEncode') or M._jsonEncode)(v) end
local function dec(s)
  local f = rawget(_G, 'jsonDecode') or M._jsonDecode
  local ok, v = pcall(f, s)
  return ok and v or nil
end

-- lo que ve el jugador: off | nocompanion | connecting | noserver | ready
function M.model()
  local st
  if not enabled then st = 'off'
  elseif conn ~= 'up' then st = (conn == 'connecting' or (conn == 'down' and not lastErr)) and 'connecting' or 'nocompanion'
  elseif not hello then st = 'connecting'
  elseif hello.serverOk == true then st = 'ready'
  else st = 'noserver' end
  return { state = st, enabled = enabled, companion = hello and hello.version or nil,
    server = hello and hello.server or nil, serverVersion = hello and hello.serverVersion or nil,
    error = (st == 'noserver' and hello and hello.serverError) or (st == 'nocompanion' and lastErr) or nil }
end

local function changed()
  local m = M.model()
  local sig = table.concat({ m.state, tostring(m.companion), tostring(m.server), tostring(m.error) }, '|')
  if sig ~= lastSig then
    lastSig = sig
    if M.onChange then pcall(M.onChange) end
  end
end

local function close(err)
  if sock then pcall(function() sock:close() end) end
  sock, inbuf, outbuf, hello = nil, '', '', nil
  for id, p in pairs(pending) do
    pending[id] = nil
    if p.cb then pcall(p.cb, nil, err or 'closed') end
  end
  conn = enabled and 'down' or 'off'
  lastErr = err
  timer = 0
  changed()
end

-- una petición al companion; cb(respuesta, error) llega en un tick posterior
function M.request(op, args, cb)
  if conn ~= 'up' then if cb then pcall(cb, nil, 'not connected') end return false end
  nextId = nextId + 1
  local req = {}
  for k, v in pairs(args or {}) do req[k] = v end
  req.id, req.op = nextId, op
  outbuf = outbuf .. enc(req) .. '\n'
  pending[nextId] = { cb = cb, at = clock }
  return true
end

local function sayHello()
  helloAt = clock
  M.request('hello', { mod = M.MOD_VERSION, proto = M.PROTO }, function(r, err)
    if r and r.ok then hello = r else hello = nil lastErr = err or (r and r.error) end
    changed()
  end)
end

local function startConnect()
  if not socket then
    local ok, s = pcall(require, 'socket')
    if not ok then lastErr = 'no luasocket' conn = 'down' return end
    socket = s
  end
  sock = socket.tcp()
  sock:settimeout(0)
  local ok, err = sock:connect(M.HOST, M.PORT)
  connectAt = clock
  if ok then conn = 'up' lastErr = nil sayHello()
  elseif err == 'timeout' or err == 'Operation already in progress' then conn = 'connecting'
  else close(err) end
  changed()
end

local function pollConnect()
  -- (luasocket: una conexión no bloqueante se da por hecha cuando un segundo connect dice «already connected»)
  local ok, err = sock:connect(M.HOST, M.PORT)
  if ok or err == 'already connected' then conn = 'up' lastErr = nil sayHello() changed()
  elseif err == 'timeout' or err == 'Operation already in progress' then
    if clock - connectAt > M.CONNECT_TIMEOUT_S then close('companion not running') end
  else close(err == 'connection refused' and 'companion not running' or err) end
end

local function pump()
  if #outbuf > 0 then
    local i, err, last = sock:send(outbuf)
    local n = i or last or 0
    if n > 0 then outbuf = outbuf:sub(n + 1) end
    if not i and err ~= 'timeout' then return close(err) end
  end
  -- (F2b) los trozos se juntan una vez por tick: un paquete con su logo son cientos de KB en una sola línea
  local parts = {}
  while true do
    local data, err, partial = sock:receive(65536)
    local chunk = data or partial
    if chunk and #chunk > 0 then parts[#parts + 1] = chunk end
    if err == 'closed' then return close('companion closed') end
    if not data then break end
  end
  if #parts > 0 then inbuf = inbuf .. table.concat(parts) end
  while true do
    local nl = inbuf:find('\n', 1, true)
    if not nl then break end
    local line = inbuf:sub(1, nl - 1)
    inbuf = inbuf:sub(nl + 1)
    local r = dec(line)
    if type(r) == 'table' and r.id and pending[r.id] then
      local p = pending[r.id]
      pending[r.id] = nil
      if p.cb then local ok, e = pcall(p.cb, r, nil) if not ok then logW('callback: ' .. tostring(e)) end end
    end
  end
  for id, p in pairs(pending) do
    if clock - p.at > M.REQUEST_TIMEOUT_S then
      pending[id] = nil
      if p.cb then pcall(p.cb, nil, 'timeout') end
    end
  end
end

function M.tick(dt)
  if not enabled then return end
  clock = clock + (dt or 0)
  if conn == 'down' then
    timer = timer + (dt or 0)
    if timer >= M.RECONNECT_S or not sock and lastErr == nil then timer = 0 startConnect() end
  elseif conn == 'connecting' then pollConnect()
  elseif conn == 'up' then
    pump()
    if conn == 'up' and clock - helloAt >= M.HELLO_EVERY_S then sayHello() end
  end
end

function M.setEnabled(on)
  on = on == true
  if on == enabled then return end
  enabled = on
  if on then conn, lastErr, timer = 'down', nil, 0 else close(nil) conn = 'off' end
  changed()
end

-- reintentar ya (botón del menú)
function M.retry()
  if not enabled then return end
  if conn ~= 'up' then close(nil) lastErr = nil end
  if conn == 'up' then sayHello() end
  timer = M.RECONNECT_S
end

function M.enabled() return enabled end

return M
