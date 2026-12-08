-- Earth.Raid · informe de fallo (7-dic-2026)
--
-- El botón «Informe de fallo» del menú copia al portapapeles (y guarda en /settings/earthRaid/informe.txt) lo que hace
-- falta para entender un fallo: versiones (juego, BeamNG.Earth, Earth.Raid, online), mods activos, ajustes, el tramo
-- o rally en marcha y las últimas líneas del registro del juego que tocan a Earth.Raid o son errores.
-- Anonimato: se quitan nombres de usuario de las rutas de Windows/Mac/Linux y los correos; no lleva la clave online.

local M = {}

M.LOG_LINES = 80          -- líneas del registro que entran (las de Earth.Raid y los errores)
M.LOG_TAIL_BYTES = 400000 -- solo se mira el final del registro
M.FILE = '/settings/earthRaid/informe.txt'

local function safe(s)
  s = tostring(s or '')
  s = s:gsub('([Uu]sers[/\\]+)[^/\\%s]+', '%1<usuario>')
  s = s:gsub('(/home/)[^/%s]+', '%1<usuario>')
  s = s:gsub('[%w%._%-]+@[%w%._%-]+%.%a+', '<correo>')
  return s
end

local function try(f, ...) local ok, v = pcall(f, ...) if ok then return v end return nil end

local function versions(out)
  local main = rawget(_G, 'earthRaid_main')
  out[#out + 1] = 'Earth.Raid: ' .. tostring(main and main.VERSION or '?')
  out[#out + 1] = 'BeamNG.drive: ' .. tostring(rawget(_G, 'beamng_versiond') or rawget(_G, 'beamng_version') or '?')
  local api = rawget(_G, 'beamngEarth_api')
  out[#out + 1] = 'BeamNG.Earth: ' .. tostring(api and api.earthVersion and try(api.earthVersion) or 'no cargado')
  local m = main and main.onlineModel and try(main.onlineModel) or {}
  out[#out + 1] = string.format('Online: estado=%s companion=%s servidor=%s dorsal=%s',
    tostring(m.state), tostring(m.companion), tostring(m.serverVersion),
    tostring(m.number))
  out[#out + 1] = 'Nivel: ' .. tostring(try(getCurrentLevelIdentifier))
end

local function mods(out)
  local mm = rawget(_G, 'core_modmanager')
  local list = {}
  local all = mm and mm.getMods and try(mm.getMods) or {}
  for name, m in pairs(all) do if m.active ~= false then list[#list + 1] = name end end
  table.sort(list)
  out[#out + 1] = 'Mods activos (' .. #list .. '): ' .. table.concat(list, ', ')
end

local function settingsLine(out)
  local s = try(function() return require('earthRaid/settings').get() end) or {}
  local keys = {}
  for k, v in pairs(s) do if type(v) ~= 'table' then keys[#keys + 1] = k .. '=' .. tostring(v) end end
  table.sort(keys)
  out[#out + 1] = 'Ajustes: ' .. table.concat(keys, ' ')
end

local function situation(out)
  local veh = be:getPlayerVehicle(0)
  out[#out + 1] = 'Coche: ' .. tostring(veh and veh.partConfig or 'ninguno')
  local api = rawget(_G, 'beamngEarth_api')
  if api and api.position then
    local lat, lon = api.position()
    if lat then out[#out + 1] = string.format('Posición: %.5f, %.5f', lat, lon) end
  end
  local S = try(function() return require('earthRaid/stage').state() end)
  if S then
    out[#out + 1] = string.format('Tramo: %s · %s (%s)%s fase=%s dist=%s m tiempo=%s sanción=%s',
      tostring(S.eventName), tostring(S.title), tostring(S.stageId), S.reverse and ' inverso' or '', tostring(S.phase),
      tostring(S.distM and math.floor(S.distM)), tostring(S.time and string.format('%.1f', S.time)), tostring(S.penalty))
    -- (8-dic) dónde está el piloto dentro del tramo y qué carreteras rotas ha encontrado el mod por delante: para ir al
    -- sitio exacto al revisar el informe. MARK:report-where
    if S.along then out[#out + 1] = string.format('Punto del tramo: km %.2f de %.2f', S.along / 1000, (S.track and S.track.total or 0) / 1000) end
    try(function()
      local d = require('earthRaid/steps').debug()
      for _, f in ipairs(d and d.found or {}) do out[#out + 1] = 'Carretera rota (m): ' .. tostring(f) end
    end)
    try(function()
      local c = require('earthRaid/main').constructionOf and require('earthRaid/main').constructionOf(S.eventId, S.stageId)
      if c then out[#out + 1] = 'En obras: ' .. tostring(c) end
    end)
  else
    out[#out + 1] = 'Tramo: ninguno'
  end
  local R = try(function() return require('earthRaid/rally').state() end)
  if R then out[#out + 1] = 'Rally: fase=' .. tostring(R.phase) end
end

local function logLines(out)
  local d = readFile('/beamng.log') or readFile('beamng.log') or ''
  if #d > M.LOG_TAIL_BYTES then d = d:sub(-M.LOG_TAIL_BYTES) end
  local keep, last, rep = {}, nil, 0
  local function push(l)
    keep[#keep + 1] = l
    if #keep > M.LOG_LINES then table.remove(keep, 1) end
  end
  for line in d:gmatch('[^\r\n]+') do
    if line:find('earthRaid', 1, true) or line:find('|E|', 1, true) or line:find('|W|', 1, true) then
      local body = line:gsub('^[%d%.]+|', '')   -- sin la hora, para juntar las repetidas
      if body == last then rep = rep + 1
      else
        if rep > 0 then push('    (… repetida ' .. rep .. ' veces más)') end
        push(line); last, rep = body, 0
      end
    end
  end
  if rep > 0 then push('    (… repetida ' .. rep .. ' veces más)') end
  out[#out + 1] = ''
  out[#out + 1] = '--- Registro (últimas ' .. #keep .. ' líneas de Earth.Raid, avisos y errores) ---'
  for _, l in ipairs(keep) do out[#out + 1] = l end
end

function M.build(desc)
  local out = { '=== Earth.Raid · informe de fallo · ' .. os.date('!%Y-%m-%d %H:%M UTC') .. ' ===' }
  if type(desc) == 'string' and desc ~= '' then out[#out + 1] = 'Descripción: ' .. desc end
  for _, f in ipairs({ versions, mods, settingsLine, situation, logLines }) do pcall(f, out) end
  return safe(table.concat(out, '\n'))
end

-- Copia el informe y lo guarda; devuelve el texto (o nil y el error).
function M.copy(desc)
  local ok, text = pcall(M.build, desc)
  if not ok then return nil, text end
  pcall(setClipboard, text)
  pcall(function() FS:directoryCreate('/settings/earthRaid', true) writeFile(M.FILE, text) end)
  return text
end

return M
