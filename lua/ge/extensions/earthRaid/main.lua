-- Earth.Raid: punto de entrada (extensión "earthRaid_main").
-- Funciona sobre la API de BeamNG.Earth (beamngEarth_api v1): propone los eventos del catálogo cercanos, publica el
-- menú (catálogo, ficha del rally, ajustes, clasificaciones) y arranca los tramos (stage.lua).
local M = {}
local TAG = 'earthRaid'
M.VERSION = '0.13.0'
M.NEEDS = { 'pose', 'gps', 'teleport', 'notify', 'events', 'options' }
M.INDEX = '/earthRaid/index.json'
-- Más paquetes de eventos: carpetas con su index.json (mismo formato) dentro del mod o en la carpeta del jugador, y
-- rutas propias en KML. Los paquetes del jugador pisan a los del mod con el mismo id.
M.PACK_DIRS = { '/earthRaid/packs/', '/settings/earthRaid/packs/', '/settings/earthRaid/packs/imported/',
  '/settings/earthRaid/packs/online/' }   -- (4-dic) online: los rallies instalados desde Earth.Raid Online
M.IMPORT_DIR = '/settings/earthRaid/import/'
M.SERVICE_TELEPORT_M = 2000 -- rally completo: más lejos que esto de la asistencia, se empieza allí
M.CHECK_S = 5              -- cada cuánto se mira la zona
M.LEAVE_FACTOR = 1.5       -- un evento descartado o ya propuesto se olvida al alejarse a radio x esto
M.TELEPORT_OVER_M = 60000  -- más lejos que esto de la salida: accept() teletransporta en vez de poner el GPS

local catalog = require('earthRaid/catalog')
local clean = require('earthRaid/clean')
local dressing = require('earthRaid/dressing')
local loader = require('earthRaid/loader')
local servicepark = require('earthRaid/servicepark')
local props = require('earthRaid/props')
local geo = require('earthRaid/geo')
local stage = require('earthRaid/stage')
local rally = require('earthRaid/rally')
local importer = require('earthRaid/importer')
local mpevent = require('earthRaid/mpevent')   -- (5-dic) eventos online en BeamMP (plugin EarthRaidEvents)
local online = require('earthRaid/online')   -- (4-dic) Earth.Raid Online: el companion (F1)
M.HUD_APP = 'EarthRaidHud'

local S = { index = nil, earth = false, reason = 'not checked', timer = 0, opts = {},
  proposal = nil,          -- { event, stage, stageM, boxM } lo que se ofrece ahora
  seen = {},               -- id -> true: ya propuesto en esta visita a la zona
  loaded = {} }            -- id -> el evento completo (tramos con su trazado)

local function api() return rawget(_G, 'beamngEarth_api') end

local function spanish()
  local ok, l = pcall(function() return Lua:getSelectedLanguage() end)
  return ok and type(l) == 'string' and l:sub(1, 2):lower() == 'es'
end

local function km(m)
  if S.opts.units == 'mi' then return ('%.1f mi'):format(m / 1609.344) end
  return ('%.1f km'):format(m / 1000)
end

function M.checkEarth()
  local a = api()
  if not a then return false, 'BeamNG.Earth is not installed' end
  local ok, major = pcall(a.version)
  if not ok or major ~= 1 then return false, 'BeamNG.Earth modding API v1 is required' end
  for _, n in ipairs(M.NEEDS) do
    if not a.has(n) then return false, 'BeamNG.Earth is too old (API feature "' .. n .. '" missing)' end
  end
  return true
end

local function readOptions()
  local a = api()
  if not (a and a.addonOptions) then return end
  for _, id in ipairs({ 'earth-raid', 'raid-earth', 'earth_raid' }) do
    local ok, o = pcall(a.addonOptions, id)
    if ok and type(o) == 'table' and next(o) ~= nil then S.opts = o return end
  end
end

local function refresh()
  local ok, why = M.checkEarth()
  S.earth, S.reason = ok, why or 'ok'
  if ok then readOptions() end
end

local settings = require('earthRaid/settings')
local guide = require('earthRaid/guide')
local function radiusM() return (tonumber(settings.get().radiusKm) or tonumber(S.opts.searchKm) or 50) * 1000 end

-- Un paquete: su index.json; cada evento recuerda su carpeta (para su archivo y su logo) y de qué paquete viene
-- (26-nov) Un paquete del jugador (/settings/...) con el mismo id que uno que trae el mod NO lo pisa: el 23-nov una
-- reimportación (importAll(true)) regeneró en el PC Trans Sierra Nevada desde su KML antiguo y el catálogo perdió el
-- logo nuevo y el resumen a 6 sectores. El del mod es el revisado; el del jugador se ignora (queda en el registro).
local function addPack(byId, order, base, pack, shipped)
  local data = jsonReadFile(base .. 'index.json')
  if type(data) ~= 'table' or type(data.events) ~= 'table' then return 0 end
  local fromMod = base:sub(1, 11) == '/earthRaid/'
  for _, e in ipairs(data.events) do
    if type(e) == 'table' and e.id and e.file and shipped and not fromMod and shipped[e.id] then
      log('I', TAG, ('pack %s: %s ya viene en el mod, se usa el del mod'):format(base, tostring(e.id)))
    elseif type(e) == 'table' and e.id and e.file then
      if shipped and fromMod then shipped[e.id] = true end
      e._base, e._pack = base, data.name or pack or base
      if not byId[e.id] then order[#order + 1] = e.id end
      byId[e.id] = e
    end
  end
  return #data.events
end

-- ---- importación: la carpeta M.IMPORT_DIR ------------------------------------------------------------------------------
-- Cada subcarpeta es un evento (uno o varios archivos de ruta, su logo y event.json con los datos); cada archivo de ruta
-- suelto en la carpeta también (con su logo y sus datos al lado: nombre.png, nombre.event.json). Se convierte a un
-- paquete en M.IMPORTED_DIR (solo cuando cambia algo) y el catálogo lo lee como los demás.
M.IMPORTED_DIR = '/settings/earthRaid/packs/imported/'
M.ROUTE_EXT = { kml = true, kmz = true, gpx = true, geojson = true, json = true, osm = true }
M.LOGO_EXT = { png = true, jpg = true, jpeg = true, svg = true, webp = true }
S.imports = {}

local function ext(f) return (tostring(f):match('%.([%w]+)$') or ''):lower() end
local function baseName(f) return (tostring(f):match('([^/]+)$') or f) end
local function stem(f) return (baseName(f):gsub('%.[%w]+$', '')) end

-- el texto de un archivo de ruta (un KMZ se abre con el lector de zip del juego: su primer .kml)
local function routeText(f)
  if ext(f) == 'kmz' then
    local zip = ZipArchive and ZipArchive()
    if not (zip and zip:openArchiveName(f, 'r')) then return nil, 'KMZ: no se pudo abrir' end
    local text
    for idx, name in pairs(zip:getFileList() or {}) do
      if type(name) == 'string' and name:lower():match('%.kml$') then text = zip:readFileEntryByIdx(idx) break end
    end
    zip:close()
    if not text then return nil, 'KMZ sin KML dentro' end
    return text
  end
  return readFile(f)
end

M.IMPORT_MAX_BYTES = 25 * 1024 * 1024
M.GRID_BACK_M = 5           -- circuito: el coche aparece a esto de la línea de salida (la pole)
local function readRoute(f)
  -- un archivo enorme no es una ruta (y leerlo entero colgaría el juego)
  local okS, st = pcall(function() return FS:stat(f) end)
  if okS and type(st) == 'table' and tonumber(st.filesize) and st.filesize > M.IMPORT_MAX_BYTES then
    return nil, 'archivo demasiado grande (más de 25 MB)'
  end
  local text, err = routeText(f)
  if not text then return nil, err end
  if #text > M.IMPORT_MAX_BYTES then return nil, 'archivo demasiado grande (más de 25 MB)' end
  local e = ext(f)
  if e == 'kml' or e == 'kmz' then return importer.readKml(text) end
  if e == 'gpx' then return importer.readGpx(text) end
  if e == 'osm' then return importer.readOsm(text) end
  if e == 'geojson' or e == 'json' then return importer.readGeojson(text, jsonDecode) end
  return nil, 'formato no reconocido'
end

-- las fuentes de la carpeta de importación: { key, dir, files = {...}, logo, metaFile, sig }
local function scanImports()
  local out = {}
  local root = M.IMPORT_DIR
  local okD, dirs = pcall(function() return FS:findFiles(root, '*', 0, false, true) end)
  local function sigOf(files)
    local parts = {}
    for _, f in ipairs(files) do
      local ok, st = pcall(function() return FS:stat(f) end)
      parts[#parts + 1] = baseName(f) .. ':' .. tostring(ok and type(st) == 'table' and st.filesize or '?') .. ':' ..
        tostring(ok and type(st) == 'table' and st.modtime or '?')
    end
    table.sort(parts)
    return table.concat(parts, '|')
  end
  for _, d in ipairs(okD and dirs or {}) do
    if FS:directoryExists(d) then
      local src = { key = baseName(d:gsub('/$', '')), dir = d:gsub('/?$', '/'), files = {} }
      local all = FS:findFiles(src.dir, '*', 0, false, false) or {}
      for _, f in ipairs(all) do
        local e = ext(f)
        if baseName(f):lower() == 'event.json' then src.metaFile = f
        elseif M.ROUTE_EXT[e] then src.files[#src.files + 1] = f
        elseif M.LOGO_EXT[e] and not src.logo then src.logo = f end
      end
      table.sort(src.files)
      src.metaFile = src.metaFile or (src.dir .. 'event.json')
      if #src.files > 0 then
        local sigFiles = {}
        for _, f in ipairs(src.files) do sigFiles[#sigFiles + 1] = f end
        if FS:fileExists(src.metaFile) then sigFiles[#sigFiles + 1] = src.metaFile end
        if src.logo then sigFiles[#sigFiles + 1] = src.logo end
        src.sig = sigOf(sigFiles)
        out[#out + 1] = src
      end
    end
  end
  local loose = FS:findFiles(root, '*', 0, false, false) or {}
  for _, f in ipairs(loose) do
    local e = ext(f)
    if M.ROUTE_EXT[e] and not baseName(f):lower():match('%.event%.json$') then
      local st = stem(f)
      local src = { key = st, dir = root, files = { f }, metaFile = root .. st .. '.event.json' }
      for le in pairs(M.LOGO_EXT) do if FS:fileExists(root .. st .. '.' .. le) then src.logo = root .. st .. '.' .. le end end
      local sigFiles = { f }
      if FS:fileExists(src.metaFile) then sigFiles[#sigFiles + 1] = src.metaFile end
      if src.logo then sigFiles[#sigFiles + 1] = src.logo end
      src.sig = sigOf(sigFiles)
      out[#out + 1] = src
    end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- Convierte una fuente en paquete (si cambió o force). Devuelve el informe para el menú.
local function importOne(src, force)
  local id = 'imp-' .. importer.slug(src.key)
  local packDir = M.IMPORTED_DIR .. id .. '/'
  local info = { key = src.key, id = id, dir = src.dir, files = {}, logo = src.logo, metaFile = src.metaFile }
  for _, f in ipairs(src.files) do info.files[#info.files + 1] = baseName(f) end
  local meta = FS:fileExists(src.metaFile) and jsonReadFile(src.metaFile) or nil
  info.meta = type(meta) == 'table' and meta or {}
  local old = jsonReadFile(packDir .. 'index.json')
  if not force and type(old) == 'table' and old.importSig == src.sig and old.events and old.events[1] then
    info.status, info.event = 'ok', old.events[1]
    info.report = old.report
    return info
  end
  local sources = {}
  for _, f in ipairs(src.files) do
    local okR, r, err = pcall(readRoute, f)
    if okR and r then sources[#sources + 1] = r
    else
      info.status, info.error = 'error', baseName(f) .. ': ' .. tostring(okR and err or r)
      return info
    end
  end
  local okB, ev, entry, report = pcall(importer.build, sources, id, info.meta)
  if not okB or not ev then
    info.status, info.error = 'error', tostring(okB and entry or ev)
    return info
  end
  -- (23-nov) ajustes a mano por tramo (event.json: stageOverrides = { [idTramo] = { afterPts = {{lat,lon}, ...} } }); no se
  -- pierden al reimportar el KML
  if type(info.meta.stageOverrides) == 'table' then
    for _, st in ipairs(ev.stages or {}) do
      local ov = info.meta.stageOverrides[st.id]
      if type(ov) == 'table' then for k, v in pairs(ov) do st[k] = v end end
    end
  end
  -- lo que no dice el jugador, deducido del archivo
  local guess = importer.guessMeta(ev, entry)
  entry.short = entry.short or guess.short
  entry.type = info.meta.type or guess.type
  entry.championship = entry.championship or guess.championship
  if src.logo then
    -- el logo se copia junto al paquete (el menú lo carga de ahí)
    local data = readFile(src.logo)
    if data then
      local lname = 'logo.' .. ext(src.logo)
      if writeFile(packDir .. lname, data) then entry.logo = lname end
    end
  end
  entry.file = 'events/' .. id .. '.json'
  ev.logo, ev.short, ev.championship = entry.logo, entry.short, entry.championship
  jsonWriteFile(packDir .. entry.file, ev, false)
  jsonWriteFile(packDir .. 'index.json', { format = 1, name = 'import', importSig = src.sig, importKey = src.key,
    report = report, events = { entry } }, true)
  info.status, info.event, info.report = 'new', entry, report
  log('I', TAG, ('import %s: %d stages, %d liaisons, %d points'):format(src.key, report.stages or 0, report.liaisons or 0,
    report.eventPoints or 0))
  return info
end

function M.importAll(force)
  local list = {}
  local okS, srcs = pcall(scanImports)
  if not okS then log('W', TAG, 'import scan: ' .. tostring(srcs)) srcs = {} end
  for _, src in ipairs(srcs) do
    local ok, info = pcall(importOne, src, force)
    if ok then list[#list + 1] = info else list[#list + 1] = { key = src.key, status = 'error', error = tostring(info) } end
  end
  S.imports = list
  return list
end

-- Tramos retirados provisionalmente (earthRaid/disabled.json: evento -> tramo -> motivo), además de los `disabled` del
-- propio archivo del evento: valen aunque el paquete importado se regenere
local function isDisabled(evId, st)
  if st.disabled then return true end
  S.disabledMap = S.disabledMap or jsonReadFile('/earthRaid/disabled.json') or {}
  local m = S.disabledMap[evId]
  return type(m) == 'table' and m[st.id] ~= nil
end

-- (8-dic, el usuario: «los tramos inconducibles o sin carretera los marcamos como en obras y dejamos que conduzcan bajo
-- su propio riesgo; si algún día BeamNG.Earth los arregla, solo hay que desmarcarlos») earthRaid/construction.json:
-- evento -> tramo -> motivo. El tramo se puede correr; la ficha y la pantalla de salida avisan. MARK:construction
function M.constructionOf(evId, stId)
  S.constructionMap = S.constructionMap or jsonReadFile('/earthRaid/construction.json') or {}
  local m = S.constructionMap[evId]
  local r = type(m) == 'table' and m[stId] or nil
  return type(r) == 'string' and r or nil
end

function M.loadIndex()
  S.disabledMap = nil
  S.constructionMap = nil
  local byId, order, shipped = {}, {}, {}
  S.loaded = {}
  addPack(byId, order, '/earthRaid/', 'base', shipped)
  -- (24-nov) La lista de paquetes del mod va escrita en el índice base (`packs`): con el mod instalado como .zip (Add-ons de
  -- BeamNG.Earth) el catálogo salía vacío porque FS:findFiles no devolvía las carpetas. Los del jugador, abajo, pisan a estos.
  local base0 = jsonReadFile(M.INDEX)
  for _, name in ipairs(type(base0) == 'table' and type(base0.packs) == 'table' and base0.packs or {}) do
    if type(name) == 'string' then addPack(byId, order, '/earthRaid/packs/' .. name .. '/', name, shipped) end
  end
  for _, dir in ipairs(M.PACK_DIRS) do
    local ok, files = pcall(function() return FS:findFiles(dir, 'index.json', 1, false, false) end)
    table.sort(ok and files or {})
    for _, f in ipairs(ok and files or {}) do
      local base = f:gsub('index%.json$', '')
      addPack(byId, order, base, base:match('([^/]+)/$'), shipped)
    end
  end
  pcall(M.importAll, false)
  local imported = #(S.imports or {})
  local events = {}
  for _, id in ipairs(order) do events[#events + 1] = byId[id] end
  -- tramos retirados del paquete (disabled): también fuera de las fichas y los recuentos, no solo del rally
  for _, ev in ipairs(events) do
    local kept, dropped, km, n = {}, false, 0, 0
    for _, st in ipairs(type(ev.stages) == 'table' and ev.stages or {}) do
      if isDisabled(ev.id, st) then dropped = true
      else kept[#kept + 1] = st if st.kind == 'ss' then km, n = km + (tonumber(st.km) or 0) * math.max(1, type(st.runs) == 'table' and #st.runs or 1), n + 1 end end
    end
    if dropped then ev.stages, ev.stageCount, ev.stageKm = kept, n, math.floor(km * 10 + 0.5) / 10 end
  end
  S.index = { events = events }
  if M.refreshPois then M.refreshPois() end   -- (F2c) el mapa grande y las actividades cercanas, al día
  log('I', TAG, ('catalogue: %d event(s), %d imported'):format(#events, imported))
  return #events
end

-- El evento completo (con los trazados), leído una vez
-- todos los eventos del índice (para la auditoría)
function M.events()
  if not S.index then M.loadIndex() end
  return S.index and S.index.events or {}
end
-- (9-dic, el usuario: la descripción de Montecarlo salía con los dos idiomas y las llaves) un texto con idiomas
-- ({ en = ..., es = ... }) se entrega ya en el idioma del juego. MARK:loc-text
function M.locText(v)
  if type(v) ~= 'table' then return v end
  local es = false
  pcall(function() es = tostring(Lua:getSelectedLanguage() or ''):lower():sub(1, 2) == 'es' end)
  return v[es and 'es' or 'en'] or v.es or v.en
end
function M.event(id)
  if S.loaded[id] then return S.loaded[id] end
  for _, e in ipairs(S.index and S.index.events or {}) do
    if e.id == id then
      local data = jsonReadFile((e._base or '/earthRaid/') .. e.file)
      if type(data) == 'table' then
        -- la carpeta del paquete y el logo de la entrada del catálogo (para la pantalla de carga)
        data._base = data._base or e._base or '/earthRaid/'
        data.logo = data.logo or e.logo
        data.description = M.locText(data.description or e.description)
        -- tramos retirados del paquete (disabled: superespeciales sobre explanadas que el mapa no tiene como
        -- carretera; no cumplen la norma de las líneas en la calzada)
        if type(data.stages) == 'table' then
          local keep = {}
          for _, st in ipairs(data.stages) do if not isDisabled(id, st) then keep[#keep + 1] = st end end
          data.stages = keep
        end
        S.loaded[id] = data
      end
      return S.loaded[id]
    end
  end
end

-- Los eventos cerca de un punto (para probar sin el mundo): catalog.nearby
function M.nearby(lat, lon, radiusKm)
  if not S.index then M.loadIndex() end
  return catalog.nearby(S.index, lat, lon, (tonumber(radiusKm) or radiusM() / 1000) * 1000)
end

local function proposalText(p)
  local e, st = p.event, p.stage
  if spanish() then
    local t = ('Earth.Raid: %s en esta zona (%d tramos, %s cronometrados).'):format(e.name, e.stageCount or 0, km((e.stageKm or 0) * 1000))
    if st then t = t .. (' Tramo más cercano: %s (%s), salida a %s.'):format(st.title, km(st.km * 1000), km(p.stageM)) end
    return t .. ' Esc → Earth.Raid para verlo.'
  end
  local t = ('Earth.Raid: %s is in this area (%d stages, %s timed).'):format(e.name, e.stageCount or 0, km((e.stageKm or 0) * 1000))
  if st then t = t .. (' Nearest stage: %s (%s), start %s away.'):format(st.title, km(st.km * 1000), km(p.stageM)) end
  return t .. ' Esc → Earth.Raid to see it.'
end

-- Un mensaje en pantalla con categoría propia (otro mensaje del juego no lo pisa) y el tiempo pedido
function M.toast(text, seconds)
  local ok = pcall(function() guihooks.trigger('Message', { ttl = seconds or 8, msg = text, category = 'earthRaid', icon = 'flag' }) end)
  if not ok then local a = api() if a and a.notify then pcall(a.notify, text, seconds or 8) end end
end

local function publish()
  local p = S.proposal
  guihooks.trigger('EarthRaidProposal', p and { id = p.event.id, name = p.event.name, type = p.event.type,
    surface = p.event.surface, stageCount = p.event.stageCount, stageKm = p.event.stageKm, boxM = p.boxM,
    stage = p.stage and { id = p.stage.id, title = p.stage.title, km = p.stage.km, distM = p.stageM } or nil,
    stages = p.event.stages, text = proposalText(p) } or {})
end

local function propose(p)
  S.proposal = p
  S.seen[p.event.id] = true
  local text = proposalText(p)
  log('I', TAG, 'proposal: ' .. text)
  M.toast(text, 20)
  publish()
  M.publishState()
end

-- Mira la zona del jugador: propone el evento más cercano que aún no se haya ofrecido. force: olvida lo ya ofrecido.
function M.check(force)
  local a = api()
  if not (S.earth and a and a.ready and a.ready()) then return nil end
  if S.opts.propose == 'off' and not force then return nil end
  if not S.index then M.loadIndex() end
  local lat, lon = a.position()
  if not lat then return nil end
  if force then S.seen = {} end
  local r = radiusM()
  -- lo ya visto se olvida al salir de la zona
  for id in pairs(S.seen) do
    for _, e in ipairs(S.index.events) do
      if e.id == id and catalog.distToBox(lat, lon, e.bbox) > r * M.LEAVE_FACTOR then
        S.seen[id] = nil
        if S.proposal and S.proposal.event.id == id then S.proposal = nil publish() end
      end
    end
  end
  local list = catalog.nearby(S.index, lat, lon, r)
  for _, p in ipairs(list) do
    if not S.seen[p.event.id] then propose(p) return p end
  end
  -- la propuesta en pie sigue al día (el tramo más cercano cambia al moverse)
  if S.proposal then
    for _, p in ipairs(list) do
      if p.event.id == S.proposal.event.id then S.proposal = p end
    end
  end
  return nil
end

-- Aceptar: el GPS a la salida del tramo (stageId, o el más cercano); teletransporte si está muy lejos o mode == 'teleport'
function M.accept(stageId, mode)
  local p, a = S.proposal, api()
  if not (p and a) then return false, 'nothing proposed' end
  local st = p.stage
  if stageId then
    for _, s in ipairs(p.event.stages or {}) do if s.id == stageId then st = s end end
  end
  if not st then return false, 'no stage' end
  local lat, lon = a.position()
  local d = lat and catalog.dist(lat, lon, st.start[1], st.start[2]) or 0
  local label = p.event.name .. ' - ' .. st.title
  S.target = { eventId = p.event.id, stageId = st.id }
  if mode == 'teleport' or (mode ~= 'gps' and d > M.TELEPORT_OVER_M) then
    return a.teleport(st.start[1], st.start[2], label)
  end
  local ok, err = a.gpsSet(st.start[1], st.start[2], label)
  if ok then M.toast((spanish() and 'GPS a la salida de ' or 'GPS set to the start of ') .. st.title, 6) end
  return ok, err
end

function M.dismiss()
  if not S.proposal then return end
  S.proposal = nil
  publish()
end

function M.status()
  return { version = M.VERSION, earth = S.earth, reason = S.reason, events = S.index and #S.index.events or 0,
    proposal = S.proposal and S.proposal.event.id or nil, stage = S.proposal and S.proposal.stage and S.proposal.stage.id or nil,
    target = S.target }
end

-- ---- el menú (ui/ui-vue/mods/earthRaid): Lua publica el modelo entero con 'EarthRaidState' -------------------------

M.OUTLINE_PTS = 140        -- puntos por tramo en el dibujo del menú
M.NATIVE_VISUAL = 'RallyVisualPacenotes'
M.NOTES_TOP = '13.2%'        -- donde estaba la ventana de la cámara del reloj (la misma altura que en el juego)
local U = { open = false, q = '', sel = nil, filters = { country = '', type = '', category = '', surface = '', status = '', near = '' } }

-- categorías de un evento: los campeonatos de su "championship" ("ERC · S-CER" -> ERC, S-CER)
local function categories(ev)
  local out = {}
  for raw in tostring(ev.championship or ''):gsub('·', ','):gmatch('[^,/;]+') do
    local c = raw:gsub('^%s+', ''):gsub('%s+$', '')
    if c ~= '' then out[#out + 1] = c end
  end
  return out
end

local function outline(path)
  local n = #path
  if n <= M.OUTLINE_PTS then return path end
  local out, step = {}, (n - 1) / (M.OUTLINE_PTS - 1)
  for i = 0, M.OUTLINE_PTS - 1 do out[#out + 1] = path[math.floor(i * step + 0.5) + 1] end
  return out
end

local function lower(s) return tostring(s or ''):lower() end

local function matches(ev, q)
  if q == '' then return true end
  for _, f in ipairs({ ev.name, ev.short, ev.city, ev.region, ev.country, ev.countryName, ev.championship, ev.organizer }) do
    if lower(f):find(q, 1, true) then return true end
  end
  for _, s in ipairs(ev.stages or {}) do
    if lower(s.title):find(q, 1, true) then return true end
  end
  return false
end

-- 'live' (en curso), 'upcoming' (próximo), 'past' (celebrado), según sus fechas
local function statusOf(ev)
  local a, b = tostring(ev.dates or ''):match('(%d+%-%d+%-%d+)/(%d+%-%d+%-%d+)')
  if not a then return 'past' end
  local today = os.date('%Y-%m-%d')
  if today < a then return 'upcoming' end
  if today > b then return 'past' end
  return 'live'
end

local function eventCard(ev, lat, lon)
  local d = lat and type(ev.bbox) == 'table' and catalog.distToBox(lat, lon, ev.bbox) or nil
  return { id = ev.id, name = ev.name, short = ev.short, type = ev.type or 'rally', surface = ev.surface,
    surfacePct = ev.surfacePct, dates = ev.dates, country = ev.country and tostring(ev.country):lower() or nil,
    city = ev.city, region = ev.region, championship = ev.championship, categories = categories(ev),
    organizer = ev.organizer, logo = ev.logo and ((ev._base or '/earthRaid/') .. ev.logo) or nil,
    description = M.locText(ev.description), stageCount = ev.stageCount, stageKm = ev.stageKmOfficial or ev.stageKm,
    totalKm = ev.totalKmOfficial, boxM = d, near = d ~= nil and d <= radiusM(), status = statusOf(ev),
    stages = ev.stages, source = ev.source, link = ev.link, pack = ev._pack, custom = ev._pack == 'import' and (ev.type == 'custom' or not ev.dates) }
end

-- Mods recomendados para una mejor experiencia (README). Si el jugador los tiene descargados pero desactivados, se
-- activan al cargar Earth.Raid (petición del usuario, 17-nov), salvo que lo apague en Ajustes (recModsAuto).
M.RECOMMENDED = {
  { id = 'racingline', name = 'Racing Line Mod', match = { 'racingline', 'racing_line' },
    url = 'https://www.beamng.com/resources/racing-line-mod.39806/' },
  { id = 'hotw', name = 'Hands on the Wheel', match = { 'hotw', 'handsonthewheel', 'hands_on_the_wheel' },
    url = 'https://www.beamng.com/threads/hands-on-the-wheel-driver-immersion-mod-beta-0-5-0.111759/' },
  { id = 'envyffb', name = 'EnvyFFB', match = { 'envyffb' },
    url = 'https://www.beamng.com/resources/envyffb-drift-force-feedback.40147/' },
  { id = 'headlights', name = 'Realistic Headlights & Fogs V2', match = { 'realisticheadlights', 'realistic_headlights' },
    url = 'https://www.beamng.com/resources/realistic-headlights-fogs-v2.38672/' },
  { id = 'smokedust', name = 'Smoke Dust FX', match = { 'smokedustfx', 'smoke_dust', 'smokedust' },
    url = 'https://www.beamng.com/resources/smoke-dust-fx.39628/' },
  -- (13-dic) la nieve: si está activo, los tramos de nieve usan la suya y apagan la del mod y la de BeamNG.Earth
  -- (winter.lua, MARK:snow-anywhere-yield). No se activa solo: nieva en todos los mapas. No se incluye ni se copia
  -- (CC BY-NC-ND): solo el enlace.
  { id = 'snowanywhere', name = 'Snow Anywhere', match = { 'snowanywhere', 'snow_anywhere' }, noAuto = true,
    url = 'https://www.beamng.com/resources/snow-anywhere.40297/' },
}

local function modsDb()
  local ok, db = pcall(function() return core_modmanager.getMods() end)
  return ok and type(db) == 'table' and db or {}
end

-- estado de cada recomendado: installed (descargado), active, modname
function M.recommendedState()
  local db = modsDb()
  local out = {}
  for _, r in ipairs(M.RECOMMENDED) do
    local e = { id = r.id, name = r.name, url = r.url, installed = false, active = false, noAuto = r.noAuto }
    for name, m in pairs(db) do
      local n = (tostring(name) .. ' ' .. tostring(m.fullpath or '')):lower():gsub('[%s%-%.]', '')
      for _, pat in ipairs(r.match) do
        if n:find(pat, 1, true) then
          e.installed = true
          e.modname = e.modname or name
          if m.active then e.active = true e.modname = name end
        end
      end
    end
    out[#out + 1] = e
  end
  return out
end

-- activa los recomendados que están descargados y desactivados
function M.enableRecommended()
  local done = {}
  for _, e in ipairs(M.recommendedState()) do
    if e.installed and not e.active and e.modname and not e.noAuto then
      local ok = pcall(core_modmanager.activateMod, e.modname)
      if ok then done[#done + 1] = e.name end
    end
  end
  if #done > 0 then
    log('I', TAG, 'recommended mods enabled: ' .. table.concat(done, ', '))
    M.toast((spanish() and 'Earth.Raid activó los mods recomendados: ' or 'Earth.Raid enabled the recommended mods: ')
      .. table.concat(done, ', '), 8)
  end
  return done
end

-- (20-nov) Los copilotos que vienen como mods aparte (earth_raid_voice_*: el de voz real y el zip antiguo de la voz en
-- español) se quedaban desactivados: al arrancar, el gestor de mods dejaba apagados todos los mods salvo los
-- recomendados, que Earth.Raid reactiva, y los copilotos desaparecían del selector. Se reactivan igual.
function M.enableVoiceMods()
  local done = {}
  for name, m in pairs(modsDb()) do
    if tostring(name):lower():find('^earth_raid_voice') and not m.active then
      if pcall(core_modmanager.activateMod, name) then done[#done + 1] = tostring(name) end
    end
  end
  if #done > 0 then log('I', TAG, 'voice mods enabled: ' .. table.concat(done, ', ')) end
  return done
end

function M.hasHotw()
  for _, e in ipairs(M.recommendedState()) do if e.id == 'hotw' then return e.active end end
  return false
end

local function buildModel()
  if not S.index then M.loadIndex() end
  local a = api()
  local lat, lon
  -- (9-dic, probador: «el botón de iniciar sale en gris») la posición solo se mandaba con a.ready() (app conectada y
  -- terreno cargado) en el instante de abrir el menú, y el menú no se refrescaba: si se abría un poco antes, Iniciar y
  -- Rally completo quedaban grises para siempre. Ahora la posición va en cuanto Earth la conoce (el viaje/carga ya
  -- esperan por su cuenta) y waitWhy dice qué falta cuando no la hay. MARK:start-grey-fix
  local waitWhy
  if S.earth and a then
    pcall(function() lat, lon = a.position() end)
    if not lat then
      local okW, inW = pcall(a.inWorld)
      local okC, con = pcall(a.connected)
      if okW and inW == false then waitWhy = 'world'
      elseif okC and con == false then waitWhy = 'app'
      else waitWhy = 'loading' end
    end
  else waitWhy = 'earth' end
  S.uiHadPos = lat ~= nil
  local st = stage.state()
  local rs = rally.state()
  local m = { earth = S.earth, reason = S.reason, version = M.VERSION, lang = spanish() and 'es' or 'en',
    units = S.opts.units == 'mi' and 'mi' or 'km', q = U.q, filters = U.filters, radiusKm = radiusM() / 1000,
    stageActive = st and { eventId = st.eventId, stageId = st.stageId, phase = st.phase, title = st.title } or nil,
    rallyActive = rally.active() and (function() local R = rally.state() return { eventId = R.ev and R.ev.id, name = R.ev and R.ev.name, idx = R.idx } end)() or nil,
    rallyActive = rs and { eventId = rs.ev.id, phase = rs.phase, idx = rs.idx, count = #rs.it.items,
      label = rs.it.items[rs.idx] and rs.it.items[rs.idx].label or nil } or nil,
    pos = lat and { lat = lat, lon = lon } or nil, waitWhy = waitWhy, proposalId = S.proposal and S.proposal.event.id or nil,
    target = S.target, events = {}, total = #S.index.events,
    facets = { country = {}, type = {}, category = {}, surface = {}, status = {} },
    settings = settings.get(), voicepacks = settings.voicepacks(), today = os.date('%Y-%m-%d'), online = M.onlineModel(),
    racingLineMod = guide.racingLineAvailable(), hotwMod = M.hasHotw(), recMods = M.recommendedState(),
    earthMap3d = rawget(_G, 'beamngEarth_map3d') ~= nil and type(beamngEarth_map3d.flyTo) == 'function',
    importDir = M.IMPORT_DIR, packDirs = M.PACK_DIRS, imports = U.importOpen and M.importsModel() or nil,
    busy = M.busy(), importOpen = U.importOpen or false, pre = S.pre and { kind = S.pre.kind, eventId = S.pre.eventId, stageId = S.pre.stageId, reverse = S.pre.reverse,
      circuit = S.pre.circuit, laps = S.pre.laps, lapKm = S.pre.lapKm, maxLaps = stage.MAX_LAPS } or nil }
  local q = lower(U.q)
  local seen = { country = {}, type = {}, category = {}, surface = {}, status = {} }
  local f = U.filters
  local function inCats(card, c)
    for _, x in ipairs(card.categories) do if x == c then return true end end
    return false
  end
  for _, ev in ipairs(S.index.events) do
    local card = eventCard(ev, lat, lon)
    for k in pairs(seen) do
      local vals = k == 'category' and card.categories or { card[k] }
      for _, v in ipairs(vals) do
        if v and not seen[k][v] then seen[k][v] = true table.insert(m.facets[k], v) end
      end
    end
    local pass = matches(ev, q) and (f.country == '' or card.country == f.country) and (f.type == '' or card.type == f.type)
      and (f.category == '' or inCats(card, f.category))
      and (f.surface == '' or card.surface == f.surface) and (f.status == '' or card.status == f.status)
      and (f.near == '' or card.near)
    if pass then m.events[#m.events + 1] = card end
  end
  for k in pairs(m.facets) do table.sort(m.facets[k]) end
  -- cerca de ti primero, del más cercano al más lejano; luego en curso, próximos (por fecha) y el resto
  local rank = { live = 1, upcoming = 2, past = 3 }
  table.sort(m.events, function(x, y)
    if x.near ~= y.near then return x.near end
    if x.near and y.near and x.boxM ~= y.boxM then return x.boxM < y.boxM end
    if rank[x.status] ~= rank[y.status] then return rank[x.status] < rank[y.status] end
    if x.dates ~= y.dates then return tostring(x.dates) > tostring(y.dates) end
    return x.name < y.name
  end)
  local full = U.sel and M.event(U.sel)
  if full then
    local card
    for _, ev in ipairs(S.index.events) do if ev.id == full.id then card = eventCard(ev, lat, lon) end end
    local sel = card or { id = full.id, name = full.name }
    sel.bbox, sel.points, sel.stages, sel.liaisonKm, sel.liaisonCount = full.bbox, full.points or {}, {}, 0, #(full.liaisons or {})
    for _, l in ipairs(full.liaisons or {}) do sel.liaisonKm = sel.liaisonKm + (l.lengthM or 0) / 1000 end
    local results = stage.results()
    local n = 0
    for _, s in ipairs(full.stages or {}) do if s.kind == 'ss' then n = n + 1 end end
    for _, s in ipairs(full.stages or {}) do
      local r = results[full.id .. '/' .. s.id] or {}
      local cp = s.path and clean.stage(s) or {}
      sel.stages[#sel.stages + 1] = { id = s.id, kind = s.kind, title = s.title, runs = s.runs or {}, road = s.road,
        surface = s.surface or full.surface, best = r.best, tries = r.runs or 0, attempts = r.attempts or {},
        km = clean.length(cp) / 1000, hazards = s.hazards or {}, start = s.start, finish = s.finish,
        distM = lat and catalog.dist(lat, lon, s.start[1], s.start[2]) or nil, outline = outline(cp),
        hasReverse = M.hasReverse(full, s), circuit = stage.isCircuit(s), construction = M.constructionOf(full.id, s.id) }
    end
    sel.ssCount = n
    -- los enlaces, para el mapa de la ficha (línea azul discontinua)
    sel.liaisons = {}
    for _, l in ipairs(full.liaisons or {}) do
      if type(l.path) == 'table' and #l.path >= 2 then sel.liaisons[#sel.liaisons + 1] = { name = l.name, outline = outline(l.path) } end
    end
    -- el rally completo: el orden de paso y lo que se tarda (para elegir desde qué tramo empezar)
    local okI, it = pcall(rally.itinerary, full, nil, rally.LIAISON_AVG_KMH)
    if okI and it then
      sel.itinerary = {}
      local lkm, stkm = 0, 0
      for _, item in ipairs(it.items) do
        lkm = lkm + item.liaison.lengthM / 1000
        if item.stage then stkm = stkm + (item.stage.lengthM or 0) / 1000 end
        sel.itinerary[#sel.itinerary + 1] = { label = item.label, run = item.run, final = item.final,
          stageId = item.stage and item.stage.id, title = item.stage and item.stage.title or item.name,
          liaisonKm = item.liaison.lengthM / 1000, minutes = item.liaison.minutes, real = item.liaison.real }
      end
      sel.rallyKm, sel.rallyStageKm, sel.rallyLiaisonKm = lkm + stkm, stkm, lkm
      sel.hasService = it.startName ~= nil
    end
    local rr = results[full.id .. '/rally']
    sel.rallyBest = rr and rr.best or nil
    sel.rallyRuns = rr and rr.runs or 0
    m.sel = sel
  end
  return m
end

function M.publishState()
  if not (U.open or U.peek) then return end
  local ok, model = pcall(buildModel)
  if ok then guihooks.trigger('EarthRaidState', model) else log('W', TAG, 'model: ' .. tostring(model)) end
end

-- el coche quieto (la pantalla de inicio) / suelto
local function freezeCar(on)
  local v = getPlayerVehicle and getPlayerVehicle(0) or be:getPlayerVehicle(0)
  if v then pcall(function() v:queueLuaCommand('controller.setFreeze(' .. (on and 1 or 0) .. ')') end) end
end
-- (7-dic) Créditos de datos de BeamNG.Earth (texto abajo a la izquierda): BeamNG.Earth los oculta en el menú de pausa,
-- la carga y los mapas, pero no conoce nuestras pantallas (earthRaid, earthRaidStart), cuyos paneles semitransparentes
-- los dejan ver por debajo. Mientras una está abierta se apagan; al salir vuelven como estaban (su ajuste manda).
local OUR_ROUTES = { earthRaid = true, earthRaidStart = true }
local creditsHeld = nil   -- el `enabled` que tenían, mientras los tenemos apagados
local function creditsHide(on)
  local c = package.loaded['beamngEarth/credits']
  if not c then return end
  if on and creditsHeld == nil then
    creditsHeld = c.enabled
    c.enabled = false
  elseif not on and creditsHeld ~= nil then
    if c.enabled == false then c.enabled = creditsHeld end
    creditsHeld = nil
  end
end
function M.onUiChangedState(toState)
  local name = type(toState) == 'table' and (toState.name or toState.state) or toState
  pcall(creditsHide, OUR_ROUTES[tostring(name)] == true)
end

local function navigate(route)
  local r = rawget(_G, 'ui_router')
  if r and r.navigate then return pcall(r.navigate, route) end
  return pcall(function() guihooks.trigger('ChangeState', { state = route }) end)
end

function M.uiOpen()
  refresh()
  U.open = true
  if S.proposal and not U.sel then U.sel = S.proposal.event.id end
  navigate('earthRaid')
  M.publishState()
end
-- (7-dic) botón «Informe»: la ventanita del menú manda la descripción del jugador y el informe (report.lua: versiones,
-- mods, ajustes, tramo y registro, sin nombres de usuario ni correos). Siempre se copia al portapapeles y se guarda en
-- settings/earthRaid/informe.txt; con Earth.Raid Online listo y `send`, además va al servidor (lista con prioridades).
-- La respuesta vuelve a la ventanita por 'EarthRaidOnline' (phase 'report').
function M.uiBugReport(desc, send, tag)
  local es = spanish()
  desc = type(desc) == 'string' and desc:sub(1, 4000) or ''
  local text, err = require('earthRaid/report').copy(desc)
  local function out(d) d.phase = 'report' d.tag = tag guihooks.trigger('EarthRaidOnline', d) end
  if not text then return out({ error = tostring(err) }) end
  if send == true and online.model().state == 'ready' then
    local sent = online.request('report.send', { text = desc, report = text, version = M.VERSION }, function(r, e)
      if r and r.ok then out({ sent = true, id = r.id, duplicate = r.duplicate == true, priority = r.priority })
      else out({ copied = true, error = tostring(e or (r and r.error) or '?') }) end
    end)
    if sent then return end
  end
  out({ copied = true })
end

-- (9-dic, el usuario: «un atajo de teclado para abrir el informe en carrera») informe rápido sin soltar el volante:
-- marca el punto (tramo, km, posición, registro) con una descripción automática, lo guarda y, con Earth.Raid Online, lo
-- envía. Avisa con un mensaje del juego. Tecla por defecto: Ctrl+I. Luego se puede completar desde el botón «Informe».
-- MARK:quick-report
function M.quickReport()
  local es = spanish()
  local S = stage.state()
  local where = S and ('%s, km %.2f'):format(tostring(S.title or S.stageId), (S.along or 0) / 1000) or (es and 'fuera de tramo' or 'outside a stage')
  local desc = (es and 'Informe rápido en carrera: ' or 'Quick in-race report: ') .. where
  local okC, text = pcall(function() return require('earthRaid/report').copy(desc) end)
  local function say(msg) guihooks.trigger('Message', { ttl = 6, msg = msg, category = 'earthRaidReport', icon = 'bug_report' }) end
  if not (okC and text) then say(es and 'Earth.Raid: no se pudo crear el informe' or 'Earth.Raid: could not create the report') return false end
  -- copia aparte de cada marca, para no pisar la anterior
  pcall(function()
    local list = jsonReadFile('/settings/earthRaid/informes_rapidos.json') or {}
    list[#list + 1] = { t = os.date('%Y-%m-%d %H:%M:%S'), event = S and S.eventId, stage = S and S.stageId, km = S and (S.along or 0) / 1000, desc = desc }
    while #list > 200 do table.remove(list, 1) end
    jsonWriteFile('/settings/earthRaid/informes_rapidos.json', list, true)
  end)
  if online.model().state == 'ready' then
    local sent = online.request('report.send', { text = desc, report = text, version = M.VERSION }, function(r, e)
      if r and r.ok then say((es and 'Earth.Raid: informe #%s enviado (%s)' or 'Earth.Raid: report #%s sent (%s)'):format(tostring(r.id), where))
      else say((es and 'Earth.Raid: informe guardado, no enviado (%s)' or 'Earth.Raid: report saved, not sent (%s)'):format(where)) end
    end)
    if sent then return true end
  end
  say((es and 'Earth.Raid: informe guardado (%s)' or 'Earth.Raid: report saved (%s)'):format(where))
  return true
end
function M.toggleMenu() if U.open then M.uiClose() else M.uiOpen() end end
function M.uiClose() U.open = false navigate('play') end
function M.uiState() U.open = true M.publishState() end
-- el idioma del juego para la interfaz ('es' o 'en')
function M.uiLang() return spanish() and 'es' or 'en' end
-- ¿tramo o rally en marcha? (el menú de pausa abre entonces la pestaña de Earth.Raid)
function M.uiIsActive() return (stage.state() ~= nil) or rally.active() or loader.active() end
-- el estado para la pestaña del menú de pausa (sin abrir el menú)
function M.uiPeek() refresh() U.peek = true M.publishState() end
function M.uiSearch(q) U.q = type(q) == 'string' and q:sub(1, 60) or '' M.publishState() end
function M.uiFilter(key, value)
  if U.filters[key] ~= nil then U.filters[key] = type(value) == 'string' and value or '' end
  M.publishState()
end
-- (26-nov, MARK:preload-event-v1) al abrir la ficha de un evento, BeamNG.Earth descarga por adelantado (de uno en uno, en
-- segundo plano) la asistencia y, de cada tramo, el TC y la salida: al darle a Iniciar ya está en el disco
local preQ, preT = {}, 0
function M.preloadEvent(id)
  preQ = {}
  local okE, full = pcall(M.event, id)
  if not (okE and full) then return end
  local svc = rally.servicePoint and rally.servicePoint(full)
  if svc then preQ[#preQ + 1] = { svc[1], svc[2] } end
  local okO, order = pcall(rally.order, full)
  if okO and order then
    for i, o in ipairs(order) do
      if i > 6 then break end
      local okT, la, lo = pcall(rally.tcPoint, o.stage)
      if okT and la then preQ[#preQ + 1] = { la, lo } end
      local p1 = o.stage.path and o.stage.path[1]
      if p1 then preQ[#preQ + 1] = { p1[1], p1[2] } end
    end
  end
end
local function preloadPump(dt)
  if #preQ == 0 or loader.active() then return end
  preT = preT + (dt or 0)
  if preT < 1.0 then return end
  preT = 0
  local core = rawget(_G, 'beamngEarth_core')
  if not (core and type(core.preloadPlace) == 'function') then preQ = {} return end
  local p = preQ[1]
  local ok, sent = pcall(core.preloadPlace, p[1], p[2])
  if not ok or sent then table.remove(preQ, 1) end
end
function M.uiSelect(id)
  U.sel = type(id) == 'string' and id or nil
  if U.sel then pcall(M.preloadEvent, U.sel) end
  M.publishState()
end
function M.uiBack() U.sel = nil M.publishState() end
function M.uiSetSetting(key, value)
  settings.set(key, value)
  if key == 'radiusKm' then S.seen = {} end
  if key == 'online' then online.setEnabled(settings.get().online == true) end
  if key == 'country' then
    pcall(function() require('earthRaid/livery').apply(nil) end)
    if M.onlineSyncCountry then M.onlineSyncCountry() end
  end
  M.publishState()
end
-- ---- importar (menú) ----
-- lo que el menú muestra de cada fuente de la carpeta de importación
function M.importsModel()
  local out = {}
  for _, i in ipairs(S.imports or {}) do
    local ev = i.event or {}
    out[#out + 1] = { key = i.key, id = i.id, status = i.status, error = i.error, files = i.files, hasLogo = i.logo ~= nil,
      logo = ev.logo and (M.IMPORTED_DIR .. i.id .. '/' .. ev.logo) or nil, meta = i.meta or {},
      name = ev.name, stageCount = ev.stageCount, stageKm = ev.stageKm, liaisonKm = ev.liaisonKm,
      stages = ev.stages, warnings = i.report and i.report.warnings or {} }
  end
  return out
end
function M.uiOnlineRetry() online.retry() end
function M.isSpanish() return spanish() end

-- ---- (5-dic) «Ver en el mapa de BeamNG.Earth»: su mapa 3D, volando a la zona del rally --------------------------------
-- beamngEarth_map3d: enter() abre el mapa (vuela desde el coche y pausa, como el mapa grande del juego); cuando está
-- activo, flyTo(lat, lon, dist) lleva la vista al centro del rally, a una distancia en la que caben todos los tramos, y
-- setMarker marca la salida del primer tramo. Al cerrarlo, BeamNG.Earth vuelve al coche él solo. No con un tramo en marcha.
local earthMapPending = nil
function M.uiEarthMap(eventId)
  local m3 = rawget(_G, 'beamngEarth_map3d')
  local full = M.event(eventId)
  if not (m3 and m3.enter and m3.flyTo and full) then return end
  if stage.active() or (rally.active and rally.active()) then
    return M.toast(spanish() and 'Termina o cancela el tramo antes de abrir el mapa' or 'Finish or cancel the stage before opening the map', 5)
  end
  local la1, lo1, la2, lo2 = 90, 180, -90, -180
  local first = nil
  for _, s0 in ipairs(full.stages or {}) do
    for _, p in ipairs(type(s0.path) == 'table' and s0.path or {}) do
      local la, lo = tonumber(p[1]), tonumber(p[2])
      if la and lo then
        la1, lo1, la2, lo2 = math.min(la1, la), math.min(lo1, lo), math.max(la2, la), math.max(lo2, lo)
        first = first or { la, lo }
      end
    end
  end
  if not first then return end
  local cla, clo = (la1 + la2) / 2, (lo1 + lo2) / 2
  local ns = (la2 - la1) * 111195
  local ew = (lo2 - lo1) * 111195 * math.cos(math.rad(cla))
  local dist = math.max(3000, math.min(150000, math.sqrt(ns * ns + ew * ew) * 1.1))
  earthMapPending = { lat = cla, lon = clo, dist = dist, mlat = first[1], mlon = first[2], until_ = os.clock() + 20 }
  M.uiClose()
  if not (m3.isActive and m3.isActive()) then pcall(m3.enter) end
end
local function earthMapTick()
  if not earthMapPending then return end
  local m3 = rawget(_G, 'beamngEarth_map3d')
  if not m3 or os.clock() > earthMapPending.until_ then earthMapPending = nil return end
  if m3.isActive and m3.isActive() and not (m3.isTransitioning and m3.isTransitioning()) then
    local p = earthMapPending
    earthMapPending = nil
    pcall(m3.setMarker, p.mlat, p.mlon)
    pcall(m3.flyTo, p.lat, p.lon, p.dist)
  end
end

-- ---- (F3b) clasificaciones online: apodo, borrar mis datos y envío de las pasadas --------------------------------------
-- El apodo y la clave viven en el companion (player.json); aquí solo el apodo para mostrarlo y la última pasada enviada.
local OP = { player = nil, asked = false, msg = nil, err = false, last = nil, delArm = 0 }

function M.onlineModel()
  local m = online.model()
  m.nick = OP.player and OP.player.nick or nil
  m.number = OP.player and OP.player.number or nil
  m.msg, m.msgErr, m.last, m.delArm = OP.msg, OP.err, OP.last, OP.delArm > os.clock()
  return m
end

-- (6-dic) país del ajuste para mandarlo al servidor ('' = sin bandera)
local function myCountry()
  local c = settings.get().country
  return type(c) == 'string' and c or ''
end
local function playerFrom(r, nick)
  return { nick = r.nick or nick, number = tonumber(r.number), country = r.country }
end
local function sendProfile(nick, number, done)
  return online.request('player.nick', { nick = nick, number = number, country = myCountry() }, done)
end

local function playerAsk()
  OP.asked = true
  online.request('player.get', {}, function(r)
    local before = OP.player and (tostring(OP.player.nick) .. '#' .. tostring(OP.player.number))
    OP.player = r and r.ok and r.nick and playerFrom(r) or nil
    M.publishState()
    -- el apodo llega del servidor después de subir al coche: repintar la puerta y las placas con él
    local now = OP.player and (tostring(OP.player.nick) .. '#' .. tostring(OP.player.number))
    if now ~= before then pcall(function() require('earthRaid/livery').apply(nil) end) end
    -- piloto registrado antes de los dorsales (o con otro país): pedir dorsal y mandar el país una vez
    if OP.player and (not OP.player.number or (OP.player.country or '') ~= myCountry()) and not OP.synced then
      OP.synced = true
      sendProfile(OP.player.nick, nil, function(r2)
        if r2 and r2.ok and r2.number then
          OP.player = playerFrom(r2, OP.player.nick)
          M.publishState()
          pcall(function() require('earthRaid/livery').apply(nil) end)
        end
      end)
    end
  end)
end

local function onlineMsg(text, err) OP.msg, OP.err = text, err == true M.publishState() end

-- (6-dic) el apodo de la clasificación online, para el panel de las puertas del coche Earth.Raid (livery.lua)
function M.onlineNick() return OP.player and OP.player.nick or nil end
-- (6-dic) el país cambiado en Ajustes también va a la clasificación online
function M.onlineSyncCountry()
  if not OP.player then return end
  sendProfile(OP.player.nick, nil, function(r) if r and r.ok then OP.player = playerFrom(r, OP.player.nick) M.publishState() end end)
end
-- (6-dic) el dorsal del piloto (lo da el servidor, ligado al apodo), para las placas del coche
function M.onlineNumber() return OP.player and OP.player.number or nil end

-- nick vacío = el que ya tiene (para cambiar solo el dorsal); number vacío = el que tenga o uno libre
function M.uiOnlineNick(nick, number)
  nick = type(nick) == 'string' and nick:gsub('^%s+', ''):gsub('%s+$', '') or ''
  if nick == '' and OP.player then nick = OP.player.nick end
  if #nick < 3 or #nick > 20 then return onlineMsg(spanish() and 'El apodo: de 3 a 20 caracteres' or 'Nickname: 3 to 20 characters', true) end
  number = tonumber(number)
  if number and (number < 1 or number > 9999 or number % 1 ~= 0) then return onlineMsg(spanish() and 'El dorsal: de 1 a 9999' or 'Race number: 1 to 9999', true) end
  local sent = sendProfile(nick, number, function(r)
    if r and r.ok then
      OP.player = playerFrom(r, nick)
      pcall(function() require('earthRaid/livery').apply(nil) end)
      local n = OP.player.number and ('  ·  #' .. OP.player.number) or ''
      onlineMsg((spanish() and '✓ Guardado: ' or '✓ Saved: ') .. (r.nick or nick) .. n)
    elseif r and tostring(r.error):find('number') then
      onlineMsg(spanish() and 'Ese dorsal ya lo lleva otro piloto: elige otro o déjalo vacío' or 'That race number is taken: pick another or leave it empty', true)
    elseif r and (r.http == 409 or tostring(r.error):find('taken')) then
      onlineMsg(spanish() and 'Ese apodo ya lo usa otro piloto' or 'That nickname is taken', true)
    else
      onlineMsg((spanish() and 'No se pudo guardar: ' or 'Could not save: ') .. tostring(r and r.error or '?'), true)
    end
  end)
  if not sent then onlineMsg(spanish() and 'Sin conexión con el companion' or 'Companion not connected', true) end
end

-- borrar mis datos online: hace falta pulsar dos veces (en 5 s), sin ventanas del navegador
function M.uiOnlineDelete()
  if OP.delArm <= os.clock() then
    OP.delArm = os.clock() + 5
    return onlineMsg(spanish() and 'Pulsa otra vez para borrar tu apodo y todos tus tiempos online' or 'Press again to delete your nickname and all your online times', true)
  end
  OP.delArm = 0
  local sent = online.request('player.delete', {}, function(r)
    if r and r.ok then
      OP.player, OP.last = nil, nil
      onlineMsg(spanish() and '✓ Tus datos online se han borrado' or '✓ Your online data has been deleted')
    else
      onlineMsg((spanish() and 'No se pudo borrar: ' or 'Could not delete: ') .. tostring(r and r.error or '?'), true)
    end
  end)
  if not sent then onlineMsg(spanish() and 'Sin conexión con el companion' or 'Companion not connected', true) end
end

-- (F3c) la tabla online de un tramo: rows del servidor con el nombre del coche ("Hirochi Sunburst")
local vehNames = {}
local function vehLabel(model)
  if type(model) ~= 'string' or model == '' then return '' end
  if vehNames[model] == nil then
    local ok, info = pcall(function() return core_vehicles.getModel(model) end)
    local m = ok and type(info) == 'table' and info.model or nil
    vehNames[model] = m and ((m.Brand and (m.Brand .. ' ') or '') .. tostring(m.Name or model)) or model
  end
  return vehNames[model]
end

-- (7-dic) reto semanal: el tramo de la semana y su tabla (solo pasadas de la semana), en la clase del coche que llevas.
-- La respuesta va a la tarjeta del catálogo por 'EarthRaidOnline' (phase 'challenge').
-- (7-dic) asistente de inicio, paso «coche»: pone el Sunburst de Earth.Raid de la superficie elegida (antes el botón
-- llamaba a una función que no existía y no hacía nada)
-- (9-dic, el usuario: el de hielo agarraba demasiado en asfalto y volcaba; en BeamNG el agarre del neumático se
-- multiplica igual en todas las superficies, no se puede hacer peor en asfalto y mejor en hielo) retirado.
M.CARS = { asfalto = true, tierra = true, invierno = true, nieve = true }
function M.uiSpawnCar(id)
  id = tostring(id or '')
  if not M.CARS[id] then return false end
  local okS, act = pcall(function() return stage.active() end)
  if okS and act then M.toast(spanish() and 'Termina o cancela el tramo antes de cambiar de coche.' or 'Finish or cancel the stage before changing car.', 5) return false end
  local opts = { config = 'vehicles/sunburst2/earthraid_' .. id .. '.pc' }
  local ok, err = pcall(function()
    if be:getPlayerVehicle(0) then core_vehicles.replaceVehicle('sunburst2', opts) else core_vehicles.spawnNewVehicle('sunburst2', opts) end
  end)
  if not ok then log('W', TAG, 'uiSpawnCar: ' .. tostring(err)) end
  return ok
end

function M.uiChallenge(tag)
  local function out(d) d.phase = 'challenge' d.tag = tag guihooks.trigger('EarthRaidOnline', d) end
  local cls = 'open'
  pcall(function() cls = require('earthRaid/board').classify().class or 'open' end)
  local sent = online.request('challenge.get', { class = cls, limit = 50 }, function(r, err)
    if not r or not r.ok then return out({ error = tostring(err or (r and r.error) or '?') }) end
    local full = M.event(r.event)
    local st = nil   -- (stageOf está más abajo en este archivo: aquí no existe todavía)
    for _, x in ipairs(full and full.stages or {}) do if x.id == r.stage then st = x break end end
    local rows, me = {}, nil
    for _, x in ipairs(type(r.rows) == 'table' and r.rows or {}) do
      local row = { rank = x.rank, nick = x.nick, total = x.total, me = x.me == true, provisional = x.provisional == true,
        country = type(x.country) == 'string' and x.country or nil, number = tonumber(x.number) }
      if #rows < 3 then rows[#rows + 1] = row end
      if row.me then me = row end
    end
    out({ week = r.week, endsAt = r['end'], now = r.now, eventId = r.event, stageId = r.stage, class = r.class or cls,
      eventName = (full and full.name) or r.eventName, title = st and (st.title or st.name) or r.stage,
      km = tonumber(r.lengthM) and r.lengthM / 1000 or nil, installed = st ~= nil, rows = rows, me = me,
      players = type(r.rows) == 'table' and #r.rows or 0 })
  end)
  if not sent then out({ error = 'offline' }) end
end

function M.uiOnlineBoard(eventId, stageId, cls, tag)
  local function boardEvent(d) guihooks.trigger('EarthRaidOnline', d) end   -- (onlineEvent está más abajo)
  local okId = function(v) return type(v) == 'string' and #v <= 100 and v:match('^[%w%-_%.@]+$') ~= nil end
  -- (onlineIdOk se define más abajo en este archivo: aquí no existe todavía; el 5-dic dio «attempt to call global»)
  if not okId(eventId) or eventId:find('..', 1, true) or not okId(stageId) then return end
  cls = cls == 'stock' and 'stock' or 'open'
  local base = { phase = 'board', tag = tag, eventId = eventId, stageId = stageId, class = cls }
  local sent = online.request('board.get', { event = eventId, stage = stageId, class = cls, limit = 100 }, function(r, err)
    if not r or not r.ok then
      base.error = (r and r.offline) and (spanish() and 'el servidor no responde' or 'server not answering') or tostring(err or (r and r.error) or '?')
      return boardEvent(base)
    end
    local rows = {}
    for _, x in ipairs(type(r.rows) == 'table' and r.rows or {}) do
      rows[#rows + 1] = { rank = x.rank, nick = x.nick, total = x.total, time = x.time, penalty = x.penalty,
        vehicle = x.vehicle, vehicleName = vehLabel(x.vehicle), hardcore = x.hardcore == 1 or x.hardcore == true, me = x.me == true,
        provisional = x.provisional == true, country = type(x.country) == 'string' and x.country or nil, number = tonumber(x.number) }
    end
    base.rows = rows
    -- (0.5.0) los tramos con tiempos en esta clase, también invertidos «R» y circuitos «@NL» (para el selector)
    local sts = {}
    for _, x in ipairs(type(r.stages) == 'table' and r.stages or {}) do
      if type(x.stageId) == 'string' then sts[#sts + 1] = { stageId = x.stageId, players = tonumber(x.players) or 0 } end
    end
    base.stages = sts
    boardEvent(base)
  end)
  if not sent then base.error = spanish() and 'sin conexión con el companion' or 'companion not connected' boardEvent(base) end
end

-- stage.lua, al cruzar la meta: la pasada (board.run). Solo con Online listo y apodo puesto.
local function submitRun(run)
  pcall(mpevent.onFinished, run)   -- (5-dic) en un evento de BeamMP, el tiempo al plugin del servidor
  if not (settings.get().online == true and online.model().state == 'ready' and OP.player) then return end
  run.modVersion = M.VERSION
  online.request('run.submit', { run = run }, function(r)
    OP.last = { eventId = run.eventId, stageId = run.stageId, class = run.class, total = run.total,
      ok = r and r.ok == true, status = r and r.status, rank = r and r.rank, queued = r and r.queued == true,
      error = r and not r.ok and not r.queued and tostring(r.error or '?') or nil }
    log('I', 'earthRaid', ('online: run %s/%s %s %.2f -> %s'):format(run.eventId, run.stageId, run.class, run.total,
      r and r.ok and tostring(r.status) .. ' #' .. tostring(r.rank) or tostring(r and (r.queued and 'queued' or r.error))))
    M.publishState()
  end)
end
function M.uiImportOpen(on)
  U.importOpen = on ~= false
  if U.importOpen then pcall(M.importAll, false) end
  M.publishState()
end
-- vuelve a convertir una fuente (key) o todas (nil), y relee el catálogo
function M.uiImportRun(key)
  if key and key ~= '' then
    for _, src in ipairs(scanImports()) do if src.key == key then pcall(importOne, src, true) end end
  else
    pcall(M.importAll, true)
  end
  M.loadIndex()
  M.toast((spanish() and 'Importado. Catálogo: ' or 'Imported. Catalogue: ') .. #S.index.events .. (spanish() and ' eventos' or ' events'), 5)
  M.publishState()
end
-- guarda la ficha de una fuente (json con name, short, dates, country, city, region, championship, organizer, type,
-- surface, link, description) en su event.json y la vuelve a convertir
M.META_KEYS = { 'name', 'short', 'dates', 'country', 'city', 'region', 'championship', 'organizer', 'type', 'surface',
  'link', 'description', 'source' }
function M.uiImportMeta(key, json)
  local ok, data = pcall(jsonDecode, json)
  if not ok or type(data) ~= 'table' then return end
  for _, src in ipairs(scanImports()) do
    if src.key == key then
      local meta = {}
      for _, k in ipairs(M.META_KEYS) do
        local v = data[k]
        if type(v) == 'string' then v = v:sub(1, 400):gsub('^%s+', ''):gsub('%s+$', '') end
        if v ~= nil and v ~= '' then meta[k] = v end
      end
      if meta.country then meta.country = tostring(meta.country):lower():sub(1, 2) end
      jsonWriteFile(src.metaFile, meta, true)
    end
  end
  M.uiImportRun(key)
end
-- ---- subir un evento desde el menú ----------------------------------------------------------------------------------
-- La página lee los archivos (ruta y logo) y los manda en trozos base64; aquí se validan (nombre, tipo, tamaño) y se
-- escriben solo dentro de M.IMPORT_DIR/<clave>/. Luego se guarda la ficha y se convierte como cualquier importación.
M.UPLOAD_MAX = 25 * 1024 * 1024
M.UPLOAD_CHUNK_MAX = 96 * 1024
local uploads = {}

local B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
local B64I = {}
for i = 1, 64 do B64I[B64:byte(i)] = i - 1 end
local function b64decode(str)
  str = str:gsub('[^%w%+/]', '')
  local out, n = {}, #str
  local byte, char, floor = string.byte, string.char, math.floor
  for i = 1, n, 4 do
    local a, b, c, d = B64I[byte(str, i)], B64I[byte(str, i + 1) or 0], B64I[byte(str, i + 2) or 0], B64I[byte(str, i + 3) or 0]
    if not (a and b) then break end
    local v = a * 262144 + b * 4096 + (c or 0) * 64 + (d or 0)
    local b1, b2, b3 = floor(v / 65536), floor(v / 256) % 256, v % 256
    if c and d then out[#out + 1] = char(b1, b2, b3)
    elseif c then out[#out + 1] = char(b1, b2)
    else out[#out + 1] = char(b1) end
  end
  return table.concat(out)
end
M._b64decode = b64decode

local function slug(name)
  local s = tostring(name or ''):lower()
  local map = { ['á'] = 'a', ['é'] = 'e', ['í'] = 'i', ['ó'] = 'o', ['ú'] = 'u', ['ü'] = 'u', ['ñ'] = 'n', ['ç'] = 'c',
    ['à'] = 'a', ['è'] = 'e', ['ò'] = 'o', ['â'] = 'a', ['ê'] = 'e', ['ô'] = 'o', ['ã'] = 'a', ['õ'] = 'o' }
  for k, v in pairs(map) do s = s:gsub(k, v) end
  s = s:gsub('[^a-z0-9]+', '-'):gsub('^%-+', ''):gsub('%-+$', '')
  return s:sub(1, 40)
end

local function uploadEvent(data) guihooks.trigger('EarthRaidUpload', data) end

-- empieza: una carpeta nueva para el evento (nombre único)
function M.uiUploadNew(name)
  local base = slug(name)
  if base == '' then base = 'evento' end
  local key, n = base, 1
  while FS:directoryExists(M.IMPORT_DIR .. key) do n = n + 1 key = base .. '-' .. n end
  uploads = {}
  uploadEvent({ phase = 'key', key = key })
end

local function uploadName(file)
  local b = baseName(tostring(file or '')):gsub('[^%w%-_%. ]', '_')
  local e = ext(b)
  if M.LOGO_EXT[e] and e ~= 'svg' then return 'logo.' .. e, 'logo' end
  if M.ROUTE_EXT[e] and e ~= 'json' and b:lower() ~= 'event.json' then return b:sub(1, 80), 'route' end
  return nil
end

function M.uiUpload(key, file, idx, total, b64)
  key, idx, total = tostring(key or ''), tonumber(idx) or 0, tonumber(total) or 0
  local name = uploadName(file)
  local fail = function(why) uploads[key .. '/' .. tostring(file)] = nil uploadEvent({ phase = 'error', key = key, file = file, error = why }) end
  if not key:match('^[a-z0-9%-]+$') or #key > 48 then return fail('clave') end
  if not name then return fail(spanish() and 'tipo de archivo no admitido' or 'file type not supported') end
  if type(b64) ~= 'string' or #b64 > M.UPLOAD_CHUNK_MAX or idx < 1 or total < idx or total > 2000 then return fail('chunk') end
  local id = key .. '/' .. name
  if idx == 1 then uploads[id] = { parts = {}, size = 0 } end
  local u = uploads[id]
  if not u or idx ~= #u.parts + 1 then return fail('chunk order') end
  local bin = b64decode(b64)
  u.size = u.size + #bin
  if u.size > M.UPLOAD_MAX then return fail(spanish() and 'archivo demasiado grande (máx. 25 MB)' or 'file too large (max 25 MB)') end
  u.parts[idx] = bin
  if idx == total then
    local dir = M.IMPORT_DIR .. key .. '/'
    pcall(function() FS:directoryCreate(dir, true) end)
    local ok = writeFile(dir .. name, table.concat(u.parts))
    uploads[id] = nil
    if not ok then return fail('write') end
    log('I', TAG, ('upload: %s%s (%d bytes)'):format(dir, name, u.size))
    uploadEvent({ phase = 'file', key = key, file = file, bytes = u.size })
  end
end

-- termina: la ficha (nombre, descripción, enlace...) y la conversión; el menú abre la nueva importación
function M.uiUploadFinish(key, json)
  key = tostring(key or '')
  if not key:match('^[a-z0-9%-]+$') then return end
  local dir = M.IMPORT_DIR .. key .. '/'
  if not FS:directoryExists(dir) then uploadEvent({ phase = 'error', key = key, error = spanish() and 'no hay ruta' or 'no route' }) return end
  local ok, data = pcall(jsonDecode, json or '{}')
  if ok and type(data) == 'table' then
    local meta = {}
    for _, k in ipairs(M.META_KEYS) do
      local v = data[k]
      if type(v) == 'string' then v = v:sub(1, 1200):gsub('^%s+', ''):gsub('%s+$', '') end
      if v ~= nil and v ~= '' then meta[k] = v end
    end
    jsonWriteFile(dir .. 'event.json', meta, true)
  end
  M.uiImportRun(key)
  uploadEvent({ phase = 'done', key = key })
end

-- abre la página de la fuente de un evento en el navegador (solo http/https)
function M.uiOpenLink(url)
  if type(url) == 'string' and url:match('^https?://[%w%.%-]+') then pcall(openWebBrowser, url) end
end
function M.uiImportFolder()
  pcall(function() FS:directoryCreate(M.IMPORT_DIR, true) end)
  local ok = pcall(function() Engine.Platform.exploreFolder(M.IMPORT_DIR) end)
  if not ok then M.toast(FS:getUserPath() .. 'settings\\earthRaid\\import', 8) end
end

-- vuelve a leer el catálogo (paquetes nuevos, KML añadidos a la carpeta de importación)
function M.uiReload()
  M.loadIndex()
  M.toast((spanish() and 'Catálogo: ' or 'Catalogue: ') .. #S.index.events .. (spanish() and ' eventos' or ' events'), 5)
  M.publishState()
end

-- ---- Earth.Raid Online F2b (4-dic-2026): rallies del servidor en el menú ----------------------------------------------
-- La página pide (búsqueda, cercanos, filtros) y recibe las respuestas por 'EarthRaidOnline'; el modelo del menú no
-- crece. Instalar = el paquete del servidor escrito como un paquete más del jugador en M.ONLINE_DIR/<id>/ (index.json,
-- events/<id>.json y su logo), que el catálogo lee como los otros. Un evento que ya trae el mod no se instala encima.
M.ONLINE_DIR = '/settings/earthRaid/packs/online/'
M.ONLINE_LIMIT = 60
local function onlineEvent(d) guihooks.trigger('EarthRaidOnline', d) end
local function onlineIdOk(id) return type(id) == 'string' and #id <= 80 and id:match('^[%w%-_%.]+$') ~= nil and not id:find('..', 1, true) end

-- lo que hay en este PC de un rally: 'mod' (viene en el mod), 'online' (instalado desde el servidor) o nil
local function onlineLocal(id)
  local installed = jsonReadFile(M.ONLINE_DIR .. id .. '/index.json')
  local upd = type(installed) == 'table' and type(installed.online) == 'table' and tonumber(installed.online.updated) or nil
  for _, e in ipairs(S.index and S.index.events or {}) do
    if e.id == id and e._base and e._base:sub(1, 11) == '/earthRaid/' then return 'mod', nil end
  end
  if installed then return 'online', upd end
  return nil
end

local function onlineDecorate(r)
  for _, x in ipairs(type(r) == 'table' and type(r.rallies) == 'table' and r.rallies or {}) do
    if type(x) == 'table' and onlineIdOk(x.id) then x['local'], x.localUpdated = onlineLocal(x.id) end
  end
  return r
end

-- kind: 'search' | 'near' | 'facets'; args: JSON con los filtros (q, country, year, surface, type, playable, offset)
function M.uiOnlineQuery(kind, args, tag)
  local ok, a = pcall(jsonDecode, args or '{}')
  a = ok and type(a) == 'table' and a or {}
  local req, op = {}, nil
  if kind == 'facets' then op = 'rallies.facets'
  elseif kind == 'near' then
    local lat, lon
    local ap = api()
    if S.earth and ap and ap.ready and ap.ready() then pcall(function() lat, lon = ap.position() end) end
    if not lat then return onlineEvent({ phase = 'error', kind = kind, tag = tag, error = spanish() and 'sin posición en el mapa' or 'no map position' }) end
    op = 'rallies.near'
    req = { lat = lat, lon = lon, km = math.min(2000, math.max(1, tonumber(a.km) or 300)), limit = M.ONLINE_LIMIT }
  else
    op = 'rallies.search'
    for _, k in ipairs({ 'q', 'country', 'surface', 'type' }) do
      if type(a[k]) == 'string' and a[k] ~= '' then req[k] = a[k]:sub(1, 64) end
    end
    if tonumber(a.year) then req.year = math.floor(tonumber(a.year)) end
    if a.playable then req.playable = 1 end
    req.limit, req.offset = M.ONLINE_LIMIT, math.max(0, math.floor(tonumber(a.offset) or 0))
  end
  local sent = online.request(op, req, function(r, err)
    if not r or not r.ok then
      local why = (r and r.offline) and (spanish() and 'el servidor no responde' or 'server not answering') or tostring(err or (r and r.error) or '?')
      return onlineEvent({ phase = 'error', kind = kind, tag = tag, error = why })
    end
    r.id, r.phase, r.kind, r.tag = nil, kind == 'facets' and 'facets' or 'list', kind, tag
    onlineEvent(onlineDecorate(r))
  end)
  if not sent then onlineEvent({ phase = 'error', kind = kind, tag = tag, error = spanish() and 'sin conexión con el companion' or 'companion not connected' }) end
end

-- instala (o actualiza) un rally del servidor como paquete del jugador
function M.uiOnlineInstall(id)
  if not onlineIdOk(id) then return end
  if onlineLocal(id) == 'mod' then return onlineEvent({ phase = 'error', kind = 'install', id = id, error = spanish() and 'ya viene en el mod' or 'already in the mod' }) end
  onlineEvent({ phase = 'busy', id = id })
  local sent = online.request('rally.package', { rally = id }, function(r, err)
    local function fail(why) onlineEvent({ phase = 'error', kind = 'install', id = id, error = tostring(why) }) end
    if r and r.offline then return fail(spanish() and 'el servidor no responde y no hay copia guardada' or 'server not answering and no saved copy') end
    if not r or not r.ok then return fail(err or (r and r.error) or '?') end
    if type(r.event) ~= 'table' or type(r.rally) ~= 'table' then return fail('bad package') end
    local dir = M.ONLINE_DIR .. id .. '/'
    pcall(function() FS:directoryCreate(dir .. 'events/', true) end)
    local entry = {}
    for k, v in pairs(r.rally) do
      if k ~= 'source' and k ~= 'hasPackage' and k ~= 'distanceKm' and k ~= 'edgeKm' and k ~= 'local' and k ~= 'localUpdated' then entry[k] = v end
    end
    entry.id, entry.file, entry.logo = id, 'events/' .. id .. '.json', nil
    pcall(jsonWriteFile, dir .. entry.file, r.event, false)
    if not FS:fileExists(dir .. entry.file) then return fail('write') end
    local lg = type(r.logo) == 'table' and r.logo or nil
    local lname = lg and type(lg.name) == 'string' and lg.name:match('([^/\\]+)$') or nil
    if lname and type(lg.b64) == 'string' and M.LOGO_EXT[ext(lname)] and onlineIdOk(lname) then
      if writeFile(dir .. lname, b64decode(lg.b64)) then entry.logo = lname end
    end
    jsonWriteFile(dir .. 'index.json', { format = 1, name = 'online',
      online = { id = id, source = r.rally.source, updated = tonumber(r.updated), cached = r.cached == true },
      events = { entry } }, true)
    log('I', TAG, ('online: instalado %s en %s'):format(id, dir))
    M.loadIndex()
    M.publishState()
    M.toast((spanish() and 'Instalado: ' or 'Installed: ') .. tostring(entry.name or id), 5)
    onlineEvent({ phase = 'installed', id = id, updated = tonumber(r.updated), cached = r.cached == true })
  end)
  if not sent then onlineEvent({ phase = 'error', kind = 'install', id = id, error = spanish() and 'sin conexión con el companion' or 'companion not connected' }) end
end

-- quita un rally instalado desde el servidor (solo lo de M.ONLINE_DIR/<id>/)
function M.uiOnlineRemove(id)
  if not onlineIdOk(id) then return end
  local dir = M.ONLINE_DIR .. id .. '/'
  if not FS:directoryExists(dir) then return end
  local ok, files = pcall(function() return FS:findFiles(dir, '*', -1, false, false) end)
  for _, f in ipairs(ok and files or {}) do pcall(function() FS:removeFile(f) end) end
  pcall(function() FS:directoryRemove(dir .. 'events/') end)
  pcall(function() FS:directoryRemove(dir) end)
  log('I', TAG, 'online: quitado ' .. id)
  M.loadIndex()
  M.publishState()
  onlineEvent({ phase = 'removed', id = id })
end

-- ---- F2c (4-dic-2026): los rallies del catálogo en el mapa grande y en «Actividades cercanas» del menú de pausa -------
-- El juego monta las dos cosas con los puntos de interés de gameplay_rawPois (hook onGetRawPoiListForLevel). Cada rally
-- cercano es un punto solo del mapa (bigmapMarker, sin marcador en la carretera) en la salida de su primer tramo, con
-- su logo y los iconos del rally del juego (casco); «Actividades cercanas» le pone sus botones (ver en el mapa, fijar ruta). La lista se rehace cada vez que el
-- juego la pide (rawPois.clear), así que la posición sigue a BeamNG.Earth aunque el mundo se recoloque.
M.POI_RADIUS_KM = 300
M.POI_MAX = 40
M.POI_PREFIX = 'earthRaid##'

local function poiPoint(ev)
  for _, st in ipairs(type(ev.stages) == 'table' and ev.stages or {}) do
    if (st.kind == nil or st.kind == 'ss') and type(st.start) == 'table' and tonumber(st.start[1]) then return st.start end
  end
  return type(ev.centre) == 'table' and tonumber(ev.centre[1]) and ev.centre or nil
end

function M.onGetRawPoiListForLevel(levelId, elements)
  if type(elements) ~= 'table' then return end
  local a = api()
  if not (S.earth and a and a.ready and a.ready() and a.toGame) then return end
  if a.rebasing and a.rebasing() then return end
  local lat, lon = a.position()
  if not (lat and lon) then return end
  if not S.index then pcall(M.loadIndex) end
  local es = spanish()
  local list = {}
  for _, ev in ipairs(S.index and S.index.events or {}) do
    local p = poiPoint(ev)
    local d = p and (type(ev.bbox) == 'table' and catalog.distToBox(lat, lon, ev.bbox) or catalog.dist(lat, lon, p[1], p[2]))
    if d and d <= M.POI_RADIUS_KM * 1000 then list[#list + 1] = { ev = ev, p = p, d = d } end
  end
  table.sort(list, function(x, y) return x.d < y.d end)
  for i = 1, math.min(#list, M.POI_MAX) do
    local ev, p = list[i].ev, list[i].p
    local ok, x, y, z = pcall(a.toGame, p[1], p[2])
    if ok and tonumber(x) and tonumber(y) then
      local logo = ev.logo and ((ev._base or '/earthRaid/') .. ev.logo) or nil
      local n, km = tonumber(ev.stageCount) or 0, tonumber(ev.stageKm) or 0
      local kmTxt = (('%.1f'):format(km):gsub('%.', es and ',' or '.'))
      local desc = 'Earth.Raid · ' .. (n > 0 and ('%d %s · %s km'):format(n, es and 'tramos' or 'stages', kmTxt) or 'rally')
      if ev.dates then desc = desc .. ' · ' .. tostring(ev.dates):sub(1, 10) end
      local id = M.POI_PREFIX .. ev.id
      elements[#elements + 1] = {
        id = id,
        data = { id = id, type = 'Earth.Raid', eventId = ev.id },
        markerInfo = { bigmapMarker = { pos = vec3(x, y, (tonumber(z) or 0) + 2), name = ev.name, description = desc,
          icon = 'mission_rally_helmet_front', cardIcon = 'rallyHelmet', thumbnail = logo, previews = logo and { logo } or nil,
          cluster = true } },
      }
    end
  end
end

-- Tras cambiar el catálogo o los rallies que hay cerca, el mapa y las actividades se rehacen la próxima vez. La caché
-- del mapa grande (freeroam_vueBigMap) solo se vacía al salir de él; con el mapa cerrado, su exitBigMap no toca la
-- cámara (bigMapMode.exitBigMap sale si no hay mapa) y solo vacía la caché.
local function refreshPois()
  if gameplay_rawPois and gameplay_rawPois.clear then pcall(gameplay_rawPois.clear) end
  local open = freeroam_bigMapMode and freeroam_bigMapMode.bigMapActive and freeroam_bigMapMode.bigMapActive()
  if not open and freeroam_vueBigMap and freeroam_vueBigMap.exitBigMap then pcall(freeroam_vueBigMap.exitBigMap) end
end
M.refreshPois = refreshPois

-- (7-dic) «Actividades cercanas» del menú de pausa: su botón «Ver» abre el mapa grande, y en BeamNG.Earth el mapa que se
-- abre es el suyo, donde nuestros rallies no salen. En las tarjetas de Earth.Raid ese botón (y pulsar la tarjeta) abre
-- el menú de Earth.Raid con ese rally elegido. Se envuelve el proveedor del juego (ui_pause_providers_nearbyActivities)
-- sin tocar el resto de actividades; si el juego lo recarga, se vuelve a envolver.
-- el juego pasa el botón como número entero: los nuestros van desde POI_BUTTON0, cada uno con su rally
M.POI_BUTTON0 = 987650000
local poiButtons, poiButtonOf = {}, {}
local function poiButton(evId)
  if not poiButtonOf[evId] then poiButtons[#poiButtons + 1] = evId poiButtonOf[evId] = M.POI_BUTTON0 + #poiButtons end
  return poiButtonOf[evId]
end
function M.openEventFromActivities(eventId)
  if type(eventId) ~= 'string' or not M.event(eventId) then return false end
  U.sel = eventId
  pcall(M.preloadEvent, eventId)
  M.uiOpen()
  return true
end
local NA = { getData = nil, exec = nil, mod = nil }
local function activitiesTick()
  local na = rawget(_G, 'ui_pause_providers_nearbyActivities')
  if not na or type(na.getData) ~= 'function' then return end
  if NA.mod == na and na.getData == NA.getData then return end
  local origGet, origExec = na.getData, na.executeNearbyActivityAction
  NA.getData = function(context)
    local d = origGet(context)
    local es = spanish()
    for _, sec in ipairs(type(d) == 'table' and d.sections or {}) do
      for _, it in ipairs(sec.items or {}) do
        local evId = type(it.id) == 'string' and it.id:sub(1, #M.POI_PREFIX) == M.POI_PREFIX and it.id:sub(#M.POI_PREFIX + 1) or nil
        if evId then
          it.description = 'Earth.Raid'
          it.actionLabel = es and 'Abrir en Earth.Raid' or 'Open in Earth.Raid'
          it.actions = it.actions or {}
          it.actions.view = { buttonId = poiButton(evId), label = it.actionLabel, action = 'view', icon = 'flag',
            uiEvent = 'ok', disabled = false }
        end
      end
    end
    return d
  end
  NA.exec = function(buttonId, payload)
    local n = tonumber(buttonId)
    local evId = n and poiButtons[n - M.POI_BUTTON0]
    if evId then return M.openEventFromActivities(evId) end
    return origExec and origExec(buttonId, payload)
  end
  na.getData, na.executeNearbyActivityAction, NA.mod = NA.getData, NA.exec, na
end
M.activitiesTick = activitiesTick

-- cada POI_CHECK_S: ¿han cambiado los rallies cercanos? (entrar o salir del radio de uno)
M.POI_CHECK_S = 10
local poiTimer, poiSig = 0, nil
function M.poiTick(dt)
  poiTimer = poiTimer + (dt or 0)
  if poiTimer < M.POI_CHECK_S then return end
  poiTimer = 0
  local a = api()
  if not (S.earth and S.index and a and a.ready and a.ready()) then return end
  local lat, lon = a.position()
  if not lat then return end
  local ids = {}
  for _, ev in ipairs(S.index.events) do
    local p = poiPoint(ev)
    local d = p and (type(ev.bbox) == 'table' and catalog.distToBox(lat, lon, ev.bbox) or catalog.dist(lat, lon, p[1], p[2]))
    if d and d <= M.POI_RADIUS_KM * 1000 then ids[#ids + 1] = ev.id end
  end
  table.sort(ids)
  local sig = table.concat(ids, '|')
  if sig ~= poiSig then poiSig = sig refreshPois() end
end

-- Ir a la salida de un tramo: mode 'gps' | 'teleport'
-- El tramo al revés: mismo trazado de la meta a la salida (id con R, sus propios tiempos)
-- ¿El rally corre este tramo también al revés? (otro tramo que empieza donde este acaba y acaba donde empieza, o
-- una ida y vuelta como Ourense). Solo entonces se ofrece el sentido inverso.
M.REVERSE_MATCH_M = 200
-- Norma (17-nov): «SS 2/5» (una barra y dos números) son dos tramos en la misma carretera, cada uno en un sentido:
-- la primera pasada en el sentido del archivo y la segunda al revés. Así que un tramo con dos o más pasadas tiene
-- inverso, igual que uno cuyo trazado contrario está en el evento.
function M.hasReverse(full, s)
  if s.kind == 'ss' and #(s.runs or {}) >= 2 then return true end
  if not (s.start and s.finish) then return false end
  for _, o in ipairs(full.stages or {}) do
    if o ~= s and o.start and o.finish and catalog.dist(o.start[1], o.start[2], s.finish[1], s.finish[2]) < M.REVERSE_MATCH_M
      and catalog.dist(o.finish[1], o.finish[2], s.start[1], s.start[2]) < M.REVERSE_MATCH_M then return true end
  end
  return false
end

function M.reversed(s) return catalog.reversed(s, spanish()) end
local function stageOf(full, stageId, reverse)
  for _, s in ipairs(full.stages or {}) do
    if s.id == stageId or s.id .. 'R' == stageId then
      if reverse == true or reverse == 'true' or stageId == s.id .. 'R' then return M.reversed(s), s end
      return s, s
    end
  end
end

function M.uiGo(eventId, stageId, mode, reverse)
  local a, full = api(), M.event(eventId)
  if not (a and full) then return end
  local sR = stageOf(full, stageId, reverse)
  for _, s in ipairs({ sR }) do
    do
      local label = full.name .. ' - ' .. s.title
      S.target = { eventId = eventId, stageId = stageId }
      local ok, err
      local es = spanish()
      local tcLat, tcLon = rally.tcPoint(s)
      local tcLabel = 'TC · ' .. s.title
      if mode == 'teleport' then
        -- ahora el teletransporte es "iniciar con carga" (el tramo se prepara y el coche llega a la calzada)
        M.uiClose()
        return M.uiPlay(eventId, stageId, reverse)
      elseif mode == 'teleportOld' then
        -- a la carretera, M.TP_BEFORE_TC_M antes del control horario y mirando hacia él (antes: al aparcamiento más
        -- cercano, que en Obejo era monte); al llegar se coloca el coche en la calzada (onBeamNGEarthTeleported)
        local t = geo.track(clean.stage(s))
        local dx, dy = geo.dirAt(t, 0)
        local back = dressing.TC_BEFORE_M + M.TP_BEFORE_TC_M
        local tlat, tlon = geo.toGeo(t, t.pts[1][1] - dx * back, t.pts[1][2] - dy * back)
        -- mejor por el enlace del organizador que toca la salida (la carretera por la que se llega al TC)
        local road = M.roadFromStart(full, s)
        if road then
          tlat, tlon = geo.toGeo(road, geo.at(road, math.min(back, road.total)))
          tcLat, tcLon = geo.toGeo(road, geo.at(road, math.min(dressing.TC_BEFORE_M, road.total)))
        end
        local okT, errT = a.teleport(tlat, tlon, label)
        if okT then
          S.afterTp = { lat = tcLat, lon = tcLon, name = tcLabel, snap = true }
          M.toast((es and 'Cerca del control horario de ' or 'Near the time control of ') .. s.title
            .. (es and ': sigue el GPS y para en el control para fichar.' or ': follow the GPS and stop at the control to check in.'), 8)
          M.uiClose()
        else
          M.toast('Earth.Raid: ' .. tostring(errT or 'no se pudo'), 6)
          M.publishState()
        end
      else
        ok, err = a.gpsSet(tcLat, tcLon, tcLabel)
        if ok then
          M.toast((es and 'GPS al control horario de ' or 'GPS set to the time control of ') .. s.title, 6)
          M.uiClose()
        else
          M.toast('Earth.Raid: ' .. tostring(err or 'no se pudo'), 6)
          M.publishState()
        end
      end
      return
    end
  end
end

-- Las apps del tramo en el diseño de apps del jugador: la nuestra arriba a la izquierda (como la barra de tramo del
-- juego) y la nativa de notas visuales en el centro
local function ensureHud()
  local L = rawget(_G, 'ui_appLayouts')
  if not (L and L.getCurrentLayout and L.addApp) then return false end
  local ok, cur = pcall(L.getCurrentLayout)
  if not ok or type(cur) ~= 'table' or not cur.filename then return false end
  local has = {}
  for _, a in ipairs(cur.apps or {}) do has[a.appName] = true end
  local changed = false
  -- la nuestra ocupa toda la pantalla (sin bloquear el ratón): dentro, la barra va arriba a la izquierda y la tarjeta al
  -- centro; si estaba con la colocación de una versión anterior, se cambia
  for i, a in ipairs(cur.apps or {}) do
    if a.appName == M.HUD_APP and not (a.placement and a.placement.width == '100%') then
      pcall(L.removeApp, cur.filename, i - 1)
      has[M.HUD_APP] = nil
      break
    end
  end
  if not has[M.HUD_APP] then
    changed = pcall(L.addApp, cur.filename, M.HUD_APP, { left = '0px', top = '0px', width = '100%', height = '100%', position = 'absolute' }) or changed
  end
  -- las notas, arriba en el centro (más altas que antes: ya no a 300 px); se recolocan si eran de una versión anterior
  local ok2, cur2 = pcall(L.getCurrentLayout)
  if ok2 and type(cur2) == 'table' then cur = cur2 end
  for i, a in ipairs(cur.apps or {}) do
    if a.appName == M.NATIVE_VISUAL and a.placement and a.placement.top ~= M.NOTES_TOP then
      pcall(L.removeApp, cur.filename, i - 1)
      has[M.NATIVE_VISUAL] = nil
      break
    end
  end
  if not has[M.NATIVE_VISUAL] then
    changed = pcall(L.addApp, cur.filename, M.NATIVE_VISUAL, { left = 0, right = 0, margin = 'auto', top = M.NOTES_TOP, width = '400px', height = '160px' }) or changed
  end
  if changed then
    pcall(function() guihooks.trigger('UiAppLayoutsChanged') end)
    pcall(L.setCurrentLayout, cur.filename)
  end
  return changed
end

-- Comenzar un tramo: coloca sus objetos y arranca las fases (ir a la salida, colocarse, cuenta atrás, crono)
function M.uiStart(eventId, stageId, reverse, graphReady)
  local a, full = api(), M.event(eventId)
  if not (a and full) then return end
  local n, count, number = 0, 0, nil
  local play, base = stageOf(full, stageId, reverse)
  for _, s in ipairs(full.stages or {}) do if s.kind == 'ss' then count = count + 1 end end
  for _, s0 in ipairs(full.stages or {}) do
    if s0.kind == 'ss' then n = n + 1 end
    if s0 == base then
      local s = play
      number = s0.kind == 'ss' and n or nil
      local ok, err = stage.start(full, s, { number = number, count = count, graphReady = graphReady == true })
      if not ok then M.toast('Earth.Raid: ' .. tostring(err), 6) return end
      stage.setLang(spanish() and 'es' or 'en')
      S.target = { eventId = eventId, stageId = s.id }
      M.toast((spanish() and 'Tramo preparado: ' or 'Stage ready: ') .. s.title, 6)
      M.uiClose()
      return
    end
  end
end

function M.uiCancelStage()
  if S.pre then S.pre = nil freezeCar(false) end
  if loader.active() then pcall(loader.cancel) stage.holdJobs(false) end
  local wasRally = rally.active()
  if wasRally then rally.stop() else stage.stop() end
  -- (26-nov) al abandonar un rally en el parque o en un enlace, el box, el TC0 y las vallas del recinto se quedaban
  -- montados (178 objetos en Canarias): fuera, como al empezar otro rally
  if wasRally then
    pcall(props.clear)
    S.box, S.park, S.tc0Done, S.forceRoad = nil, nil, nil, nil
    servicepark.tcSpot = nil
  end
  M.publishState()
end

-- La pantalla de carga primero, y debajo de ella lo que se ve raro si se hace a la vista (quitar los objetos, cambiar
-- las apps, mover el coche): abandonar y reiniciar (19-nov). MARK:cover-v1
local function coverSpec(statusEs, statusEn, run)
  local es = spanish()
  local st, rs = stage.state(), rally.active() and rally.state() or nil
  local evId = (st and st.eventId) or (rs and rs.ev and rs.ev.id) or (S.pre and S.pre.eventId)
  local full = evId and M.event(evId) or nil
  return { title = (st and st.title) or (full and full.name) or 'Earth.Raid', event = full and full.name or nil,
    logo = full and full._base and full.logo and (full._base .. full.logo) or nil, lang = es and 'es' or 'en',
    description = full and M.loadingText(full, nil, es) or nil, status = es and statusEs or statusEn, run = run }
end

-- Abandonar (los botones del menú): con la pantalla puesta, se quita todo
function M.uiAbandon()
  if not M.busy() then M.publishState() return end
  if loader.active() then M.uiCancelStage() return end
  loader.cover(coverSpec('Abandonando el evento…', 'Retiring from the event…', function() M.uiCancelStage() end))
end

-- Reiniciar el tramo en marcha: otra vez desde 100 m antes del TC, con su pantalla de carga (como "reintentar" del juego)
function M.uiRestartStage()
  local st = stage.state()
  if not st or loader.active() then return end
  local ev, sid = st.eventId, tostring(st.stageId)
  local base = sid:gsub('R$', '')
  local rev = base ~= sid
  local spec = coverSpec('Reiniciando el tramo…', 'Restarting the stage…', function()
    M.uiCancelStage()
    S.noPre = true
    pcall(M.uiPlay, ev, base, rev, true)
    S.noPre = nil
  end)
  M.uiClose()
  loader.cover(spec)
end

-- Rally completo: reiniciar desde el último control horario (la pasada en curso) o desde el principio
function M.uiRestartRally(fromLastTc)
  local R = rally.state()
  if not R or loader.active() then return end
  local evId = R.ev and R.ev.id
  local item = R.it and R.it.items and R.it.items[R.idx]
  local run = fromLastTc and item and item.run or nil
  local spec = coverSpec('Reiniciando el rally…', 'Restarting the rally…', function()
    M.uiCancelStage()
    if evId then M.uiStartRally(evId, run, true) end
  end)
  M.uiClose()
  loader.cover(spec)
end

-- Rally completo desde la pasada fromRun (nil: desde el principio): TC0 en la asistencia, enlaces, controles y tramos
-- Iniciar con carga: el tramo se prepara, el coche va a la zona de salida congelado, se espera a las carreteras, se
-- monta el TC y la salida, y se suelta en la calzada M.TP_BEFORE_TC_M antes del control (loader.lua)
-- el texto de la pantalla de carga: la descripción del evento, y si no tiene, los datos del tramo
function M.loadingText(full, s, es)
  local d = full.description or full.desc
  if type(d) == 'table' then d = d[es and 'es' or 'en'] or d.es or d.en end
  if type(d) == 'string' and d ~= '' then return d:sub(1, 400) end
  local parts = {}
  if full.championship then parts[#parts + 1] = tostring(full.championship) end
  if full.dates then parts[#parts + 1] = tostring(full.dates) end
  if s and s.lengthM then parts[#parts + 1] = ('%.2f km'):format(s.lengthM / 1000) end
  if s and (s.surface or full.surface) then parts[#parts + 1] = tostring(s.surface or full.surface) end
  return #parts > 0 and table.concat(parts, ' · ') or nil
end
M.PLAY_TELEPORT_M = 1000     -- más lejos que esto de la salida: con teletransporte y carga; si no, se empieza ahí mismo
-- ¿hay algo en marcha? (tramo, rally, carga, pantalla de inicio)
function M.busy()
  return (S.pre or stage.state() or loader.active() or rally.active()) and true or false
end
-- Un evento cada vez (19-nov): con otro en marcha no se empieza ninguno hasta abandonarlo. `force` solo lo usan los
-- reinicios y la auditoría, que ya han cancelado lo anterior.
local function refuseIfBusy(force)
  if force or not M.busy() then return false end
  M.toast(spanish() and 'Ya hay un evento en marcha: abandónalo (Esc → Earth.Raid → Abandonar) antes de empezar otro.'
    or 'An event is already running: retire from it (Esc → Earth.Raid → Retire) before starting another.', 8)
  return true
end
function M.uiPlay(eventId, stageId, reverse, force)
  if refuseIfBusy(force) then return end
  pcall(function() local pf = require('earthRaid/perf') pf.reset() pf.install() end)   -- MARK:perf-watch
  local a, full = api(), M.event(eventId)
  if not (a and full) then return end
  local s = stageOf(full, stageId, reverse)
  if not s then return end
  -- siempre con la pantalla de carga (aunque ya estés al lado): se colocan los objetos y, listo, aparece al instante
  -- la pantalla de inicio con el coche parado
  -- lejos: primero el viaje y las carreteras de la zona; el tramo se monta cuando el grafo está cargado allí (18-nov:
  -- así la salida y el control horario se validan contra carreteras de verdad antes de montarse)
  local t = geo.track(clean.stage(s))
  -- (2-dic, TSN ruta-I) la salida marcada por el usuario (startPoint): el viaje va a ella, no a la salida del KMZ (el
  -- coche llegaba a la plaza, sin suelo cargado donde colocarlo, y acababa encima del TC). MARK:user-start-tp
  local userStart = false
  pcall(function()
    local up = reverse and s.startPointR or s.startPoint
    if type(up) ~= 'table' or not up[1] then return end
    local x, y = geo.toLocal(t, up[1], up[2])
    local al, d = geo.project(t, x, y, 1, 0, #t.pts)
    if al and d and d < 25 and al > 1 and al < t.total - 100 then geo.cutStart(t, al) userStart = true end
  end)
  local dx, dy = geo.dirAt(t, 0)
  local back = dressing.TC_BEFORE_M + M.TP_BEFORE_TC_M
  -- circuito cerrado: directo a la parrilla, en la pole, justo antes de la línea
  local circ = stage.isCircuit(s)
  if circ then back = M.GRID_BACK_M end
  local tlat, tlon = geo.toGeo(t, t.pts[1][1] - dx * back, t.pts[1][2] - dy * back)
  local road = not circ and not userStart and M.roadFromStart(full, s) or nil
  if road then tlat, tlon = geo.toGeo(road, geo.at(road, math.min(back, road.total))) end
  do local sp = reverse and s.spawnPointR or s.spawnPoint if type(sp) == 'table' and sp[1] then tlat, tlon = sp[1], sp[2] end end
  local es = spanish()
  local noPre = S.noPre == true      -- reinicio: sin la pantalla de inicio (se mira ahora: done llega mucho después)
  stage.holdJobs(true)
  local ok, err = loader.begin({
    title = s.title, event = full.name, lang = es and 'es' or 'en', keepFrozen = not noPre, fast = noPre,
    fail = function(e)
      stage.holdJobs(false)
      M.toast((es and 'No se puede viajar ahora: ' or 'Cannot travel now: ') .. tostring(e), 6)
      M.publishState()
    end,
    logo = full._base and full.logo and (full._base .. full.logo) or nil,
    description = M.loadingText(full, s, es),
    tpLat = tlat, tpLon = tlon,
    -- (el TC aún es aproximado: se calcula por la carretera real al montar la salida)
    near = { { s.start[1], s.start[2] } },
    dress = function()
      if not stage.state() then
        -- (si las carreteras no llegaron a tiempo, la salida no se valida contra un grafo vacío)
        M.uiStart(eventId, stageId, reverse, loader.roadsOk())
        if not stage.state() then return 0 end
        return 1
      end
      stage.holdJobs(false)
      local pl, po = a.position()
      if pl then dressing.runJobsNear(pl, po, 2) end
      local left = props.pump(loader.PUMP_MS)
      return (pl and dressing.pendingJobsNear(pl, po) or 0) + left
    end,
    place = function()
      local cur = stage.state()
      if not (cur and cur.track) then return end
      stage.retryStart()
      local tt = cur.track
      -- circuito: a la parrilla (la pole), justo antes de la línea y mirando al trazado
      if cur.circuitMode then
        local gl, go = dressing.lineAt(tt, 0, -M.GRID_BACK_M)
        local fl, fo = dressing.lineAt(tt, 15, 0)
        if gl and fl then
          if not M.placeOnRoad(fl, fo, gl, go) then M.placeAt(gl, go, fl, fo) end
          return
        end
      end
      local atLat, atLon = dressing.lineAt(tt, 0, -(dressing.tcAt(tt) + M.TP_BEFORE_TC_M))
      -- (22-nov, el usuario: "aparezco mirando a la calle cortada; hay que aparecer en una zona de fácil acceso"): por una
      -- calle abierta que llegue al TC, no por una cortada ni 100 m en línea recta
      local faceLat, faceLon = cur.tcLat, cur.tcLon
      local bl0, bo0, wl0, wo0 = M.spawnOnBefore(cur)   -- MARK:spawn-on-access
      if bl0 then atLat, atLon, faceLat, faceLon = bl0, bo0, wl0, wo0
      else
        local ol, oo = M.spawnBackFromTc(cur)
        if ol then atLat, atLon = ol, oo end
      end
      if not M.placeOnRoad(faceLat, faceLon, atLat, atLon, tt.spawnPoint ~= nil) then
        -- sin carretera del juego por ahí: en la calzada del control (que siempre está en carretera), unos metros
        -- antes, mirando al control
        local bl, bo = dressing.lineAt(tt, 0, -(dressing.tcAt(tt) + 12))
        if not (bl and M.placeOnRoad(cur.tcLat, cur.tcLon, bl, bo)) then
          -- (17-dic, Estepona: sin red de carreteras el coche acababa ENCIMA del TC, fichado solo y en un callejón) sin
          -- carretera del juego, por el acceso del tramo (memorizado o el propio trazado), 25 m antes del TC mirando a él;
          -- nunca encima del control (norma 7). MARK:no-graph-safe
          local back = dressing.tcAt(tt) + 25
          local sl, so = nil, nil
          if tt.before and tt.before.total and tt.before.total >= back then sl, so = dressing.lineAt(tt, 0, -back) end
          if sl then
            M.placeAt(sl, so, cur.tcLat, cur.tcLon)
            log('W', TAG, 'place: no road graph, car put on the stage access 25 m before the TC')
          else
            M.placeAt(cur.tcLat, cur.tcLon, cur.line and cur.line.lat or cur.tcLat, cur.line and cur.line.lon or cur.tcLon)
          end
        end
      end
    end,
    done = function()
      stage.holdJobs(false)
      local cur = stage.state()
      if cur and cur.tcLat and a.gpsSet and not cur.circuitMode then pcall(a.gpsSet, cur.tcLat, cur.tcLon, 'TC · ' .. s.title) end
      -- la pantalla de inicio (resumen, normas, ajustes, Iniciar); el coche espera congelado
      if cur and not noPre then M.preStart('stage', eventId, stageId, reverse)
      else
        freezeCar(false)
        if cur and cur.circuitMode then stage.gridGo()
        elseif cur then M.toast((es and 'Listo: para en el control horario para fichar.' or 'Ready: stop at the time control to check in.'), 8) end
      end
    end })
  if not ok then
    stage.holdJobs(false)
    M.toast((es and 'No se puede viajar ahora: ' or 'Cannot travel now: ') .. tostring(err), 6)
  else
    -- el menú (y el de pausa) fuera ya, debajo de la pantalla de carga: con el juego en pausa la carga no avanza
    M.uiClose()
  end
end

function M.uiStartRally(eventId, fromRun, force)
  if refuseIfBusy(force) then return end
  local a, full = api(), M.event(eventId)
  if not (a and full) then return end
  if S.pre or (loader.active() and not loader.covering()) then pcall(M.uiCancelStage) end
  stage.stop()
  -- los objetos de la carrera anterior (boxes, TC0 del parque) fuera: si no, al reiniciar quedaban dos TC juntos
  pcall(props.clear)
  S.box, S.park, S.tc0Done, S.forceRoad = nil, nil, nil, nil
  servicepark.tcSpot = nil
  local ok, err = rally.start(full, tonumber(fromRun), { onEnd = function() M.publishState() end,
    onReturnToBox = function()
      -- vuelta a box (primer tramo inverso): el parque de asistencia se monta otra vez, y se libera al empezar el siguiente tramo
      local site = S.park and S.park.site
      if not site then return end
      props.group = 'park'
      pcall(servicepark.build, site)
      props.group = nil
    end })
  if not ok then M.toast('Earth.Raid: ' .. tostring(err), 6) return end
  rally.state().lang = spanish() and 'es' or 'en'
  -- (18-nov) ya no se añaden apps a las disposiciones del jugador: las del juego van en earthRaidLoop/earthRaidStage
  S.target = { eventId = eventId }
  local rs = rally.state()
  local start = rs.it.start
  -- (26-nov) un aparcamiento elegido por el usuario cerca de la asistencia (servicepark.PREFER): se viaja a él, que es
  -- donde se monta el parque (si no, sus plazas no llegaban: «no site found» en Sierra Morena)
  if start then
    for _, pf in ipairs(servicepark.PREFER or {}) do
      local dy = (start[1] - pf.lat) * 111320
      local dx = (start[2] - pf.lon) * 111320 * math.cos(math.rad(start[1]))
      if dx * dx + dy * dy < (pf.reach or 3000) ^ 2 then start = { pf.lat, pf.lon } break end
    end
  end
  local lat, lon = a.position()
  local es = spanish()
  -- siempre con la pantalla de carga: el parque (boxes, TC0) se monta en ella aunque ya estés al lado
  if start and lat then
    -- al parque de asistencia con carga: el box se monta y el coche aparece en él, no en el monte
    loader.begin({ title = es and 'Parque de asistencia' or 'Service park', event = full.name, lang = es and 'es' or 'en', keepFrozen = true,
      fail = function(e)
        pcall(rally.stop)
        M.toast((es and 'No se puede viajar ahora: ' or 'Cannot travel now: ') .. tostring(e), 6)
        M.publishState()
      end,
      logo = full._base and full.logo and (full._base .. full.logo) or nil, tpLat = start[1], tpLon = start[2],
      description = M.loadingText(full, nil, es),
      near = { { start[1], start[2], 150 } },
      dress = function()
        props.group = 'park'   -- lo que se monte aquí es del parque de asistencia: se queda hasta que arranque el tramo
        local r1, r2 = (function()
        -- el parque de asistencia: en la mejor explanada cerca del punto del organizador (un aparcamiento, un
        -- descampado con salida a la carretera, llano: servicepark.lua), con sus boxes y el TC0 a la salida; si no
        -- hay sitio, el box de siempre junto a la asistencia
        local first = rs.it and rs.it.items and rs.it.items[1]
        local tw = first and first.stage and first.stage.start
        if S.box == nil then
          if not S.park then S.park = servicepark.search(start[1], start[2], tw and tw[1], tw and tw[2]) or false end
          if S.park and not servicepark.step(S.park, 8) then return 1 end
          local site = S.park and S.park.site
          -- el sitio queda lejos del coche (otro bloque de terreno): primero se viaja allí con BeamNG.Earth, que carga el
          -- suelo; montar y colocar sin él dejaba el coche a z = 0 (Trans Sierra Nevada, 20-nov)
          if site and not site.manual and not loader.hopped('park') then
            local pv = be:getPlayerVehicle(0)
            local pp = pv and pv:getPosition()
            if pp and (site.x - pp.x) ^ 2 + (site.y - pp.y) ^ 2 > M.HOP_M ^ 2 then
              local hla, hlo = a.toGeo(site.x, site.y, site.z or 0)
              if hla then return 1, { lat = hla, lon = hlo, key = 'park' } end
            end
          end
          if site and not site.manual and servicepark.graphReady and not servicepark.graphReady(site) then return 1 end
          if site then
            servicepark.surface = dressing.normSurface(full.surface)
            S.box = servicepark.build(site) or false
            pcall(stage.serviceTraffic, site.x, site.y)
            local ok, tc = pcall(servicepark.tc0, site, dressing)
            if ok and tc then rally.setTc0(tc.lat, tc.lon) else log('W', TAG, 'TC0: ' .. tostring(tc)) end
          end
          if not S.box then S.box = dressing.serviceBox(start[1], start[2], tw and tw[1], tw and tw[2]) or false end
          -- sin salida de aparcamiento: el TC0 se crea en la carretera más cercana y llana, junto al box
          if S.box and not S.tc0Done and not (rally.state() and rally.state().tc0) and not (S.park and S.park.site and S.park.site.manual) then
            S.tc0Done = true
            local okS, site2 = pcall(servicepark.roadSite, S.box.lat or start[1], S.box.lon or start[2], tw and tw[1], tw and tw[2])
            if okS and site2 then
              local ok2, tc2 = pcall(servicepark.tc0, site2, dressing)
              if ok2 and tc2 then rally.setTc0(tc2.lat, tc2.lon) else log('W', TAG, 'TC0 (road): ' .. tostring(tc2)) end
            end
          end
        end
        local pl, po = a.position()
        if pl then dressing.runJobsNear(pl, po, 2) end
        return (pl and dressing.pendingJobsNear(pl, po) or 0) + props.pump(loader.PUMP_MS)
        end)()
        props.group = nil
        return r1, r2
      end,
      place = function()
        -- de cara al primer control horario (norma 17-nov: orientado hacia el siguiente TC)
        local first = rs.it and rs.it.items and rs.it.items[1]
        local tw = first and first.stage and first.stage.start
        -- (si el parque no dio suelo firme, la segunda vez se coloca en la carretera de la asistencia)
        -- (26-nov) antes de soltar el coche, el parque a la altura del suelo ya cargado (Córdoba: parches de BeamNG.Earth
        -- 29 m por encima del terreno; montado antes de que llegaran, quedaba enterrado y el coche caía al vacío)
        if S.box and S.box.lat then pcall(props.reground, S.box.lat, S.box.lon, 350, true) end
        -- (26-nov) sin aparcamiento (Trans Sierra Nevada) el box y el TC0 quedaban juntos: el coche aparecía en el TC0 y se
        -- fichaba solo. Entonces se sale 40 m antes del TC0, por la carretera, mirando a él (como en el juego: se llega al TC0)
        do
          local R0 = rally.state()
          local t0 = R0 and R0.tc0
          if S.box and t0 and S.box.lat and not (S.park and S.park.site and S.park.site.stalls) then
            local k = math.cos(math.rad(t0[1])) * 111195
            local dd = math.sqrt(((S.box.lat - t0[1]) * 111195) ^ 2 + ((S.box.lon - t0[2]) * k) ^ 2)
            if dd < 25 and tw then
              local vx, vy = (tw[2] - t0[2]) * k, (tw[1] - t0[1]) * 111195
              local vl = math.sqrt(vx * vx + vy * vy)
              if vl > 1 then
                local bl, bo = t0[1] - vy / vl * 40 / 111195, t0[2] - vx / vl * 40 / k
                if M.placeOnRoad(t0[1], t0[2], bl, bo) then return true end
              end
            end
          end
        end
        if S.box and not S.forceRoad then return M.placeAt(S.box.lat, S.box.lon, S.box.faceLat or (tw and tw[1]), S.box.faceLon or (tw and tw[2])) end
        return M.placeOnRoad(start[1], start[2])
      end,
      onGroundFail = function(n)
        if n >= 2 then S.forceRoad = true end
        log('W', TAG, 'service park: the car did not stand on solid ground; ' .. (n >= 2 and 'using the road at the service point' or 'travelling again'))
      end,
      done = function() if rally.active() and not S.noPre then M.preStart('rally', eventId) else freezeCar(false) end end })
    rally.hold(true)
    M.uiClose()
  else
    M.preStart('rally', eventId)
  end
end

-- ---- la pantalla de inicio (como la del modo rally del juego): tras la carga, con el coche parado en el box o antes
-- del control, el resumen, las normas y los ajustes; Iniciar suelta el coche. Petición del usuario, 19-nov: "los
-- Ajustes quitarlos de este menú y ponerlos en otro menú que aparece después de la pantalla de carga".
function M.preStart(kind, eventId, stageId, reverse)
  if S.noPre then return end
  S.pre = { kind = kind, eventId = eventId, stageId = stageId, reverse = reverse == true }
  -- circuito cerrado (la meta junto a la salida): el número de vueltas se elige aquí
  local cur = kind == 'stage' and stage.state() or nil
  if cur and cur.circuit then S.pre.circuit, S.pre.laps, S.pre.lapKm = true, cur.laps or 1, (cur.track and cur.track.total or 0) / 1000 end
  freezeCar(true)
  if kind == 'rally' then rally.hold(true) end
  U.sel, U.open = eventId, true
  navigate('earthRaidStart')
  M.publishState()
end
-- vueltas del circuito (pantalla de inicio)
function M.uiSetLaps(n)
  if not (S.pre and S.pre.circuit) then return end
  S.pre.laps = stage.setLaps(n) or S.pre.laps
  M.publishState()
end
-- Iniciar
function M.uiPreGo()
  local p = S.pre
  if not p then M.uiClose() return end
  S.pre = nil
  freezeCar(false)
  local es = spanish()
  if p.kind == 'rally' then
    local rs = rally.state()
    rally.hold(false)
    if rs then
      M.toast((es and 'Rally completo: sales de la asistencia a las ' or 'Full rally: you leave the service park at ')
        .. rally.hhmm(rs.startMin * 60) .. (es and ' (Mayús+E: salir ya).' or ' (Shift+E: leave now).'), 10)
    end
  elseif stage.state() and stage.state().circuitMode then
    stage.gridGo()
  else
    M.toast((es and 'Listo: para en el control horario para fichar.' or 'Ready: stop at the time control to check in.'), 8)
  end
  M.uiClose()
end
-- la flecha de volver: se deja el tramo (o el rally) y se vuelve a la ficha del evento
function M.uiPreBack()
  if S.pre then S.pre = nil freezeCar(false) M.uiCancelStage() end
  M.uiOpen()
end
-- la pantalla se cerró sin Iniciar (Esc): como volver, sin abrir el menú
function M.uiPreLeft()
  if S.pre then S.pre = nil freezeCar(false) M.uiCancelStage() end
end
function M.uiSkipLiaison()
  local ok = rally.skipLiaison()
  M.toast(ok and (spanish() and 'Enlace saltado: llegas al control a tu hora.' or 'Liaison skipped: you reach the control on time.')
    or (spanish() and 'Ahora no hay un enlace que saltar.' or 'No liaison to skip right now.'), 6)
  if ok then M.uiClose() else M.publishState() end
end

function M.skipWait() return rally.skip() or stage.skipWait() end
function M.sendHud() stage.sendHud() rally.sendHud() end

-- ---- hooks del juego y de BeamNG.Earth -----------------------------------------------------------------------------


-- Versiones anteriores metían nuestra app (EarthRaidHud) y las notas visuales en las disposiciones de apps del jugador
-- (la de BeamNG.Earth, la radial...): se quitan, para no tocar el juego base
local function cleanLayouts()
  local L = rawget(_G, 'ui_appLayouts')
  if not (L and L.getAvailableLayouts and L.removeApp) then return end
  local ok, list = pcall(L.getAvailableLayouts)
  if not ok or type(list) ~= 'table' then return end
  local n = 0
  for _, lay in pairs(list) do
    local fn = type(lay) == 'table' and lay.filename
    if fn and not fn:find('earthRaid', 1, true) then
      for i = #(lay.apps or {}), 1, -1 do
        local a = lay.apps[i]
        if a.appName == M.HUD_APP or (a.appName == M.NATIVE_VISUAL and a.placement and a.placement.top == M.NOTES_TOP) then
          if pcall(L.removeApp, fn, i - 1) then n = n + 1 end
        end
      end
    end
  end
  if n > 0 then log('I', TAG, ('removed %d Earth.Raid apps from the player layouts'):format(n)) end
end
M.cleanLayouts = cleanLayouts

-- (6-dic) editor sencillo de pegatinas del coche Earth.Raid (ventana del juego): botón del panel
function M.uiStickerEditor()
  if not earthRaid_stickerEditor then extensions.load('earthRaid_stickerEditor') end
  if earthRaid_stickerEditor then earthRaid_stickerEditor.open() end
end

-- (6-dic) coche Earth.Raid: pegatinas, nombres y panel de las puertas también al subir al coche o al recargarlo (Ctrl+R),
-- no solo al empezar un tramo. Medio segundo después: los datos del vehículo aún no están listos al aparecer.
function M.onVehicleSpawned(vid)
  -- (17-dic, el usuario: «al iniciar un rally y cambiar de coche, se mantenga la pegatina del rally y los nombres») al
  -- cambiar de coche con el selector el juego avisa de que ha aparecido ANTES de meter al jugador dentro: aún no hay coche
  -- del jugador y no se repintaba. Solo se descarta un coche que no es el del jugador. MARK:livery-on-replace
  local v = be:getPlayerVehicle(0)
  if v and v:getID() ~= vid then return end
  M.liveryRetry()
end
function M.onVehicleReplaced(vid) M.liveryRetry() end
function M.onVehicleSwitched(old, new) if new and new >= 0 then M.liveryRetry() end end

-- (7-dic, el usuario: «veo la skin del coche naranja sin las pegatinas») al arrancar el juego el coche aparece mientras
-- carga el mapa y un solo intento a los 0,5 s podía quedarse sin efecto (el material se recarga después). Se repite a los
-- 0,5, 3 y 8 s, y también al terminar de cargar el mapa. MARK:livery-retry
function M.liveryRetry()
  S.liveryJob = (S.liveryJob or 0) + 1
  local id = S.liveryJob
  pcall(function() core_jobsystem.create(function(job)
    for _, wait in ipairs({ 0.5, 2.5, 5 }) do
      job.sleep(wait)
      if S.liveryJob ~= id then return end
      pcall(function() require('earthRaid/livery').apply(nil) end)
    end
  end, 1) end)
end

function M.onExtensionLoaded()
  pcall(guide.restoreBlueLine)
  pcall(function()
    local n = require('earthRaid/props').purgeOrphans(true)
    pcall(function() require('earthRaid/stage').replayLookRestore() end)   -- MARK:replay-look (cierre en mitad)
    if n > 0 then log('I', TAG, 'removed ' .. n .. ' leftover objects') end
  end)
  M.loadIndex()
  pcall(cleanLayouts)
  refresh()
  if settings.get().recModsAuto ~= false then pcall(M.enableRecommended) pcall(M.enableVoiceMods) end
  S.earthLevel = M.isEarthLevel()
  online.MOD_VERSION = M.VERSION
  online.onChange = function()
    -- (F3b) al conectar, el apodo guardado en el companion; al desconectar se vuelve a pedir la próxima vez
    local st = online.model().state
    if st == 'ready' and not OP.asked then playerAsk() elseif st ~= 'ready' then OP.asked = false end
    M.publishState()
  end
  stage.onFinished = submitRun
  pcall(online.setEnabled, settings.get().online == true)
  log('I', TAG, 'Earth.Raid ' .. M.VERSION .. ' loaded (' .. S.reason .. ')')
end

M.TP_BEFORE_TC_M = 100
M.HOP_M = 80                 -- un parque a más de esto del coche: primero se viaja allí
-- la carretera que sale de la salida del tramo hacia fuera, por el enlace del organizador que la toca (o nil)
function M.roadFromStart(full, s)
  local f = s.path and s.path[1]
  if not f then return nil end
  local k = math.cos(math.rad(f[1]))
  local function d(p) return math.sqrt(((p[2] - f[2]) * 111195 * k) ^ 2 + ((p[1] - f[1]) * 111195) ^ 2) end
  local best, bd = nil, 80
  for _, l in ipairs(full.liaisons or {}) do
    if l.path and #l.path >= 2 then
      if d(l.path[1]) < bd then best, bd = l.path, d(l.path[1]) end
      if d(l.path[#l.path]) < bd then
        local rev = {}
        for i = #l.path, 1, -1 do rev[#rev + 1] = l.path[i] end
        best, bd = rev, d(l.path[#l.path])
      end
    end
  end
  if not best then return nil end
  local pts = { f }
  for _, p in ipairs(best) do pts[#pts + 1] = p end
  local ok, tr = pcall(geo.track, pts)
  return ok and tr or nil
end
function M.snapAfter(lat, lon) S.afterTp = { lat = lat, lon = lon, snap = true, noGps = true } end
-- El coche, en la calzada de la carretera más cercana (en su carril, el derecho si es de doble sentido), mirando hacia
-- (lat, lon): nunca en el monte ni dentro de una casa tras un teletransporte
-- el coche en (lat, lon), en el suelo, mirando hacia (faceLat, faceLon) (el box del parque de asistencia)
-- Altura del suelo fiable en (x, y). BeamNG.Earth carga el terreno por bloques alrededor del coche: fuera del bloque
-- cargado el juego devuelve 0 o basura (20-nov, Trans Sierra Nevada: el coche se colocó a z = 0 en un aparcamiento a
-- 492 m, en un bloque sin cargar, y cayó al vacío). ref = una altura que ya se sabe buena (la del coche tras el viaje):
-- una altura a más de GROUND_TOL_M de ella no vale. Devuelve nil si no hay suelo fiable: quien llama espera o viaja.
M.GROUND_TOL_M = 40
local function plausible(h, ref, tol)
  return type(h) == 'number' and h > -1e5 and h < 1e5 and (ref == nil or math.abs(h - ref) <= (tol or M.GROUND_TOL_M))
end
-- tol: cuánto puede distar en vertical de ref (por defecto GROUND_TOL_M; más margen si el punto queda lejos del coche)
function M.groundZ(x, y, ref, tol)
  if ref ~= nil and not (plausible(ref) and ref > M.VOID_Z) then ref = nil end
  local tz = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
  -- (26-nov) con un parche de BeamNG.Earth por encima del terreno, el suelo es el parche (Córdoba: 101 m sobre 72 m)
  do
    local okG, g = pcall(props.trueGround, x, y)
    if okG and g and type(tz) == 'number' and g > tz + 1.0 then tz = g end
  end
  if not plausible(tz, ref, tol) then tz = nil end
  local base = tz or ref
  if not base then return nil end
  -- la superficie sólida de verdad (calzada, aparcamiento) justo sobre el terreno: nunca el techo de un edificio
  for _, up in ipairs({ 0.6, 2.5 }) do
    local hz = be:getSurfaceHeightBelow(vec3(x, y, base + up))
    if plausible(hz, base, 6) then return hz end
  end
  return tz
end
function M.placeAt(lat, lon, faceLat, faceLon)
  local a, v = api(), be:getPlayerVehicle(0)
  if not (a and v and lat) then return false end
  local x, y = a.toGame(lat, lon, 0)
  local fx, fy = a.toGame(faceLat or lat, faceLon or lon, 0)
  local cp = v:getPosition()
  -- (26-nov) en una zona con parches de BeamNG.Earth (el suelo por encima del terreno), si el parche de este punto aún no
  -- ha llegado se espera: soltar el coche en el terreno de debajo lo dejaba cayendo (parque de Sierra Morena)
  do
    local th = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
    local okG, g = pcall(props.trueGround, x, y)
    -- el parche ya se ve pero su colisión aún no está (BeamNG.Earth la rehace después): el coche lo atravesaba
    if type(th) == 'number' and okG and g and g > th + 1.0 then
      local okR, d = pcall(castRayStatic, vec3(x, y, g + 5), vec3(0, 0, -1), 12)
      if not (okR and type(d) == 'number' and d < 7) then
        log('W', TAG, 'placeAt: the ground patch has no collision yet')
        return false
      end
    end
    if type(th) == 'number' and okG and (not g or g <= th + 1.0) then
      for k = 0, 7 do
        local ang = k * math.pi / 4
        local okN, gn = pcall(props.trueGround, x + 45 * math.cos(ang), y + 45 * math.sin(ang))
        local tn = core_terrain.getTerrainHeight(vec3(x + 45 * math.cos(ang), y + 45 * math.sin(ang), 0))
        if okN and gn and type(tn) == 'number' and gn > tn + 1.0 then
          log('W', TAG, 'placeAt: the ground patch here has not arrived yet')
          return false
        end
      end
    end
  end
  local z = M.groundZ(x, y, cp.z, M.GROUND_TOL_M + 0.35 * math.sqrt((x - cp.x) ^ 2 + (y - cp.y) ^ 2))
  if not z then
    log('W', TAG, 'placeAt: no reliable ground yet')
    return false
  end
  local dir = vec3((fx or x + 1) - x, (fy or y) - y, 0)
  if dir:length() < 0.1 then dir = vec3(1, 0, 0) end
  -- (28-nov) centrado por la carrocería, no por el punto de referencia del coche (props.bodyLateral). MARK:body-center
  do
    local L = props.bodyLateral(v)
    if math.abs(L) >= 0.05 then
      local dn = dir:normalized()
      x, y = x - dn.y * L, y + dn.x * L
    end
  end
  spawn.safeTeleport(v, vec3(x, y, z + 0.3), quatFromDir(dir:normalized(), vec3(0, 0, 1)), nil, nil, false, nil, true)
  -- (29-nov, auditoría, Sierra Morena) safeTeleport da por ocupado el hueco del box (la caja del toldo de la carpa lo
  -- cubre entero) y aparta el coche 2-3 m, justo contra un poste. Si lo ha movido, se devuelve a su sitio exacto con la
  -- orientación que ya tiene (setPositionRotation con quatFromDir lo giraría al revés). MARK:place-exact
  M._placeFix = { vid = v:getID(), x = x, y = y, z = z, t = 0.6 }
  return true
end
function M.placeFixTick(dt)
  local f = M._placeFix
  if not f then return end
  f.t = f.t - (dt or 0)
  if f.t > 0 then return end
  M._placeFix = nil
  local v = be:getObjectByID(f.vid)
  if not v then return end
  local p = v:getPosition()
  local d = math.sqrt((p.x - f.x) ^ 2 + (p.y - f.y) ^ 2)
  if d > 0.6 and d < 6 then
    local q = quat(v:getRotation())
    v:setPositionRotation(f.x, f.y, f.z + 0.3, q.x, q.y, q.z, q.w)
    pcall(function() v:queueLuaCommand('obj:setVelocity(0,0,0)') end)
    log('I', TAG, ('placeAt: safeTeleport moved the car %.1f m, put back on its spot'):format(d))
  end
end

-- Red de seguridad (20-nov): el coche nunca cae al vacío. Cada segundo, si está sobre suelo firme se anota el sitio; si
-- cae en picado (o está bajo el nivel del mundo), vuelve al último sitio bueno con un aviso (en un tramo cronometrado,
-- con la penalización de recuperar el coche).
M.FALL_VZ, M.FALL_S, M.VOID_Z = -38, 1.0, -400
local fall = { t = 0, ok = nil, bad = 0 }
-- (28-nov, el usuario: «estoy volando y no funciona el protector de caídas; evita que pueda pasar») MARK:fall-guard-v2
-- Antes solo vigilaba durante un tramo o un rally: fuera de ellos (o con el coche soltado donde BeamNG.Earth aún no había
-- cargado el suelo) caía sin fin. Ahora vigila siempre en un mapa de BeamNG.Earth, y solo suelta el coche donde el suelo
-- está cargado de verdad: el último sitio firme o, si no lo hay, el nodo de carretera más cercano. Si el suelo de ese sitio
-- aún no ha llegado, para la física (el coche queda quieto en el aire) hasta que llegue, y entonces lo suelta encima.
local function earthLevel()
  local ok, f = pcall(getMissionFilename)
  return ok and type(f) == 'string' and f:find('beamng_earth', 1, true) ~= nil
end
-- suelo cargado en (x, y) cerca de la altura esperada zRef (un rayo desde arriba; sin cargar, los rayos dan con el plano
-- vacío de z = 0 o con nada)
local function firmGround(x, y, zRef)
  local top = (zRef or 0) + 60
  local ok, d = pcall(castRayStatic, vec3(x, y, top), vec3(0, 0, -1), 160)
  if not (ok and type(d) == 'number' and d < 160) then return nil end
  local z = top - d
  if zRef and math.abs(z - zRef) > 3 then return nil end
  return z
end
local function nearestNode(p)
  local ok, m = pcall(map.getMap)
  if not (ok and m and m.nodes) then return nil end
  local best, bd = nil, math.huge
  for _, n in pairs(m.nodes) do
    local q = n.pos
    if q then
      local d = (q.x - p.x) ^ 2 + (q.y - p.y) ^ 2
      if d < bd then best, bd = q, d end
    end
  end
  return best and { x = best.x, y = best.y, z = best.z, q = quat(0, 0, 0, 1) } or nil
end
local function dropAt(v, t, z)
  pcall(function() spawn.safeTeleport(v, vec3(t.x, t.y, z + 0.4), t.q or quat(0, 0, 0, 1), nil, nil, false, nil, true) end)
  pcall(function() v:queueLuaCommand('obj:setVelocity(0,0,0)') end)
end
function M.fallGuard(dt)
  local v = be:getPlayerVehicle(0)
  if not v then return end
  local inEvent = stage.active() or rally.active() or loader.active() or S.pre
  if not inEvent and not earthLevel() then fall.ok = nil fall.bad = 0 fall.wait = nil return end
  local es = spanish()
  -- esperando a que cargue el suelo del sitio de rescate, con la física parada
  if fall.wait then
    fall.waitT = (fall.waitT or 0) + (dt or 0)
    if fall.waitT >= 0.5 then
      fall.waitT = 0
      local w = fall.wait
      local z = firmGround(w.x, w.y, w.z)
      if z then
        dropAt(v, w, z)
        pcall(function() be:setSimulationTimeScale(fall.scale or 1) end)
        fall.wait, fall.bad, fall.ok = nil, 0, { x = w.x, y = w.y, z = z, q = w.q }
        M.toast(es and 'Suelo cargado: coche recuperado.' or 'Ground loaded: car recovered.', 4)
        if stage.active() then pcall(stage.onReset) end
      end
    end
    return
  end
  local p, vel = v:getPosition(), v:getVelocity()
  local falling = p.z < M.VOID_Z or vel.z < M.FALL_VZ
  if falling then
    fall.bad = fall.bad + (dt or 0)
    if fall.bad >= M.FALL_S and not loader.active() then
      fall.bad = 0
      local t = fall.ok or nearestNode(p)
      local z = t and firmGround(t.x, t.y, t.z)
      if z then
        dropAt(v, t, z)
        M.toast(es and 'Caída al vacío: coche recuperado en el último sitio firme.' or 'Fell into the void: car recovered at the last solid spot.', 6)
        log('W', TAG, ('fall guard: recovered from z=%.0f'):format(p.z))
        if stage.active() then pcall(stage.onReset) end
      else
        -- el suelo de ahí aún no ha cargado: física parada y el coche sobre el sitio hasta que llegue
        t = t or { x = p.x, y = p.y, z = nil, q = quat(0, 0, 0, 1) }
        fall.wait, fall.waitT = t, 0
        local okS, sc = pcall(function() return be:getSimulationTimeScale() end)
        fall.scale = (okS and sc and sc > 0) and sc or 1
        dropAt(v, t, (t.z or 0) + 3)
        pcall(function() be:setSimulationTimeScale(0) end)
        M.toast(es and 'Caída al vacío: esperando a que cargue el suelo…' or 'Fell into the void: waiting for the ground to load…', 6)
        log('W', TAG, ('fall guard: waiting for ground at %.0f, %.0f'):format(t.x, t.y))
      end
    end
    return
  end
  fall.bad = 0
  fall.t = fall.t + (dt or 0)
  if fall.t >= 1 then
    fall.t = 0
    local hz = be:getSurfaceHeightBelow(vec3(p.x, p.y, p.z + 1.5))
    if type(hz) == 'number' and hz > -1e5 and p.z - hz < 2.5 and vel:length() < 60 then
      local ok, rot = pcall(function() return quat(v:getRotation()) end)
      fall.ok = { x = p.x, y = p.y, z = p.z, q = ok and rot or quat(0, 0, 0, 1) }
    end
  end
end

-- Dónde se suelta el coche al reiniciar/ir a un TC (22-nov, el usuario: "aparezco mirando a la calle de atrás, hacia la
-- ambulancia y la calle cortada; por ahí no puedo pasar"): desde el nodo de carretera del TC se camina hacia ATRÁS (lejos de la
-- salida) por la red, sin tomar nunca una calle cortada por nosotros (cinta, ambulancia), hasta M.SPAWN_BACK_M metros, y ahí se
-- pone el coche mirando al TC. Devuelve lat, lon, o nil (se usa el punto de siempre). MARK:spawn-open-v1
M.SPAWN_BACK_M = 90
-- (8-dic, el usuario en Montecarlo SS15, La Bollène-Vésubie: «el coche sale mirando hacia la ambulancia y no al TC, ni el
-- TC está de camino a la salida; es una norma que no podemos dejar pasar, sobre todo en núcleos urbanos») NORMA: se aparece
-- en el camino de acceso del propio tramo (track.before, la ruta que lleva por el TC a la salida), TP_BEFORE_TC_M antes del
-- TC, mirando por ese camino hacia el TC (no en línea recta al TC: en un pueblo eso elegía otra calle). La búsqueda hacia
-- atrás por el grafo (spawnBackFromTc) queda para cuando no hay camino de acceso o el punto no está en una carretera.
-- Devuelve el sitio y un punto 10 m más adelante por el camino (hacia donde mirar). MARK:spawn-on-access
function M.spawnOnBefore(st)
  local t = st and st.track
  if not (t and t.before and t.before.total and t.tcLat ~= false) then return nil end
  if type(t.spawnPoint) == 'table' and t.spawnPoint[1] then return nil end
  local tcB = dressing.tcAt(t)
  if t.before.total < tcB + 30 then return nil end
  local back = math.min(tcB + M.TP_BEFORE_TC_M, t.before.total - 5)
  local la, lo = dressing.lineAt(t, 0, -back)
  local wl, wo = dressing.lineAt(t, 0, -(back - 10))
  if not (la and wl) then return nil end
  local ok, onRoad = pcall(function()
    local a = api()
    local x, y = a.toGame(la, lo, 0)
    local z = core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0
    local n1, _, d = props.nearestRoad(x, y, z, 30)
    return n1 ~= nil and d ~= nil and d < 6
  end)
  if not (ok and onRoad) then return nil end
  return la, lo, wl, wo
end

function M.spawnBackFromTc(st)
  -- (2-dic, el usuario en TSN ruta-I) el sitio que marcó en el paquete (spawnPoint), en el centro de la calzada mirando al TC
  local sp = st and st.track and st.track.spawnPoint
  if type(sp) == 'table' and sp[1] then return sp[1], sp[2] end
  local ok, la, lo = pcall(function()
    local a = api()
    local m = map.getMap()
    if not (a and st and st.tcLat and st.track and m and m.nodes) then return nil end
    local tx, ty = a.toGame(st.tcLat, st.tcLon, 0)
    local t = st.track
    local sla, slo = geo.toGeo(t, t.pts[1][1], t.pts[1][2])
    local sx, sy = a.toGame(sla, slo, 0)
    local fx, fy = sx - tx, sy - ty
    local fl = math.sqrt(fx * fx + fy * fy)
    if fl < 5 then return nil end
    fx, fy = fx / fl, fy / fl
    local cur, bd = nil, 1e9
    for name, n in pairs(m.nodes) do
      local d = (n.pos.x - tx) ^ 2 + (n.pos.y - ty) ^ 2
      if d < bd then cur, bd = name, d end
    end
    if not cur or bd > 40 * 40 then return nil end
    -- NORMA (22-nov, el usuario: "he vuelto a salir mirando para la dirección contraria"): el sitio de aparición no puede
    -- depender de si los cortes ya estaban montados: antes de elegir calle se montan los cortes y el puesto médico de la zona
    pcall(dressing.closures, t, -300, 400)
    pcall(dressing.pumpMedic)
    local tapes = {}
    for _, it in ipairs(props.all()) do
      if it.closure and it.lat and (it.kind == 'tape' or it.kind == 'tape6' or it.kind == 'tape10' or it.kind == 'ambulance') then
        local gx, gy = a.toGame(it.lat, it.lon, 0)
        if gx then tapes[#tapes + 1] = { gx, gy } end
      end
    end
    local function closed(ax, ay, bx, by)
      local l = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
      for d = 4, math.min(l, 24), 4 do
        local px, py = ax + (bx - ax) * d / l, ay + (by - ay) * d / l
        for _, c in ipairs(tapes) do
          if (c[1] - px) ^ 2 + (c[2] - py) ^ 2 < 6 * 6 then return true end
        end
      end
      return false
    end
    local prev, walked = nil, 0
    local px, py = m.nodes[cur].pos.x, m.nodes[cur].pos.y
    local lx, ly = px, py
    local lastDx, lastDy = -fx, -fy
    for _ = 1, 40 do
      local c = m.nodes[cur]
      local best, bs = nil, -2
      local cands = {}
      for nb in pairs(props.neighbors(cur)) do
        local n = m.nodes[nb]
        if n and nb ~= prev then
          local dx, dy = n.pos.x - c.pos.x, n.pos.y - c.pos.y
          local l = math.sqrt(dx * dx + dy * dy)
          -- hacia atrás: nunca hacia la salida
          if l > 0.5 and (dx / l) * fx + (dy / l) * fy < 0.3 then cands[#cands + 1] = { name = nb, dx = dx / l, dy = dy / l, l = l, n = n } end
        end
      end
      -- en un cruce (2 o más salidas hacia atrás) se descarta la calle cortada; entre las abiertas, la más recta
      for _, cd in ipairs(cands) do
        if #cands < 2 or not closed(c.pos.x, c.pos.y, cd.n.pos.x, cd.n.pos.y) then
          local sc = cd.dx * lastDx + cd.dy * lastDy
          if sc > bs then best, bs = cd, sc end
        end
      end
      if not best then break end
      if walked + best.l >= M.SPAWN_BACK_M then
        local u = M.SPAWN_BACK_M - walked
        lx, ly = c.pos.x + best.dx * u, c.pos.y + best.dy * u
        walked = M.SPAWN_BACK_M
        break
      end
      walked = walked + best.l
      prev, cur = cur, best.name
      lx, ly = m.nodes[cur].pos.x, m.nodes[cur].pos.y
      lastDx, lastDy = best.dx, best.dy
    end
    if walked < 15 then return nil end
    local rl, ro = a.toGeo(lx, ly, 0)
    return rl, ro
  end)
  if ok and la then return la, lo end
  return nil
end

function M.placeOnRoad(lat, lon, atLat, atLon, centre)
  local a, v = api(), be:getPlayerVehicle(0)
  if not (a and v) then return false end
  local p = v:getPosition()
  if atLat then
    local x, y, z = a.toGame(atLat, atLon, 0)
    if x then p = vec3(x, y, (core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))) or p.z) end
  end
  local n1, n2, d = props.nearestRoad(p.x, p.y, p.z, 300)
  local m = map.getMap()
  if not (n1 and n2 and d and d < 300 and m.nodes[n1] and m.nodes[n2]) then return false end
  local A, B = m.nodes[n1].pos, m.nodes[n2].pos
  -- en un pueblo la carretera más cercana puede ser una calle que cruza: de las que pasan a pocos metros, la que va
  -- hacia el control horario (17-nov: el coche aparecía de cara a una pared en Ourense)
  pcall(function()
    local tx, ty = a.toGame(lat, lon, 0)
    if not tx then return end
    local wx, wy = tx - p.x, ty - p.y
    local wl = math.sqrt(wx * wx + wy * wy)
    if wl < 1 then return end
    wx, wy = wx / wl, wy / wl
    local best, bscore = nil, -1
    for _, sg in ipairs(props.roadsAt(p.x, p.y) or {}) do
      if not sg.virtual then
        local gx, gy = sg.bx - sg.ax, sg.by - sg.ay
        local gl2 = gx * gx + gy * gy
        if gl2 > 1 then
          local u = math.max(0, math.min(1, ((p.x - sg.ax) * gx + (p.y - sg.ay) * gy) / gl2))
          local dd = math.sqrt((p.x - sg.ax - gx * u) ^ 2 + (p.y - sg.ay - gy * u) ^ 2)
          local al = math.abs((gx * wx + gy * wy) / math.sqrt(gl2))
          local score = al - dd / 20
          if dd < 12 and score > bscore then best, bscore = sg, score end
        end
      end
    end
    if best and bscore > 0.5 then A, B = vec3(best.ax, best.ay, A.z), vec3(best.bx, best.by, B.z) end
  end)
  local sx, sy = B.x - A.x, B.y - A.y
  local L2 = sx * sx + sy * sy
  if L2 < 0.01 then return false end
  local u = math.max(0, math.min(1, ((p.x - A.x) * sx + (p.y - A.y) * sy) / L2))
  local cx, cy = A.x + sx * u, A.y + sy * u
  local L = math.sqrt(L2)
  local hx, hy = sx / L, sy / L
  local tx, ty = a.toGame(lat, lon, 0)
  if tx and ((tx - cx) * hx + (ty - cy) * hy) < 0 then hx, hy = -hx, -hy end
  local link = m.nodes[n1].links and m.nodes[n1].links[n2] or (m.nodes[n2].links and m.nodes[n2].links[n1])
  local r = m.nodes[n1].radius or 3
  local off = ((link and link.oneWay) or centre) and 0 or r * 0.5
  local px, py = cx + hy * off, cy - hx * off
  local cp = v:getPosition()
  local z = M.groundZ(px, py, cp.z, M.GROUND_TOL_M + 0.35 * math.sqrt((px - cp.x) ^ 2 + (py - cp.y) ^ 2))
  if not z then
    log('W', TAG, 'placeOnRoad: no reliable ground yet')
    return false
  end
  local q = quatFromDir(vec3(hx, hy, 0), vec3(0, 0, 1))
  spawn.safeTeleport(v, vec3(px, py, z + 0.3), q, nil, nil, false, nil, true)
  log('I', TAG, ('placed on the road (%.0f m from where it landed)'):format(math.sqrt((px - p.x) ^ 2 + (py - p.y) ^ 2)))
  return true
end

-- tras el teletransporte al box: GPS al control horario cuando el mundo ya está listo (BeamNG.Earth limpia el GPS
-- al teletransportar)
local function afterTeleport(dt)
  local tp = S.afterTp
  if not tp then return end
  tp.t = (tp.t or 0) + (dt or 0)
  local a = api()
  if tp.t > 4 and a and a.ready and a.ready() then
    if tp.snap then
      -- BeamNG.Earth deja el coche en el suelo unos segundos después del aviso: se coloca en la calzada y se vuelve a
      -- mirar dos veces más por si lo ha movido después
      tp.tries = (tp.tries or 0) + 1
      local v = be:getPlayerVehicle(0)
      local _, _, d = v and map.findClosestRoad(v:getPosition())
      -- con el tramo montado: justo M.TP_BEFORE_TC_M antes de su control horario, por la carretera real que llega a él
      local atLat, atLon
      local st = stage.state()
      if st and st.track and st.track.before and not tp.noGps then
        local t = st.track
        local need = dressing.tcAt(t) + M.TP_BEFORE_TC_M
        atLat, atLon = dressing.lineAt(t, 0, -need)
        -- mejor por una calle abierta que llega al TC, cerca de él (si se puede), y no 100 m por una cortada
        local bl0, bo0, wl0, wo0 = M.spawnOnBefore(st)   -- MARK:spawn-on-access
        if bl0 then atLat, atLon = bl0, bo0 tp.faceLat, tp.faceLon = wl0, wo0
        else
          local ol, oo = M.spawnBackFromTc(st)
          if ol then atLat, atLon = ol, oo end
        end
        if st.tcLat then tp.lat, tp.lon = st.tcLat, st.tcLon end
      end
      if atLat and not tp.atDone then
        tp.atDone = true
        local okS, err = pcall(M.placeOnRoad, tp.faceLat or tp.lat, tp.faceLon or tp.lon, atLat, atLon, st.track.spawnPoint ~= nil)
        if not okS then log('W', TAG, 'place on road: ' .. tostring(err)) end
      elseif not d or d > 2.5 then
        local okS, err = pcall(M.placeOnRoad, tp.lat, tp.lon)
        if not okS then log('W', TAG, 'place on road: ' .. tostring(err)) end
      end
      if tp.tries < 3 then tp.t = 1 if tp.tries == 1 and a.gpsSet and not tp.noGps then pcall(a.gpsSet, tp.lat, tp.lon, tp.name) end return end
    end
    S.afterTp = nil
    if a.gpsSet and not tp.noGps and not tp.snap then pcall(a.gpsSet, tp.lat, tp.lon, tp.name) end
  elseif tp.t > 120 then S.afterTp = nil end
end

-- El diseño de apps de rally mientras hay un tramo o un rally en marcha (como el juego en sus rallies): cronómetro y
-- notas, volante, pedales, fuerzas g, cuentakilómetros, daños; sin minimapa (manda el copiloto). Al terminar, el de antes.
-- las disposiciones de apps del rally del juego (rallyModeStage y rallyModeLoop) con los créditos del mapa
M.RACE_LAYOUT = '/settings/ui_apps/layouts/default/earthRaidStage.uilayout.json'
M.LOOP_LAYOUT = '/settings/ui_apps/layouts/default/earthRaidLoop.uilayout.json'
M.HC_LAYOUT = '/settings/ui_apps/layouts/default/earthRaidHardcore.uilayout.json'
local vhud = require('earthRaid/vhud')
local guard = require('earthRaid/guard')
local regiontraffic = require('earthRaid/regiontraffic')
-- tráfico con coches de la zona del mundo donde estás (solo en mapas de BeamNG.Earth y si el ajuste está puesto)
local function regionTrafficOn() return S.earthLevel == true and settings.get().regionalTraffic ~= false end
local audit = require('earthRaid/audit')
M.audit = audit
local layoutT = 0
local function raceLayout(dt)
  layoutT = layoutT + (dt or 0)
  if layoutT < 1 then return end
  layoutT = 0
  local L = rawget(_G, 'ui_appLayouts')
  if not (L and L.getCurrentLayout and L.setCurrentLayout) then return end
  -- el diseño de rally del juego es fijo (no es un ajuste: vanilla no lo tiene); en hardcore, el mínimo
  local on = stage.active() or rally.active()
  local cur = L.getCurrentLayout()
  local curName = type(cur) == 'table' and cur.filename or nil
  local want = settings.get().hardcore and M.HC_LAYOUT or (vhud.wantsStageLayout(stage) and M.RACE_LAYOUT or M.LOOP_LAYOUT)
  local function ours(n) return n == M.RACE_LAYOUT or n == M.LOOP_LAYOUT or n == M.HC_LAYOUT end
  if on then
    if curName ~= want then
      if not S.prevLayout or ours(S.prevLayout) then
        if not ours(curName) then S.prevLayout = curName end
      end
      if not L.setCurrentLayout(want) then
        log('W', TAG, 'race layout not found: ' .. want)
        S.layoutFailed = true
      end
    end
  elseif S.prevLayout then
    if ours(curName) then pcall(L.setCurrentLayout, S.prevLayout) end
    S.prevLayout = nil
  elseif ours(curName) then
    -- (26-nov) sin la disposición anterior guardada (p. ej. tras recargar el mod a mitad de un rally) se quedaba la del
    -- rally con el reloj parado: la que toca por el estado del juego
    if L.resetUsedLayout then pcall(L.resetUsedLayout) end
  end
end

-- Modo hardcore: sin reparar ni restablecer el coche (las acciones del juego se filtran), sin la línea azul ni las
-- flechas del GPS; la voz del copiloto y el HUD mínimo (settings.lua las notas, la línea de carrera...; layout aparte)
local hcOn = false
local HC_GROUPS = { 'vehicleTeleporting', 'resetPhysics', 'vehicleRecovery', 'vehicleMenues', 'physicsControls', 'vehicleSwitching',
  'miniMap', 'bigMap', 'aiControls' }
local function hardcoreTick()
  local want = settings.get().hardcore == true and (stage.active() or rally.active() or loader.active() or S.pre ~= nil)
  if want == hcOn then return end
  hcOn = want
  local F = rawget(_G, 'core_input_actionFilter')
  if F and F.setGroup and F.addAction then
    local list = {}
    local T = F.getActionTemplates and F.getActionTemplates() or {}
    for _, k in ipairs(HC_GROUPS) do for _, a in ipairs(T[k] or {}) do list[#list + 1] = a end end
    pcall(F.setGroup, 'earthRaidHardcore', list)
    pcall(F.addAction, 0, 'earthRaidHardcore', want)
  end
  pcall(guide.hideNav, want)
  log('I', TAG, 'hardcore ' .. (want and 'on' or 'off'))
end
function M.hardcoreActive() return hcOn end

-- (24-nov, el usuario) Carga rápida: durante la pantalla de carga se activa «Full priority loading» de BeamNG.Earth (el mundo
-- se construye con todos los recursos) y al acabar se deja como lo tenía el jugador.
local prio = { was = nil }
local function loadPriority(on)
  local es = rawget(_G, 'beamngEarth_settings')
  if not (es and es.get and es.set) then return end
  if on and prio.was == nil then
    local ok, cur = pcall(es.get, 'teleportPriority')
    if not ok then return end
    prio.was = cur == true
    if not prio.was then pcall(es.set, 'teleportPriority', true) end
  elseif not on and prio.was ~= nil then
    if not prio.was then pcall(es.set, 'teleportPriority', false) end
    prio.was = nil
  end
end

-- (27-nov, el usuario: «sigo escuchando el coche con la pantalla de carga; en el juego no pasa») mientras está la pantalla de
-- carga, el sonido del mundo (bus SimTime: coche, ambiente, tráfico) va en silencio; la interfaz se sigue oyendo. MARK:load-mute-v1
local loadMuted = false
M.LOAD_PAUSE_S = 8
local function loadMute(on)
  if on == loadMuted then return end
  loadMuted = on
  pcall(Engine.Audio.setBusMute, 'bus:/SimTime', on)
end
M.loadMute = loadMute

-- (7-dic) el minimapa del juego lo pinta Lua encima de la interfaz: ocultar las apps con CSS no lo quitaba y se veía
-- sobre la pantalla de carga. Mientras hay pantalla de carga se oculta (ui_apps_minimap_minimap.hide) y se ignoran sus
-- colocaciones; al terminar se vuelve a poner donde la app lo pidió por última vez
local MM = { hiding = false, last = nil, orig = nil, patched = nil }
local function minimapTick()
  local mm = rawget(_G, 'ui_apps_minimap_minimap')
  if not mm or type(mm.setDrawTransform) ~= 'function' then return end
  if MM.patched ~= mm.setDrawTransform then
    local orig = mm.setDrawTransform
    MM.orig = orig
    MM.patched = function(x, y, w, h, ...)
      MM.last = { x, y, w, h }
      if MM.hiding then return end
      return orig(x, y, w, h, ...)
    end
    mm.setDrawTransform = MM.patched
  end
  local want = loader.active()
  -- (9-dic, el usuario: «en el rally el minimapa no debería estar permitido; en todo caso una opción del menú, y en
  -- hardcore desactivado como toda ayuda») durante un tramo el minimapa se oculta salvo que el jugador lo active
  -- (ajuste `minimap`, apagado de serie; el modo hardcore lo apaga siempre). MARK:minimap-option
  if not want then
    pcall(function()
      local cur = stage.state()
      if cur and cur.phase and cur.phase ~= 'done' then
        local st = require('earthRaid/settings').get()
        if st.hardcore or not st.minimap then want = true end
      end
    end)
  end
  if want and not MM.hiding then
    MM.hiding = true
    pcall(mm.hide)
  elseif not want and MM.hiding then
    MM.hiding = false
    if MM.last and MM.orig then pcall(MM.orig, MM.last[1], MM.last[2], MM.last[3], MM.last[4]) end
  end
end

function M.onUpdate(dtReal, dtSim)
  do local okPf, pf = pcall(require, 'earthRaid/perf') if okPf and pf.update then pf.update(dtReal) end end   -- MARK:perf-watch
  do local pgI = package.loaded['earthRaid/pathgen'] if pgI and pgI.idleTick then pcall(pgI.idleTick) end end   -- MARK:deferred-restore
  pcall(minimapTick)
  -- (9-dic) menú abierto sin posición todavía: se vuelve a mandar el estado cada segundo hasta que Earth la tenga
  -- (antes los botones de inicio se quedaban grises aunque el mundo terminara de cargar). MARK:start-grey-fix
  if U.open and not S.uiHadPos then
    S.uiPosT = (S.uiPosT or 0) + (dtReal or 0)
    if S.uiPosT > 1 then S.uiPosT = 0 if S.earth == false or S.earth == nil then pcall(refresh) end pcall(M.publishState) end
  else S.uiPosT = 0 end
  pcall(online.tick, dtReal)   -- (antes del corte por repetición: el enlace con el companion sigue vivo)
  pcall(mpevent.tick, dtReal)  -- (5-dic) BeamMP: registra los mensajes del plugin de eventos en cuanto existen
  pcall(earthMapTick)          -- (5-dic) el mapa 3D de BeamNG.Earth, volando al rally cuando termina de abrirse
  pcall(activitiesTick)
  pcall(M.poiTick, dtReal)    -- (F2c) rallies cercanos en el mapa grande y en «Actividades cercanas»
  if S.earthLevel == nil then S.earthLevel = M.isEarthLevel() end
  if servicepark.tick then pcall(servicepark.tick, dtReal) end
  pcall(function() require('earthRaid/phys').parkTick(dtReal) end)
  -- (28-nov) repetición del juego en marcha (core_replay): el coche lo mueve la repetición. El tramo seguía cronometrando
  -- y el guardián sumaba sanciones (+160 s en 40 s de repetición): tramo, rally y guardián se congelan mientras dura.
  do
    local okR, rs = pcall(function() return core_replay and core_replay.getState() end)
    local wasReplay = S.replay
    S.replay = okR and rs == 'playback' or nil
    -- (10-dic, el usuario: «¿puedes quitar la ventana de tramo terminado durante la repetición para ver los objetos?») el
    -- HUD del mod (tramo terminado, crono) se oculta mientras dura la repetición y vuelve al salir. MARK:replay-hud
    if S.replay and not wasReplay then pcall(guihooks.trigger, 'EarthRaidHud', { phase = 'idle' }) end
    if wasReplay and not S.replay then pcall(stage.sendHud) end
    -- (10-dic) el montaje del último tramo, mientras se ve su repetición. MARK:replay-dressing
    if S.replay then
      if not stage.replayActive() then pcall(stage.replayBegin) end
      pcall(stage.replayTick, dtReal)
      -- (13-dic) las cámaras de rodaje (dbg.cam) también en la repetición: se quedaban clavadas donde empezó. MARK:replay-rig-cam
      pcall(function() local d = package.loaded['earthRaid/dbg'] if d and d.camTick then d.camTick(dtReal) end end)
      if not stage.replayActive() then pcall(stage.replayLook, true, dtReal) end   -- MARK:replay-look
      return
    elseif stage.replayActive() then
      pcall(stage.replayEnd)
    end
    if wasReplay and not S.replay then pcall(stage.replayLook, false) end
  end
  loadPriority(loader.active())
  loadMute(loader.active())
  -- (27-nov, el usuario: «se ha quedado colgado cargando») el cargador no avanza con el juego en pausa (BeamNG.Earth pausa
  -- mientras carga el terreno de un viaje). Si la pausa sigue más de LOAD_PAUSE_S s con Earth listo y sin recolocar el mundo
  -- (una pausa del menú o de perder el foco con la pantalla de carga puesta), se quita: la carga se quedaba parada para
  -- siempre (5 min en el shakedown). MARK:load-unpause-v1
  if loader.active() and simTimeAuthority and simTimeAuthority.getPause and simTimeAuthority.getPause() then
    S.loadPausedT = (S.loadPausedT or 0) + (dtReal or 0)
    if S.loadPausedT > M.LOAD_PAUSE_S then
      local a = rawget(_G, 'beamngEarth_api')
      local okR, ready = pcall(function() return a and a.ready() end)
      local okB, reb = pcall(function() return a and a.rebasing() end)
      if okR and ready and not (okB and reb) then
        S.loadPausedT = 0
        pcall(simTimeAuthority.pause, false)
        log('W', TAG, 'loading: the game was paused with Earth ready; resumed so the loading goes on')
      end
    end
  else S.loadPausedT = 0 end
  if not S.earthLevel and not (loader.active() or stage.active() or rally.active()) then return end
  pcall(afterTeleport, dtReal)
  pcall(M.placeFixTick, dtReal)
  pcall(M.fallGuard, dtReal)
  if audit.active() then pcall(audit.update, dtReal) end
  if not loader.active() and not audit.active() then
    pcall(guard.update, stage, rally, function()
      M.toast(spanish() and 'Cambio de vehículo durante el tramo: tramo anulado.' or 'Vehicle changed during the stage: stage cancelled.', 8)
      pcall(M.uiCancelStage)
    end, dtReal)
  end
  if loader.active() then
    local okLd, errLd = pcall(loader.update, dtReal or 0)
    if not okLd then log('W', TAG, 'loader: ' .. tostring(errLd)) loader.cancel() end
  end
  pcall(hardcoreTick)
  if not S.layoutFailed then
    local okL, errL = pcall(raceLayout, dtReal)
    if not okL then log('W', TAG, 'layout: ' .. tostring(errL)) S.layoutFailed = true end
  end
  -- (26-nov, MARK:park-fence-recheck-v1) las vallas del parque se vuelven a mirar con el grafo ya cargado: el camino de
  -- salida de boxes podía no estar aún cuando se vallaba y quedaba una valla en medio
  pcall(preloadPump, dtReal)
  S.pfT = (S.pfT or 0) + (dtReal or 0)
  if S.pfT > 4 and S.box then S.pfT = 0 pcall(servicepark.recheckFences) pcall(dressing.recheckTc0Cones) end   -- MARK:tc0-cones-road
  -- (el módulo de tráfico del juego se carga cuando hace falta: se mira de vez en cuando)
  S.rtT = (S.rtT or 0) + (dtReal or 0)
  if S.rtT > 3 then S.rtT = 0 pcall(regiontraffic.install, regionTrafficOn) end
  local ok, err = pcall(stage.update, dtSim or dtReal or 0, dtReal or 0)
  if not ok then log('W', TAG, 'stage: ' .. tostring(err)) end
  ok, err = pcall(rally.update, dtSim or dtReal or 0, dtReal or 0)
  if not ok then log('W', TAG, 'rally: ' .. tostring(err)) end
  S.timer = S.timer + (dtReal or 0)
  if S.timer < M.CHECK_S then return end
  S.timer = 0
  if not S.earth then refresh() end
  if S.earth then
    local ok, err = pcall(M.check)
    if not ok then log('W', TAG, 'check: ' .. tostring(err)) end
  end
end

-- las apps del rally del juego (vhud.lua): el stream 'rallyLoop' con nuestros datos, después de gameplay_rallyLoop
function M.onGuiUpdate()
  if not S.earthLevel then return end
  local ok, err = pcall(vhud.update, stage, rally, api())
  if not ok and not S.vhudErr then S.vhudErr = true log('W', TAG, 'vhud: ' .. tostring(err)) end
end
-- el botón de "interactuar" del juego (el icono del volante de las apps del rally): saltar la espera del control
function M.onGameplayInteract()
  if not S.earthLevel then return end
  pcall(M.skipWait)
end

function M.onBeamNGEarthWorldReady()
  S.timer = M.CHECK_S
  -- una vez por sesión: dónde está el menú (quien lo instala por primera vez no lo encuentra)
  if not S.hello then
    S.hello = true
    M.toast(spanish() and 'Earth.Raid listo: Esc → pestaña Earth.Raid.'
      or 'Earth.Raid ready: Esc → Earth.Raid tab.', 8)
  end
end
-- en un mapa sin BeamNG.Earth: avisar de que hace falta (si no, parece que el mod no hace nada)
-- En un mapa que no es de BeamNG.Earth (los rallies vanilla de Utah, Italia...) el mod queda dormido: sin avisos, sin
-- cambiar las apps de la pantalla ni el mod Racing Line, nada por fotograma (no debe tocar el juego base)
function M.isEarthLevel()
  local f = (getMissionFilename and getMissionFilename() or ''):lower()
  return f:find('beamng_earth', 1, true) ~= nil
end
function M.onClientPostStartMission()
  S.earthLevel = M.isEarthLevel()
  pcall(M.liveryRetry)
  if not S.earthLevel then
    pcall(M.uiCancelStage)
    pcall(guide.restoreAll)
    if S.prevLayout then
      local L = rawget(_G, 'ui_appLayouts')
      if L and L.setCurrentLayout then pcall(L.setCurrentLayout, S.prevLayout) end
      S.prevLayout = nil
    end
  end
end
function M.onClientEndMission() S.earthLevel = false pcall(guard.release) end
function M.onBeamNGEarthTeleported()
  S.timer = M.CHECK_S
  if S.afterTp then S.afterTp.t = 0 end
  loader.onTeleported()
  pcall(audit.onTeleported)
end
function M.onBeamNGEarthAddonOptions() readOptions() end
function M.onBeamNGEarthRebased() stage.onRebased() end
function M.onExtensionUnloaded() pcall(creditsHide, false) pcall(online.setEnabled, false) pcall(loadMute, false) pcall(guard.release) pcall(regiontraffic.uninstall) rally.stop() stage.stop() end
-- el menú de recuperación del juego: «poner de pie» es un volcado (flip), lo demás una recuperación
local flipAt = -10
function M.onRecoveryPromptButtonPressed(id)
  if id == 'flipUpright' or id == 'flipMission' then flipAt = os.clock() end
end
function M.onVehicleResetted(vid)
  if not S.earthLevel then return end
  local v = getPlayerVehicle(0)
  if v and v:getID() == vid then
    local kind = (os.clock() - flipAt < 3) and 'flip' or 'recovery'
    stage.onReset(kind) pcall(rally.onReset, kind)
  end
end

-- (28-nov, Suecia «Umeå Sprint» montado como tramo: los semáforos de tráfico de BeamNG.Earth que se quedan sin carretera
-- («Map node could not be set for signal instance») hacen fallar core_trafficSignals en CADA fotograma, y ese fallo corta
-- el onUpdate de todas las extensiones que van detrás (el mod y el MCP: el juego parecía colgado). Se vigila desde otro
-- gancho (onPreRender, que sigue vivo) y, si hay alguno inválido, se apagan los semáforos de tráfico. MARK:signals-guard
local sigT, sigOff = 0, false
function M.onPreRender(dtReal)
  sigT = sigT + (dtReal or 0)
  if sigT < 1 then return end
  sigT = 0
  pcall(function()
    local ts = rawget(_G, 'core_trafficSignals')
    if not (ts and ts.getInstances) then return end
    local bad = false
    for _, inst in pairs(ts.getInstances() or {}) do
      if type(inst) == 'table' and inst.road == nil then bad = true break end
    end
    if not bad then return end
    if ts.setActive then ts.setActive(false) end
    if not sigOff then
      sigOff = true
      log('W', 'earthRaid', 'traffic signals without a road found (BeamNG.Earth): traffic lights switched off to keep the game running')
    end
  end)
end

return M
