-- Earth.Raid: decoración dinámica del coche Earth.Raid (Hirochi Sunburst, decoraciones earthraid_asphalt/gravel/snow).
-- Al empezar un tramo pinta en las dos puertas delanteras un panel con el logo del rally que se corre y el apodo del
-- jugador (el de la clasificación online). La textura se genera con el motor de plantillas Skia del juego
-- (templateRenderPng, el mismo que dibuja las matrículas) sobre la textura base de la decoración, se guarda en /temp y se
-- asigna en caliente al material de la decoración. No toca archivos del mod; al reiniciar el juego vuelve la base.
--
-- Plantilla UV del Sunburst (4096x2048, medida en el juego el 6-dic): lateral izquierdo = isla de abajo (x 972-3102,
-- y 1330-2019, sin girar); lateral derecho = isla de arriba (y 29-718, girada 180°). La puerta delantera queda a un 38 %
-- del largo desde el morro; el panel va al 63 % del alto (por encima queda la ventanilla, sin pintura).

local M = {}
local TAG = 'earthRaid.livery'

M.FONT = '/art/earthRaid/brand/fonts/Montserrat-BlackItalic.ttf'
M.EMBLEM = '/art/earthRaid/brand/er_escudo.png'
M.DIR = '/temp/earthRaid/livery/'
M.SIZE = { 4096, 2048 }
M.FLAGS = '/earthRaid/flags/'
-- Puerta delantera (lateral: 2130x689 px en la textura). Como en las decoraciones del juego: la línea de nombres de
-- piloto y copiloto con sus banderas justo bajo la ventanilla (46 % del alto, algo adelantada para no pisar la banda
-- diagonal) y debajo el panel del rally (67 %).
-- Más alto que ancho en la textura: el lateral se estira en horizontal sobre el coche.
M.PANEL = { w = 400, h = 230 }
M.NAMES = { w = 540, h = 46 }
M.DOORS = {
  { rot = 0,   panel = { 1792, 1792 }, names = { 1680, 1648 } },   -- izquierda (isla de abajo, sin girar)
  { rot = 180, panel = { 1792, 256 },  names = { 1680, 400 } },    -- derecha (isla de arriba, girada 180°)
}

-- decoraciones del coche Earth.Raid: textura base, colores del panel y de la línea de nombres
M.SKINS = {
  earthraid_asphalt = { base = '/vehicles/sunburst2/earthraid/er_asphalt_b.color.png', panel = '#FFFFFF', ink = '#2B2D33', edge = '#FF6A00', names = '#FFFFFF' },
  earthraid_gravel  = { base = '/vehicles/sunburst2/earthraid/er_gravel_b.color.png',  panel = '#FFFFFF', ink = '#2B2D33', edge = '#2B2D33', names = '#2B2D33' },
  earthraid_snow    = { base = '/vehicles/sunburst2/earthraid/er_snow_b.color.png',    panel = '#FFFFFF', ink = '#2B2D33', edge = '#FF6A00', names = '#2B2D33' },
}

local seq = 0
local applied = {}   -- material -> archivo generado (para limpiar y restaurar)

local function skinOf(veh)
  local vd = veh and core_vehicle_manager and core_vehicle_manager.getVehicleData and core_vehicle_manager.getVehicleData(veh:getID())
  local cfg = vd and vd.config
  -- el árbol de piezas (partsTree) es lo que el juego tiene cargado; config.parts solo existe en algunos casos
  local node = cfg and cfg.partsTree and cfg.partsTree.children and cfg.partsTree.children.paint_design
  local pd = node and node.chosenPartName or (cfg and cfg.parts and cfg.parts.paint_design)
  if type(pd) ~= 'string' then return nil end
  local skin = pd:match('^sunburst2_skin_(earthraid_%a+)$')
  return skin and M.SKINS[skin] and skin or nil
end

-- Grupo absoluto centrado en (cx, cy). El giro del motor Skia solo funciona en cada elemento (no en un grupo): para la
-- puerta girada 180° cada elemento se coloca en espejo dentro del grupo y se gira sobre sí mismo.
local function place(kids, cx, cy, w, h, rot)
  if rot == 180 then
    for _, k in ipairs(kids) do
      local st = k.style
      if st.width then st.left, st.top = w - st.left - st.width, h - st.top - st.height end
      k.transform = { rotate = 180 }
    end
  end
  return { type = 'group', children = kids, style = { position = 'absolute', left = cx - w / 2, top = cy - h / 2, width = w, height = h } }
end

-- panel de una puerta: borde de color, fondo claro, logo del rally arriba y apodo abajo
local function panelNode(d, s, logo, nick)
  local w, h = M.PANEL.w, M.PANEL.h
  local kids = {
    { type = 'box', radius = 22, color = s.edge, style = { position = 'absolute', left = 0, top = 0, right = 0, bottom = 0 } },
    { type = 'box', radius = 16, color = s.panel, style = { position = 'absolute', left = 7, top = 7, right = 7, bottom = 7 } },
  }
  local logoH = nick and h * 0.52 or h * 0.80
  kids[#kids + 1] = { type = 'image', src = logo or M.EMBLEM,
    style = { position = 'absolute', left = w * 0.08, top = 16, width = w * 0.84, height = logoH } }
  if nick then
    kids[#kids + 1] = { type = 'text', text = nick, font = M.FONT, fontSize = 74, color = s.ink, fit = 'shrink', textAlign = 'center',
      style = { position = 'absolute', left = w * 0.06, top = 16 + logoH + 2, width = w * 0.88, height = h - logoH - 26 } }
  end
  return place(kids, d.panel[1], d.panel[2], w, h, d.rot)
end

-- línea de nombres bajo la ventanilla: [bandera] piloto   [bandera] copiloto (como en las decoraciones del juego)
local function flagFile(cc)
  if type(cc) ~= 'string' or #cc ~= 2 then return nil end
  local f = M.FLAGS .. cc:lower() .. '.png'
  return FS:fileExists(f) and f or nil
end

local function namesNode(d, s, crew)
  local w, h = M.NAMES.w, M.NAMES.h
  local kids, x = {}, 0
  local half = w / 2
  for i, p in ipairs(crew) do
    x = (i - 1) * half
    local fl = flagFile(p.country)
    if fl then
      kids[#kids + 1] = { type = 'image', src = fl, style = { position = 'absolute', left = x, top = h * 0.18, width = h * 0.95, height = h * 0.64 } }
    end
    local tx = x + (fl and h * 1.1 or 0)
    kids[#kids + 1] = { type = 'text', text = p.name, font = M.FONT, fontSize = 36, color = s.names, fit = 'shrink', textAlign = 'left',
      style = { position = 'absolute', left = tx, top = 0, width = half - (tx - x) - 12, height = h } }
  end
  return place(kids, d.names[1], d.names[2], w, h, d.rot)
end

local function logoOf(ev)
  local l = ev and ev.logo
  if type(l) ~= 'string' or l == '' then return nil end
  if l:sub(1, 1) ~= '/' then l = (ev._base or '/earthRaid/') .. l end
  return FS:fileExists(l) and l or nil
end

local function nickOf()
  local ok, n = pcall(function() return earthRaid_main and earthRaid_main.onlineNick and earthRaid_main.onlineNick() end)
  if ok and type(n) == 'string' and n ~= '' then return n end
  return nil
end

-- país del jugador (ajuste `country`, código ISO de 2 letras); sin él, la línea va sin bandera
local function countryOf()
  local ok, c = pcall(function() return require('earthRaid/settings').get().country end)
  return ok and type(c) == 'string' and #c == 2 and c:lower() or nil
end

-- Copiloto = la voz elegida: su nombre sale de la ficha del paquete (earthRaidCodriver.name o persona, sin el prefijo
-- «Earth.Raid ·» ni el paréntesis) y su país de earthRaidCodriver.country o del dialecto (es-ES -> es, en-US -> us).
function M.codriver()
  local ok, dir = pcall(function() return require('earthRaid/settings').voiceDir() end)
  local d = ok and dir and jsonReadFile(dir .. '/voicepack.json') or nil
  if type(d) ~= 'table' then return nil end
  local c = type(d.earthRaidCodriver) == 'table' and d.earthRaidCodriver or {}
  local name = c.name or tostring(d.persona or ''):gsub('^Earth%.Raid%s*·%s*', ''):gsub('%s*%b()%s*$', '')
  local region = tostring(d.dialect or ''):match('%a%a[%-_](%a%a)')
  local country = c.country or (region and region:lower())
  if country == 'uk' then country = 'gb' end
  if name == '' then return nil end
  return { name = name, country = country }
end

-- Pinta el panel y los nombres en el coche del jugador si lleva una decoración Earth.Raid.
-- opts (para pruebas): { logo = ruta, nick = texto, country = 'es', codriver = { name, country } }
function M.apply(ev, opts)
  opts = opts or {}
  if type(templateRenderPng) ~= 'function' then return false, 'no skia' end
  local veh = be:getPlayerVehicle(0)
  local skin = skinOf(veh)
  if not skin then return false, 'not an Earth.Raid livery' end
  local s = M.SKINS[skin]
  local mat = scenetree.findObject('sunburst2_main.skin.' .. skin)
  if not mat then return false, 'no material' end
  local logo, nick = opts.logo or logoOf(ev), opts.nick or nickOf()
  local crew = {}
  if nick then crew[#crew + 1] = { name = nick, country = opts.country or countryOf() } end
  local co = opts.codriver or M.codriver()
  if co then crew[#crew + 1] = co end
  local kids = {}
  for _, d in ipairs(M.DOORS) do
    kids[#kids + 1] = panelNode(d, s, logo, nick)
    if #crew > 0 then kids[#kids + 1] = namesNode(d, s, crew) end
  end
  local tpl = { size = M.SIZE, background = s.base, root = { children = kids } }
  seq = seq + 1
  -- nombre nuevo cada vez (también tras recargar el módulo): el juego no reutiliza una textura en caché
  local file = string.format('%s%s_%d_%d.png', M.DIR, skin, os.time(), seq)
  local ok, r = pcall(templateRenderPng, jsonEncode(tpl), 'diffuse', file)
  if not (ok and r and FS:fileExists(file)) then
    log('W', TAG, 'render failed: ' .. tostring(r))
    return false, 'render failed'
  end
  local old = applied[skin]
  mat:setField('baseColorMap', 1, file)
  mat:flush()
  mat:reload()
  applied[skin] = file
  if old and old ~= file then FS:removeFile(old) end
  log('I', TAG, string.format('%s: logo=%s nick=%s', skin, tostring(logo), tostring(nick)))
  return true
end

-- Vuelve a la textura base (sin panel) y borra los archivos generados
function M.restore()
  for skin, file in pairs(applied) do
    local mat = scenetree.findObject('sunburst2_main.skin.' .. skin)
    if mat then
      mat:setField('baseColorMap', 1, M.SKINS[skin].base)
      mat:flush()
      mat:reload()
    end
    FS:removeFile(file)
  end
  applied = {}
end

return M
