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
M.SPONSORS = '/art/earthRaid/brand/sponsors/'
-- pegatinas: las del mod y, si existe, la copia del jugador (editable, sobrevive a las actualizaciones)
M.STICKERS = { '/settings/earthRaid/stickers.json', '/vehicles/sunburst2/earthraid/stickers.json' }
-- zonas de la plantilla (px): laterales 972..3102 de largo; izquierdo y 1330..2019, derecho y 29..718 (girado 180°);
-- techo x 1842..3036, y 734..1314 (x+ = hacia atrás; mitad de abajo = lado izquierdo del coche)
M.SIDE = { x0 = 972, len = 2130, h = 689, yL = 1330, yR = 29 }
M.ROOF = { x0 = 1842, len = 1194, cy = 1024, h = 580 }   -- solo se ve de f 0,07 a 0,60 (luego luneta; delante, el parasol)
-- paragolpes (medidos en el juego el 6-dic): el delantero (isla 7) tiene x+ = hacia arriba del coche; el trasero (isla 3),
-- x+ = hacia abajo. En los dos el ancho del coche va a lo largo de y.
M.FRONT = { xTop = 432, xBot = 16, y0 = 461, y1 = 1587, rot = 90 }
M.REAR  = { xTop = 3544, xBot = 3838, y0 = 329, y1 = 1719, rot = -90 }
M.STRETCH = 1.3   -- el lateral se estira en horizontal sobre el coche: lo que se pinta en él se hace 1,3 veces más alto
-- Puerta delantera (lateral: 2130x689 px en la textura). Como en las decoraciones del juego: la línea de nombres de
-- piloto y copiloto con sus banderas justo bajo la ventanilla y dentro de la puerta delantera (f 0,26-0,48; la puerta va
-- de 0,23 a 0,50) y debajo el panel con el escudo del rally (el apodo ya va en la línea de nombres).
-- Más alto que ancho en la textura: el lateral se estira en horizontal sobre el coche.
M.PANEL = { h = 210, minW = 260, maxW = 440, pad = 14 }   -- el ancho se ajusta a la forma del logo del rally
M.NAMES = { w = 470, h = 46 }
M.DOORS = {
  { rot = 0,   panel = { 1760, 1785 }, names = { 1760, 1650 } },   -- izquierda (isla de abajo, sin girar)
  { rot = 180, panel = { 1760, 263 },  names = { 1760, 398 } },    -- derecha (isla de arriba, girada 180°)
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

-- Tamaño (ancho, alto) de un PNG o JPG leyendo su cabecera; nil si no se reconoce
local sizeCache = {}
function M.imageSize(path)
  if sizeCache[path] then return sizeCache[path][1], sizeCache[path][2] end
  local d = path and readFile(path)
  if not d or #d < 24 then return nil end
  local w, h
  if d:sub(2, 4) == 'PNG' then
    local function u32(i) local a, b, c, e = d:byte(i, i + 3) return ((a * 256 + b) * 256 + c) * 256 + e end
    w, h = u32(17), u32(21)
  elseif d:byte(1) == 0xFF and d:byte(2) == 0xD8 then
    local i = 3
    while i < #d - 8 do
      if d:byte(i) ~= 0xFF then break end
      local m = d:byte(i + 1)
      local len = d:byte(i + 2) * 256 + d:byte(i + 3)
      if m >= 0xC0 and m <= 0xCF and m ~= 0xC4 and m ~= 0xC8 and m ~= 0xCC then
        h = d:byte(i + 5) * 256 + d:byte(i + 6)
        w = d:byte(i + 7) * 256 + d:byte(i + 8)
        break
      end
      i = i + 2 + len
    end
  end
  if not (w and h and w > 0 and h > 0) then return nil end
  sizeCache[path] = { w, h }
  return w, h
end

-- Encaja una imagen en la caja (left, top, bw, bh) sin deformarla (con el estiramiento del lateral), centrada
local function fitImage(src, left, top, bw, bh, stretch)
  local iw, ih = M.imageSize(src)
  local w, h = bw, bh
  if iw then
    local ar = ih * (stretch or 1) / iw
    if bw * ar <= bh then w, h = bw, bw * ar else w, h = bh / ar, bh end
  end
  return { type = 'image', src = src, style = { position = 'absolute', left = left + (bw - w) / 2, top = top + (bh - h) / 2, width = w, height = h } }
end

-- Grupo absoluto centrado en (cx, cy). El giro del motor Skia solo funciona en cada elemento (no en un grupo): para la
-- puerta girada 180° cada elemento se coloca en espejo dentro del grupo y se gira sobre sí mismo.
local function place(kids, cx, cy, w, h, rot)
  if rot == 90 or rot == -90 then
    for _, k in ipairs(kids) do k.transform = { rotate = rot } end
  elseif rot == 180 then
    for _, k in ipairs(kids) do
      local st = k.style
      if st.width then st.left, st.top = w - st.left - st.width, h - st.top - st.height end
      k.transform = { rotate = 180 }
    end
  end
  return { type = 'group', children = kids, style = { position = 'absolute', left = cx - w / 2, top = cy - h / 2, width = w, height = h } }
end

-- panel de una puerta: borde de color, fondo claro y el escudo del rally lo más grande posible (la caja se ajusta a su forma)
local function panelNode(d, s, logo)
  local P = M.PANEL
  local src = logo or M.EMBLEM
  local h = P.h
  local inner = h - 2 * P.pad - 14
  local iw, ih = M.imageSize(src)
  local w = P.minW
  if iw then w = math.max(P.minW, math.min(P.maxW, inner * iw / (ih * M.STRETCH) + 2 * P.pad + 14)) end
  local kids = {
    { type = 'box', radius = 20, color = s.edge, style = { position = 'absolute', left = 0, top = 0, right = 0, bottom = 0 } },
    { type = 'box', radius = 14, color = s.panel, style = { position = 'absolute', left = 7, top = 7, right = 7, bottom = 7 } },
    fitImage(src, 7 + P.pad, 7 + P.pad, w - 14 - 2 * P.pad, inner, M.STRETCH),
  }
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
      kids[#kids + 1] = fitImage(fl, x, h * 0.1, h * 0.95, h * 0.8, M.STRETCH)
    end
    local tx = x + (fl and h * 1.1 or 0)
    kids[#kids + 1] = { type = 'text', text = p.name, font = M.FONT, fontSize = 36, color = s.names, fit = 'shrink', textAlign = 'left',
      style = { position = 'absolute', left = tx, top = 0, width = half - (tx - x) - 12, height = h } }
  end
  return place(kids, d.names[1], d.names[2], w, h, d.rot)
end

-- Pegatinas de stickers.json (ver la ayuda dentro del archivo)
local function stickerList()
  for _, f in ipairs(M.STICKERS) do
    if FS:fileExists(f) then
      local d = jsonReadFile(f)
      if type(d) == 'table' and type(d.stickers) == 'table' then return d.stickers, f end
      log('W', TAG, 'invalid stickers file: ' .. f)
    end
  end
  return {}
end

function M.stickers() return stickerList() end
function M.isEarthRaidCar() return skinOf(be:getPlayerVehicle(0)) ~= nil end

local function stickerNodes(s, list)
  local out = {}
  local ink = (s.names == '#FFFFFF') and 'w' or 'd'
  -- una pegatina de w x h (tal como se ve) centrada en (cx, cy) de la textura y girada rot; edge = fondo/borde opcional
  local function add(src, cx, cy, w, h, rot, edge)
    local kids = {}
    if edge then
      kids[#kids + 1] = { type = 'box', radius = 10, color = edge, style = { position = 'absolute', left = 0, top = 0, width = w, height = h } }
      kids[#kids + 1] = { type = 'image', src = src, style = { position = 'absolute', left = 6, top = 6, width = w - 12, height = h - 12 } }
    else
      kids[#kids + 1] = { type = 'image', src = src, style = { position = 'absolute', left = 0, top = 0, width = w, height = h } }
    end
    out[#out + 1] = place(kids, cx, cy, w, h, rot)
  end
  for _, st in ipairs(list or stickerList()) do
    local name = type(st.logo) == 'string' and st.logo:gsub('{ink}', ink) or nil
    local src = name and (name:find('/', 1, true) and name or (M.SPONSORS .. 'sp_' .. name .. '.png'))
    local iw, ih
    if src and FS:fileExists(src) then iw, ih = M.imageSize(src) end
    local wf = tonumber(st.w)
    local edge = type(st.edge) == 'string' and st.edge or nil
    if iw and wf then
      if st.zone == 'roof' then
        local f = tonumber(st.f) or 0.34
        local sep = (tonumber(st.s) or 0.5) * M.ROOF.h / 2
        local w = wf * M.ROOF.len
        local h = w * ih / iw
        local cx = M.ROOF.x0 + f * M.ROOF.len
        add(src, cx, M.ROOF.cy + sep, w, h, 0, edge)
        add(src, cx, M.ROOF.cy - sep, w, h, 180, edge)
      elseif st.zone == 'front' or st.zone == 'rear' then
        -- pos: 0..1 a lo ancho (0,5 = centro); y: 0 = arriba del paragolpes, 1 = abajo; w: fracción del ancho
        local Z = st.zone == 'front' and M.FRONT or M.REAR
        local span = Z.y1 - Z.y0
        local w = wf * span
        local h = w * ih / iw
        local cy = Z.y0 + (tonumber(st.pos) or 0.5) * span
        local cx = Z.xTop + (tonumber(st.y) or 0.5) * (Z.xBot - Z.xTop)
        add(src, cx, cy, w, h, Z.rot, edge)
      else
        local f = tonumber(st.f) or 0.5
        local y = tonumber(st.y) or 0.6
        local w = wf * M.SIDE.len
        local h = w * ih / iw * M.STRETCH
        local cx = M.SIDE.x0 + f * M.SIDE.len
        add(src, cx, M.SIDE.yL + y * M.SIDE.h, w, h, 0, edge)
        add(src, cx, M.SIDE.yR + (1 - y) * M.SIDE.h, w, h, 180, edge)
      end
    else
      log('W', TAG, 'sticker skipped: ' .. tostring(st.logo))
    end
  end
  return out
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
-- opts: { logo = ruta, nick = texto, country = 'es', codriver = { name, country }, stickers = lista (vista previa) }
function M.apply(ev, opts)
  opts = opts or {}
  -- sin evento (al subir al coche o con Ctrl+R): el del tramo en curso, si lo hay; si no, el escudo de Earth.Raid
  if ev then
    M.lastEv = ev
  else
    local ok, active = pcall(function() return require('earthRaid/stage').active() end)
    if ok and active then ev = M.lastEv end
  end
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
  local kids = stickerNodes(s, opts.stickers)   -- opts.stickers: vista previa del editor (sin guardar)
  for _, d in ipairs(M.DOORS) do
    kids[#kids + 1] = panelNode(d, s, logo)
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
