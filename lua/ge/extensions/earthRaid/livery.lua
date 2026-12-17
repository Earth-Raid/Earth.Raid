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
M.HOOD = { x0 = 848, len = 639, y0 = 638, wid = 772, rot = 90 }   -- capó: x+ = hacia atrás; girado 90° se lee desde delante
M.SPOILER = { L = { x0 = 846, x1 = 1037, y0 = 1442, y1 = 1594 }, R = { x0 = 26, x1 = 213, y0 = 1495, y1 = 1648 } }   -- tapas del alerón
-- paragolpes delantero de rally: isla 5 de la plantilla (comprobado con cuadrícula). x+ = arriba en el coche, y+ = hacia la derecha vista de frente
M.FRONT = { xTop = 824, xBot = 568, y0 = 433, y1 = 1614, rot = 90 }
M.REAR  = { xTop = 3544, xBot = 3838, y0 = 329, y1 = 1719, rot = -90 }
M.STRETCH = 1.3   -- el lateral se estira en horizontal sobre el coche: lo que se pinta en él se hace 1,3 veces más alto
-- Puerta delantera (lateral: 2130x689 px en la textura). Como en las decoraciones del juego: la línea de nombres de
-- piloto y copiloto con sus banderas justo bajo la ventanilla y dentro de la puerta delantera (f 0,26-0,48; la puerta va
-- de 0,23 a 0,50) y debajo el panel con el escudo del rally (el apodo ya va en la línea de nombres).
-- Más alto que ancho en la textura: el lateral se estira en horizontal sobre el coche.
-- (6-dic) menos fondo blanco alrededor y el escudo del rally más grande (pad 14 → 5, panel algo más alto)
M.PANEL = { h = 210, minW = 240, maxW = 460, pad = 5 }   -- el ancho se ajusta a la forma del logo del rally
M.NAMES = { w = 470, h = 46 }
-- posición por defecto (fracciones del lateral; stickers.json -> doors las cambia): nombres y panel del rally
M.DOOR_DEFAULTS = { names = { f = 0.37, y = 0.465, w = 0.22 }, panel = { f = 0.37, y = 0.665, h = 0.33 } }

-- decoraciones del coche Earth.Raid: textura base, colores del panel y de la línea de nombres
M.SKINS = {
  earthraid_asphalt = { base = '/vehicles/sunburst2/earthraid/er_asphalt_b.color.png', panel = '#FFFFFF', ink = '#2B2D33', edge = '#FF6A00', names = '#FFFFFF' },
  -- (6-dic, el usuario, viendo los carteles: «el coche de blanco a naranja sobre nieve y el blanco para la tierra») el
  -- naranja de la marca destaca sobre la nieve; el blanco se perdía. MARK:livery-swap
  earthraid_gravel  = { base = '/vehicles/sunburst2/earthraid/er_gravel_w.color.png',  panel = '#FFFFFF', ink = '#2B2D33', edge = '#FF6A00', names = '#2B2D33' },
  earthraid_snow    = { base = '/vehicles/sunburst2/earthraid/er_snow_o.color.png',    panel = '#FFFFFF', ink = '#2B2D33', edge = '#2B2D33', names = '#2B2D33', ring = 'w' },
}

local seq = 0

-- puertas (izquierda sin girar, derecha girada 180°) a partir de doors = { names = {f,y,w}, panel = {f,y,h} }
local function doorsFrom(cfg)
  local n = (cfg and cfg.names) or {}
  local p = (cfg and cfg.panel) or {}
  local D = M.DOOR_DEFAULTS
  local nf, ny, nw = tonumber(n.f) or D.names.f, tonumber(n.y) or D.names.y, tonumber(n.w) or D.names.w
  local pf, py, ph = tonumber(p.f) or D.panel.f, tonumber(p.y) or D.panel.y, tonumber(p.h) or D.panel.h
  local S = M.SIDE
  local k = nw / D.names.w
  local out = { scaleNames = k, panelH = ph * S.h, namesW = nw * S.len }
  out[1] = { rot = 0,   names = { S.x0 + nf * S.len, S.yL + ny * S.h }, panel = { S.x0 + pf * S.len, S.yL + py * S.h } }
  out[2] = { rot = 180, names = { S.x0 + nf * S.len, S.yR + (1 - ny) * S.h }, panel = { S.x0 + pf * S.len, S.yR + (1 - py) * S.h } }
  return out
end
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
local function panelNode(d, s, logo, ph)
  local P = M.PANEL
  local src = logo or M.EMBLEM
  local h = ph or P.h
  local k = h / P.h
  local inner = h - 2 * P.pad - 14
  local iw, ih = M.imageSize(src)
  local w = P.minW * k
  if iw then w = math.max(P.minW * k, math.min(P.maxW * k, inner * iw / (ih * M.STRETCH) + 2 * P.pad + 14)) end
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

local function namesNode(d, s, crew, nw, k)
  local w, h = nw or M.NAMES.w, M.NAMES.h * (k or 1)
  local kids, x = {}, 0
  local half = w / 2
  for i, p in ipairs(crew) do
    x = (i - 1) * half
    local fl = flagFile(p.country)
    if fl then
      kids[#kids + 1] = fitImage(fl, x, h * 0.1, h * 0.95, h * 0.8, M.STRETCH)
    end
    local tx = x + (fl and h * 1.1 or 0)
    kids[#kids + 1] = { type = 'text', text = p.name, font = M.FONT, fontSize = 36 * (k or 1), color = s.names, fit = 'shrink', textAlign = 'left',
      style = { position = 'absolute', left = tx, top = 0, width = half - (tx - x) - 12, height = h } }
  end
  return place(kids, d.names[1], d.names[2], w, h, d.rot)
end

-- Pegatinas de stickers.json (ver la ayuda dentro del archivo)
local function stickerList()
  for _, f in ipairs(M.STICKERS) do
    if FS:fileExists(f) then
      local d = jsonReadFile(f)
      if type(d) == 'table' and type(d.stickers) == 'table' then
        -- copia del jugador de antes del 6-dic (sin version): los escudos de Earth.Raid aún iban pintados en la base;
        -- se le añaden los del mod para no perderlos
        if f ~= M.STICKERS[#M.STICKERS] and (tonumber(d.version) or 1) < 2 then
          local m = jsonReadFile(M.STICKERS[#M.STICKERS]) or {}
          local add = {}
          for _, st in ipairs(m.stickers or {}) do
            if type(st.logo) == 'string' and st.logo:find('^escudo') then add[#add + 1] = st end
          end
          for _, st in ipairs(d.stickers) do add[#add + 1] = st end
          d.stickers, d.doors, d.version = add, d.doors or m.doors, 2
        end
        return d.stickers, f, d
      end
      log('W', TAG, 'invalid stickers file: ' .. f)
    end
  end
  return {}
end

function M.stickers() return stickerList() end
function M.doorsConfig() local _, _, d = stickerList() return d and d.doors or nil end
function M.isEarthRaidCar() return skinOf(be:getPlayerVehicle(0)) ~= nil end

-- marco de color alrededor de la pegatina elegida en el editor (solo en la vista previa)
M.HL_COLOR, M.HL_PAD, M.HL_LINE = '#FF00D4', 14, 8
local basePath
-- el motor guarda en memoria cada imagen por su ruta: si la base del mod cambia con el juego abierto seguiría
-- usando la vieja (p. ej. con los escudos que antes iban pintados). Se dibuja sobre una copia con nombre nuevo
-- por sesión y por versión del archivo.
local baseCopies = {}
basePath = function(src)
  if baseCopies[src] then return baseCopies[src] end
  local out = src
  pcall(function()
    local data = readFile(src)
    if not data then return end
    local dst = string.format('%sbase_%s_%d_%d.png', M.DIR, src:match('([^/]+)%.png$') or 'b', #data, os.time())
    if writeFile(dst, data) and FS:fileExists(dst) then out = dst end
  end)
  baseCopies[src] = out
  return out
end

local function stickerNodes(s, list, hl)
  local out = {}
  local cur = false
  local ink = (s.names == '#FFFFFF') and 'w' or 'd'
  local ring = s.ring or 'o'   -- escudo: borde naranja, o blanco sobre fondo naranja
  -- una pegatina de w x h (tal como se ve) centrada en (cx, cy) de la textura y girada rot; edge = fondo/borde opcional
  local function add(src, cx, cy, w, h, rot, edge)
    local kids = {}
    if cur then
      -- caja más grande con 4 barras magenta; la pegatina va dentro, desplazada
      local m, t, c = M.HL_PAD, M.HL_LINE, M.HL_COLOR
      local W, H = w + 2 * m, h + 2 * m
      local inner = {}
      if edge then
        inner[#inner + 1] = { type = 'box', radius = 10, color = edge, style = { position = 'absolute', left = m, top = m, width = w, height = h } }
        inner[#inner + 1] = { type = 'image', src = src, style = { position = 'absolute', left = m + 6, top = m + 6, width = w - 12, height = h - 12 } }
      else
        inner[#inner + 1] = { type = 'image', src = src, style = { position = 'absolute', left = m, top = m, width = w, height = h } }
      end
      inner[#inner + 1] = { type = 'box', color = c, style = { position = 'absolute', left = 0, top = 0, width = W, height = t } }
      inner[#inner + 1] = { type = 'box', color = c, style = { position = 'absolute', left = 0, top = H - t, width = W, height = t } }
      inner[#inner + 1] = { type = 'box', color = c, style = { position = 'absolute', left = 0, top = 0, width = t, height = H } }
      inner[#inner + 1] = { type = 'box', color = c, style = { position = 'absolute', left = W - t, top = 0, width = t, height = H } }
      out[#out + 1] = place(inner, cx, cy, W, H, rot)
      return
    end
    if edge then
      kids[#kids + 1] = { type = 'box', radius = 10, color = edge, style = { position = 'absolute', left = 0, top = 0, width = w, height = h } }
      kids[#kids + 1] = { type = 'image', src = src, style = { position = 'absolute', left = 6, top = 6, width = w - 12, height = h - 12 } }
    else
      kids[#kids + 1] = { type = 'image', src = src, style = { position = 'absolute', left = 0, top = 0, width = w, height = h } }
    end
    out[#out + 1] = place(kids, cx, cy, w, h, rot)
  end
  for idx, st in ipairs(list or stickerList()) do
    cur = (hl == idx)
    local name = type(st.logo) == 'string' and st.logo:gsub('{ink}', ink):gsub('{ring}', ring) or nil
    local src = name and (name:find('/', 1, true) and name or (M.SPONSORS .. 'sp_' .. name .. '.png'))
    local iw, ih
    if src and FS:fileExists(src) then iw, ih = M.imageSize(src) end
    local wf = tonumber(st.w)
    local edge = type(st.edge) == 'string' and st.edge or nil
    if iw and wf then
      if st.zone == 'roof' and (tonumber(st.s) or 0.5) < 0.05 then
        -- una sola en el centro del techo, legible desde delante (como el capó)
        local w = wf * M.ROOF.h
        add(src, M.ROOF.x0 + (tonumber(st.f) or 0.34) * M.ROOF.len, M.ROOF.cy, w, w * ih / iw, 90, edge)
      elseif st.zone == 'hood' then
        -- f: 0 = delante, 1 = junto al parabrisas; pos: 0,5 = centro; w: fracción del ancho del capó
        local H = M.HOOD
        local w = wf * H.wid
        add(src, H.x0 + (tonumber(st.f) or 0.56) * H.len, H.y0 + (tonumber(st.pos) or 0.5) * H.wid, w, w * ih / iw, H.rot, edge)
      elseif st.zone == 'spoiler' then
        -- las dos tapas del alerón; f: 0 = delante, 1 = detrás; y: 0 = arriba, 1 = abajo; w: fracción del ancho de la tapa
        local f, y = tonumber(st.f) or 0.63, tonumber(st.y) or 0.5
        local L, R = M.SPOILER.L, M.SPOILER.R
        local w = wf * (L.x1 - L.x0)
        local h = w * ih / iw
        add(src, L.x0 + f * (L.x1 - L.x0), L.y0 + y * (L.y1 - L.y0), w, h, 0, edge)
        add(src, R.x1 - f * (R.x1 - R.x0), R.y0 + y * (R.y1 - R.y0), w, h, 0, edge)
      elseif st.zone == 'roof' then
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

-- (17-dic) el motor de las pegatinas (Skia) no dibuja JPG: el escudo del rally de Asturias (importado, logo.jpg) salía
-- en blanco en la puerta y en las placas. Se pasa a PNG una vez por sesión. MARK:livery-jpg-logo
local pngCache = {}
local function pngOf(src)
  if pngCache[src] and FS:fileExists(pngCache[src]) then return pngCache[src] end
  local out
  pcall(function()
    local b = GBitmap()
    if not b:loadFile(src) then return end
    local dst = M.DIR .. 'logo_' .. hashStringSHA256(src):sub(1, 12) .. '.png'
    if b:saveFile(dst) and FS:fileExists(dst) then out = dst end
  end)
  pngCache[src] = out
  return out
end

local function logoOf(ev)
  local l = ev and ev.logo
  if type(l) ~= 'string' or l == '' then return nil end
  if l:sub(1, 1) ~= '/' then l = (ev._base or '/earthRaid/') .. l end
  if not FS:fileExists(l) then return nil end
  if not l:lower():match('%.png$') then return pngOf(l) end
  return l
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

-- escala una plantilla ya montada (vista previa rápida: menos píxeles que codificar)
local SCALE_KEYS = { left = true, top = true, right = true, bottom = true, width = true, height = true }
local function scaleTree(node, k)
  if type(node) ~= 'table' then return end
  if type(node.style) == 'table' then
    for key, v in pairs(node.style) do if SCALE_KEYS[key] and type(v) == 'number' then node.style[key] = v * k end end
  end
  if type(node.fontSize) == 'number' then node.fontSize = node.fontSize * k end
  if type(node.radius) == 'number' then node.radius = node.radius * k end
  for _, c in ipairs(node.children or {}) do scaleTree(c, k) end
end

-- Pinta el panel y los nombres en el coche del jugador si lleva una decoración Earth.Raid.
-- opts: { logo = ruta, nick = texto, country = 'es', codriver = { name, country }, stickers = lista, doors = {...} (vista previa) }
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
  -- (7-dic, el usuario: «en modo libre, todas las pegatinas, el escudo de E.R y el nombre del piloto; el copiloto aparece
  -- en los tramos, igual que el escudo del rally») sin tramo en curso no se pinta el copiloto. MARK:livery-free-mode
  local co = opts.codriver or (ev and M.codriver()) or nil
  if co then crew[#crew + 1] = co end
  local kids = stickerNodes(s, opts.stickers, opts.preview and opts.highlight or nil)   -- opts.stickers: vista previa del editor (sin guardar)
  local D = doorsFrom(opts.doors or M.doorsConfig())
  for i = 1, 2 do
    kids[#kids + 1] = panelNode(D[i], s, logo, D.panelH)
    if #crew > 0 then kids[#kids + 1] = namesNode(D[i], s, crew, D.namesW, D.scaleNames) end
  end
  local tpl = { size = M.SIZE, background = basePath(s.base), root = { children = kids } }
  -- opts.preview: el editor pide vistas previas a mitad de resolución (unas 4 veces más rápidas)
  if opts.preview then
    tpl.size = { M.SIZE[1] / 2, M.SIZE[2] / 2 }
    scaleTree(tpl.root, 0.5)
  end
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
  if not opts.preview then pcall(M.plates, veh, ev, logo, opts.number) end
  return true
end

-- ---- placas de rally (6-dic) ----
-- En el sitio de las matrículas, como en los coches de rally: el escudo del rally (o el de Earth.Raid), su nombre y el
-- dorsal del piloto (el del servidor online, ligado al apodo). Se dibujan con el mismo motor que las matrículas del juego.
local function numberOf()
  local ok, n = pcall(function() return earthRaid_main and earthRaid_main.onlineNumber and earthRaid_main.onlineNumber() end)
  return ok and tonumber(n) or nil
end

function M.plateDesign(logo, title, number)
  local src = logo or M.EMBLEM
  local iw, ih = M.imageSize(src)
  local lw, lh = 150, 150
  if iw and ih then if iw > ih then lh = math.floor(150 * ih / iw) else lw = math.floor(150 * iw / ih) end end
  local num = number and tostring(number) or nil
  local nw = num and math.max(170, 70 * #num + 40) or 0
  local kids = {
    { type = 'box', color = '#FF6A00', style = { position = 'absolute', left = 0, top = 0, width = 1024, height = 196 } },
    { type = 'box', color = '#FFFFFF', radius = 8, style = { position = 'absolute', left = 10, top = 10, width = 1004, height = 176 } },
    { type = 'image', src = src, style = { position = 'absolute', left = 24 + (150 - lw) / 2, top = 23 + (150 - lh) / 2, width = lw, height = lh } },
    { type = 'text', text = title, font = M.FONT, color = '#2B2D33', fit = 'shrink', fontSize = 84,
      style = { position = 'absolute', left = 196, top = 50, width = 1004 - 196 - nw - 24, height = 96 } },
  }
  if num then
    kids[#kids + 1] = { type = 'box', color = '#2B2D33', radius = 8, style = { position = 'absolute', left = 1014 - nw, top = 10, width = nw, height = 176 } }
    kids[#kids + 1] = { type = 'text', text = num, font = M.FONT, color = '#FFFFFF', fit = 'shrink', fontSize = 140,
      style = { position = 'absolute', left = 1014 - nw + 14, top = 22, width = nw - 28, height = 150 } }
  end
  return { name = 'Earth.Raid rally plate', type = 'licenseplate', version = 3,
    format = { ['52-11'] = { background = '#FFFFFF', size = { 1024, 196 }, root = { children = kids } } } }
end

function M.plates(veh, ev, logo, number)
  veh = veh or be:getPlayerVehicle(0)
  if not veh or not extensions.core_skiaTemplate then return false end
  local title = (ev and (ev.short or ev.name)) or 'EARTH.RAID'
  title = tostring(title):upper()
  local design = M.plateDesign(logo, title, number or numberOf())
  local ok = extensions.core_skiaTemplate.renderToVehicle(veh, design, '52-11', title)
  return ok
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
