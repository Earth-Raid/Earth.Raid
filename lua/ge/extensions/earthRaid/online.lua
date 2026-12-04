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

-- (4-dic) El jsonDecode del juego no entiende los escapes \uXXXX (deja «u2013» en el texto) y el companion 0.2.0 los usa
-- para todo lo que no es ASCII (tildes, ñ, å, guiones largos). Se pasan a UTF-8 antes de decodificar; las comillas y la
-- barra invertida siguen escapadas y los controles pasan a su escape corto (\\t, \\n), para no romper el JSON.
local function utf8char(cp)
  local c = string.char
  if cp < 0x80 then return c(cp)
  elseif cp < 0x800 then return c(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
  elseif cp < 0x10000 then return c(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
  end
  return c(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40, 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end
local SHORT_ESC = { [8] = '\\b', [9] = '\\t', [10] = '\\n', [12] = '\\f', [13] = '\\r' }
function M.unescapeU(s)
  if not s:find('\\u', 1, true) then return s end
  local out, i = {}, 1
  while true do
    local j = s:find('\\', i, true)
    if not j then out[#out + 1] = s:sub(i) break end
    out[#out + 1] = s:sub(i, j - 1)
    local hex = s:sub(j + 1, j + 1) == 'u' and s:sub(j + 2, j + 5) or ''
    if hex:match('^%x%x%x%x$') then
      local cp, nexti = tonumber(hex, 16), j + 6
      if cp >= 0xD800 and cp <= 0xDBFF and s:sub(nexti, nexti + 1) == '\\u' then
        local lo = tonumber(s:sub(nexti + 2, nexti + 5), 16)
        if lo and lo >= 0xDC00 and lo <= 0xDFFF then cp, nexti = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00), nexti + 6 end
      end
      if cp == 0x22 then out[#out + 1] = '\\"'
      elseif cp == 0x5C then out[#out + 1] = '\\\\'
      elseif cp < 0x20 then out[#out + 1] = SHORT_ESC[cp] or ' '
      elseif cp >= 0xD800 and cp <= 0xDFFF then out[#out + 1] = '?'
      else out[#out + 1] = utf8char(cp) end
      i = nexti
    else
      out[#out + 1] = s:sub(j, j + 1)   -- otro escape (\" \\ \n ...): tal cual
      i = j + 2
    end
  end
  return table.concat(out)
end

local function dec(s)
  local f = rawget(_G, 'jsonDecode') or M._jsonDecode
  local ok, v = pcall(f, M.unescapeU(s))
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
