-- Earth.Raid: tramos con nieve. Petición del usuario, 21-nov: nevada y agarre de nieve en el Rally de Suecia, y probar
-- una textura blanca en el suelo.
--
-- Qué hace (todo en memoria; al terminar el tramo se deja como estaba):
--  1) Nevada: el ajuste "snow" del clima de BeamNG.Earth (copos del propio juego, cielo cubierto, viento y frío).
--  2) Agarre: los materiales de tierra, hierba y barro del terreno pasan al modelo de suelo SNOW del juego.
--  3) Suelo blanco: en esos materiales, la textura de detalle de color pasa a una nieve propia (art/earthRaid/winter)
--     con fuerza máxima, y el terreno se refresca. El asfalto se deja como está.
--  4) Vegetación nevada: los materiales de hojas y matas (con su mapa de opacidad propio) cambian el color por la
--     nieve; la forma de las hojas se conserva. Las copas lejanas (imposters) no se tocan (ver beamngEarth/seasonlook).
--  5) Bancos de nieve a los lados de la carretera del tramo, como los que deja un quitanieves: se elevan las casillas
--     del terreno junto a la calzada (sin objetos nuevos: ni dibujo ni memoria de más), por tandas cerca del coche.
-- Si falta la textura, se hacen solo 1 y 2. Coste: sin objetos nuevos; el refresco del terreno, una vez.
local M = {}
local alpha = require('earthRaid/alpha')
local ice = require('earthRaid/ice')   -- (27-nov) río y mar helados: losas de hielo
local TAG = 'earthRaid.winter'

M.MATERIALS = { 'bngEarthGroundGrass', 'bngEarthGroundLawn', 'bngEarthGroundLoose', 'bngEarthGroundMud', 'beamngEarthDirt', 'bngEarthGroundRock' }
M.TEXTURE = '/art/earthRaid/winter/t_snow_1024_b.png'
-- (13-dic, el usuario) fuera de la calzada, la nieve de BeamNG.Earth («Icy packed snow», SLOTS.packed_icy): ER_SNOW en
-- earthraid.json. La calzada sigue con ER_SNOWMUD (barro). Sin ER_SNOW cargado, SNOW del juego. MARK:er-snow-offroad
M.GROUNDMODEL = 'ER_SNOW'   -- (15-dic) nombre propio, con los valores de un suelo del juego 0.41 según la zona (snowroad.setOpenNames): SNOW de serie. MARK:open-gm-game
M.GROUNDMODEL_FALLBACK = 'SNOW'
-- (23-nov, 2.ª) el suelo conducible vuelve a SNOW (con MUD el coche se enterraba hasta media rueda). El MUD, que frena,
-- se guarda para los bancos de nieve: se pintan con el material de barro de Earth (índice 3, bngEarthGroundMud).
-- (23-nov, probado: con el terreno sin repintar el cauce del río y los barros de Earth eran MUD y el coche se quedaba parado; el
-- usuario: «el río, todo hielo»): sin bancos (alpha.TERRAIN_EDIT=false) el barro de Earth es ICE, no MUD
-- (27-nov, el usuario: «los caminos de tierra se comportan como hielo; quiero tierra mojada, como MUD pero no tan exagerado,
-- el barro que deja la nieve») los materiales de camino (tierra suelta, tierra, barro) pasan a GRAVEL_WET (agarre 0,6, sin
-- hundirse); fuera de la calzada la hierba sigue siendo nieve (SNOW). El río ya no depende del fondo: lleva su losa de hielo.
-- (7-dic, el usuario: «la tierra en nieve suena a hielo al frenar; debe sonar a barro y agarrar como barro húmedo») los
-- caminos pasan a ER_SNOWMUD, un suelo propio del mod (levels/beamng_earth/groundModels/earthraid.json): sonido de barro
-- (collisiontype MUD), agarre de barro húmedo (0,60/0,56) y casi sin hundirse (2 cm, el MUD del juego hunde 15). Si no está
-- cargado, se cae al GRAVEL_WET de antes. MARK:snow-mud-ground
M.ROAD_GM = 'ER_SNOWMUD'   -- (15-dic) nombre propio, con los valores del SLUSH (aguanieve) del juego 0.41 de serie. MARK:open-gm-game
M.GROUNDMODELS = { bngEarthGroundMud = alpha.TERRAIN_EDIT and 'MUD' or 'ER_SNOWMUD', bngEarthGroundLoose = 'ER_SNOWMUD',
  beamngEarthDirt = 'ER_SNOWMUD', bngEarthGroundRock = alpha.TERRAIN_EDIT and 'ICE' or 'ER_SNOWMUD' }
local function roadGroundReady()
  if be:getGroundModelIDByName(M.ROAD_GM) >= 0 then return true end
  pcall(function() core_environment.reloadGroundModels() end)
  return be:getGroundModelIDByName(M.ROAD_GM) >= 0
end
-- (7-dic) lo que se cambió en los materiales se guarda también en disco: si el mod se recarga con la nieve puesta, al quitarla
-- se puede volver a dejar el mundo como estaba (antes la nieve se quedaba pegada al siguiente tramo, sin nieve). MARK:winter-saved-file
local wxRestore, earthSnowOn, earthLook   -- (7-dic) el tiempo del rally, más abajo (MARK:rally-weather)
M.SAVED_FILE = '/temp/earthRaid/winter_saved.json'   -- (23-nov) Rock = la calzada sobre río helado   -- (23-nov, 5.ª, el usuario) los bancos son MUD blanco: ruedas enterradas, frena, levanta barro
M.PLAIN_MAT = 1              -- bngEarthGroundGrass (SNOW): lo que sustituye al barro de Earth cerca de la calzada sin banco
M.BANK_MAT = 4               -- material del terreno con el que se pintan los bancos (nieve sucia con barro)
M.BANK_DETAIL = { 1, 1 }      -- (23-nov, 4.ª) blanco del todo como el suelo: con 0,8 el barro oscuro se veía negro y no parecía nieve
M.DETAIL_STRENGTH = { 1, 1 }     -- cerca, lejos

-- vegetación: materiales con hojas / matas / hierba del juego (los que tengan mapa de opacidad propio)
M.VEG = { 'fir_leaves', 'fir_leaves_02', 'fir_leaves_dead', 'm_fir_leaves_distant', 'm_fir_leaves_distant_02', 'scots_pine',
  'scots_pine_branches', 'Birch_Leaves_01', 'm_birch_leaves_distant', 'oak_leaves_01', 'oak_leaves_02', 'oak_leaves_03',
  'm_oak_leaves_distant', 'beech_leaves', 'm_beech_leaves_distant', 'm_grass_green_short_01', 'm_grass_green_long_01',
  'm_grass_dry_01', 'wca_groundcover', 'generibush_leaves', 'holm_oak_branches', 'cork_oak' }
M.VEG_FACTOR = '0.95 0.97 1.0 1'
M.VEG_CHECK_S = 5                -- las hojas cargan con el primer árbol de su forma: se vuelve a mirar cada tanto

-- bancos de nieve (m): hueco tras la calzada, subida, meseta y bajada; altura
-- Bancos de nieve (22-nov, rediseño): 21-nov el banco de 0,9 m y 37 grados dejaba el coche varado encima (el terreno es
-- sólido; no hay forma de darle física de nieve blanda). Ahora: bajos (0,5 m en recta) y de pendiente suave, más altos por
-- el exterior de las curvas (donde el quitanieves amontona) y más bajos por el interior, y con hueco en los cruces.
M.BANK = { enabled = true, gap = 1.2, rise = 1.8, flat = 0.8, fall = 1.6, h = 0.35, outer = 0.45, wobble = 0.12, window = 300,
  chunk = 24, budgetMs = 3, junctionR = 9, junctionFade = 5, curveWin = 12, trigger = 130, batch = 8, endClear = 20 }

local earthT = 0                 -- MARK:earth-snow-keep
local saved = nil                -- { mats, veg = { [name] = { bcm, bcf } }, preset, seasonUpdate }
local road = nil                 -- { pts = { {x, y} ... }, hw, cum = {..}, done = { [chunk] = true } }
local banks = nil                -- { file = terrainFile, orig = { [key] = { x, y, h0 } }, add = { [key] = m } }

-- (8-dic, noche, el usuario: «¿por qué se ve tan de noche? puede que se esté tapando la luz del sol») sí: desde la
-- versión de BeamNG.Earth que se cargó a las 14:57, con cielo cubierto su «tinte de niebla» multiplica la extinción de
-- la atmósfera por 40 y la dispersión por 20 (weather.lua, FOG_MIE_EXT_K / FOG_MIE_SCAT_K): la neblina absorbe casi
-- toda la luz del sol y a mediodía con nevada la escena queda negra (medido: extinción 361 frente a 9,6 de base; con
-- los dos a 1 se ve bien). Esos dos valores son públicos y se leen en cada aplicación: mientras nuestro tiempo está
-- puesto se dejan a 1 y al quitarlo vuelven los suyos. MARK:earth-fog-tint-black
local mieSaved = nil
local function mieOff()
  local w = rawget(_G, 'extensions') and extensions.beamngEarth_weather
  if not (w and w.FOG_MIE_EXT_K) then return end
  if not mieSaved then mieSaved = { ext = w.FOG_MIE_EXT_K, scat = w.FOG_MIE_SCAT_K } end
  w.FOG_MIE_EXT_K, w.FOG_MIE_SCAT_K = 1, 1
end
local function mieRestore()
  local w = rawget(_G, 'extensions') and extensions.beamngEarth_weather
  if w and mieSaved then w.FOG_MIE_EXT_K, w.FOG_MIE_SCAT_K = mieSaved.ext, mieSaved.scat end
  mieSaved = nil
end
M.mieOff, M.mieRestore = mieOff, mieRestore
local vegT = 0
local bankT = 0
M.BANK_CHECK_S = 0.25
local waterList = nil            -- WaterBlocks (río, mar): ahí no se levantan bancos

local function waterBlocks()
  if not waterList then
    waterList = {}
    for _, n in ipairs(scenetree.findClassObjects('WaterBlock') or {}) do
      local w = scenetree.findObject(n)
      if w then
        local p, sc = w:getPosition(), w:getScale()
        if sc.x < 3000 then waterList[#waterList + 1] = { x = p.x, y = p.y, h = sc.x / 2, hy = (sc.y or sc.x) / 2, z = p.z } end
      end
    end
  end
  return waterList
end

-- ¿Casilla (x, y) de altura h0 bajo o junto al agua (río, bahía)? (23-nov: «en ríos congelados no debe haber bancos»)
local function inWater(x, y, h0)
  -- (23-nov) fondo de río/bahía helado (como pathgen.WATER_Z): sin bancos de nieve
  if h0 and h0 < 0.3 then return true end
  for _, b in ipairs(waterBlocks()) do
    if math.abs(x - b.x) <= b.h + 3 and math.abs(y - b.y) <= b.hy + 3 and h0 <= b.z + 0.8 then return true end
  end
  return false
end

-- altura que los bancos suman en una casilla (la lee pathgen para no tomar el banco por terreno original)
function M.bankAdd(x, y)
  if not banks then return 0 end
  return banks.add[math.floor(x + 0.5) * 100003 + math.floor(y + 0.5)] or 0
end

local function terrain() return scenetree and scenetree.findObject('bngEarthTerrain') end

local function refresh(tb)
  if not tb then return end
  local okC, count = pcall(function() return tb:getMaterialCount() end)
  if not okC or not count then return end
  for i = 0, count - 1 do
    local nm = tb:getMaterialName(i)
    if nm and nm ~= '' then pcall(function() tb:updateMaterial(i, nm) end) end
  end
  pcall(function() tb:updateGridMaterials(vec3(-1e6, -1e6, 0), vec3(1e6, 1e6, 0)) end)
end

function M.active() return saved ~= nil end

-- ---- vegetación ------------------------------------------------------------------------------------------------
-- (15-dic, el usuario en Montecarlo: «los árboles se van pintando de blanco conforme avanzo y queda fatal; deberían estar
-- blancos los de arriba, donde hay nieve, y abajo no») en los rallies con nieve por altitud (snowroad.vegSnow) cada material
-- de hojas se nieva a partir de su propia cota (repartidas entre VEG_FROM y VEG_TO de nieve) y vuelve a su color al bajar.
-- En los tramos nevados enteros (vegSnow nil) todo sigue como antes. MARK:veg-by-altitude
M.VEG_FROM, M.VEG_TO, M.VEG_HYST = 0.25, 0.60, 0.06
-- (15-dic, 2.ª pasada: «los árboles siguen parpadeando; que se queden blancos los que tienen que estar nevados y los que
-- no, no») el blanco se pone cambiando el material de cada especie: cambia a la vez en TODOS los árboles de esa especie
-- del mapa, y los lejanos (imágenes ya horneadas) solo al acercarse. No se puede decidir árbol a árbol, así que con nieve
-- por altitud los árboles no se tocan (VEG_ZONED = false): ni blancos abajo ni cambios a la vista.
M.VEG_ZONED = false
-- el blanco del suelo, con nieve por altitud: nada por debajo de GROUND_FROM de nieve y completo desde GROUND_TO
M.GROUND_FROM, M.GROUND_TO = 0.20, 0.70
local function snowVeg()
  if not saved then return end
  saved.veg = saved.veg or {}
  local f = nil
  pcall(function() f = require('earthRaid/snowroad').vegSnow() end)
  for i, n in ipairs(M.VEG) do
    local want = true
    if f ~= nil then
      local thr = M.VEG_FROM + (M.VEG_TO - M.VEG_FROM) * (((i * 7) % #M.VEG) / #M.VEG)
      if saved.veg[n] then thr = thr - M.VEG_HYST end
      want = M.VEG_ZONED == true and f >= thr
    end
    if not want and saved.veg[n] then
      local o, m = saved.veg[n], scenetree.findObject(n)
      if m then pcall(function() m:setField('baseColorMap', 0, o.bcm) m:setField('baseColorFactor', 0, o.bcf) m:flush() m:reload() end) end
      saved.veg[n] = nil
    end
    if want and not saved.veg[n] then
      local m = scenetree.findObject(n)
      if m and m:getField('version', 0) ~= '1' and (m:getField('opacityMap', 0) or '') ~= '' then
        saved.veg[n] = { bcm = m:getField('baseColorMap', 0), bcf = m:getField('baseColorFactor', 0) }
        m:setField('baseColorMap', 0, M.TEXTURE)
        m:setField('baseColorFactor', 0, M.VEG_FACTOR)
        m:flush()
        m:reload()
      end
    end
  end
end

local function restoreVeg(veg)
  for n, o in pairs(veg or {}) do
    local m = scenetree.findObject(n)
    if m then
      pcall(function()
        m:setField('baseColorMap', 0, o.bcm)
        m:setField('baseColorFactor', 0, o.bcf)
        m:flush()
        m:reload()
      end)
    end
  end
end

-- ---- calzada de tierra mojada (23-nov, el usuario: "la superficie de la calzada de tierra de Earth no me convence: un poco
-- mojada, o con barro de nieve"). Los caminos de Earth son una malla con materiales bne_dirt_*: se oscurecen y bajan de
-- rugosidad (aspecto mojado), con un tono gris de nieve sucia. La hierba y el terreno blanco no cambian.
M.WET_MATS = { 'bne_dirt_gravel', 'bne_dirt_variation_01', 'bne_dirt_variation_02', 'bne_dirt_variation_03', 'bne_dirt_variation_04' }
M.WET_TINT = { 0.62, 0.58, 0.55 }       -- se multiplica por el color propio del material
M.WET_ROUGH = '0.4'
local function wetDirt()
  if not saved then return end
  saved.wet = saved.wet or {}
  for _, n in ipairs(M.WET_MATS) do
    if not saved.wet[n] then
      local m = scenetree.findObject(n)
      if m then
        local bcf, rf = m:getField('baseColorFactor', 0), m:getField('roughnessFactor', 0)
        local r, g, b, a = tostring(bcf):match('([%d%.eE%-]+)%s+([%d%.eE%-]+)%s+([%d%.eE%-]+)%s+([%d%.eE%-]+)')
        if r then
          saved.wet[n] = { bcf = bcf, rf = rf }
          m:setField('baseColorFactor', 0, ('%.4f %.4f %.4f %s'):format(tonumber(r) * M.WET_TINT[1], tonumber(g) * M.WET_TINT[2],
            tonumber(b) * M.WET_TINT[3], a))
          m:setField('roughnessFactor', 0, M.WET_ROUGH)
          m:flush()
          m:reload()
        end
      end
    end
  end
end

local function restoreWet(wet)
  for n, o in pairs(wet or {}) do
    local m = scenetree.findObject(n)
    if m then
      pcall(function()
        m:setField('baseColorFactor', 0, o.bcf)
        m:setField('roughnessFactor', 0, o.rf)
        m:flush()
        m:reload()
      end)
    end
  end
end

-- ---- bancos de nieve ----------------------------------------------------------------------------------------------
local function smooth(t) t = math.max(0, math.min(1, t)) return t * t * (3 - 2 * t) end

-- Pure: altura (m) del banco a d metros del eje de la carretera de semianchura hw, con una pequeña variación por x, y
function M.bankHeight(d, hw, x, y, scale)
  local B = M.BANK
  local a = hw + B.gap
  local b, c = a + B.rise, a + B.rise + B.flat
  local e = c + B.fall
  if d <= a or d >= e then return 0 end
  local top = B.h * (scale or 1) * (1 + B.wobble * (math.sin(x * 0.37 + 0.4) + math.sin(y * 0.53 + 1.3)) * 0.5)
  if d < b then return top * smooth((d - a) / B.rise) end
  if d <= c then return top end
  return top * (1 - smooth((d - c) / B.fall))
end

local function terrainKey(tb) return tostring(tb.terrainFile) end

local function dropBanks()
  banks = nil
  if road then road.done = {} end
end

local function restoreBanks()
  local tb = terrain()
  if banks and tb and banks.file == terrainKey(tb) then
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, o in pairs(banks.orig) do
      pcall(function() tb:setHeightWs(vec3(o.x, o.y, 0), o.h0) end)
      if o.m0 then pcall(function() tb:setMaterialIdxWs(vec3(o.x, o.y, 0), o.m0) end) end
      x0, y0, x1, y1 = math.min(x0, o.x), math.min(y0, o.y), math.max(x1, o.x), math.max(y1, o.y)
    end
    if x0 < x1 then
      pcall(function() tb:updateGrid(vec3(x0 - 2, y0 - 2, 0), vec3(x1 + 2, y1 + 2, 0)) end)
      pcall(function() tb:updateGridMaterials(vec3(x0 - 2, y0 - 2, 0), vec3(x1 + 2, y1 + 2, 0)) end)
    end
  end
  banks = nil
end

-- El eje de la carretera del tramo en coordenadas del juego ({ {x, y} ... }) y su semianchura
function M.setRoad(pts, hw, finI)
  restoreBanks()
  waterList = nil
  if not (saved and saved.zoned) then pcall(ice.setRoad, pts, finI) end
  if not alpha.TERRAIN_EDIT or not M.BANK.enabled or not pts or #pts < 2 then road = nil return end   -- (23-nov, ALPHA) sin bancos
  local cum = { 0 }
  for i = 2, #pts do
    local dx, dy = pts[i][1] - pts[i - 1][1], pts[i][2] - pts[i - 1][2]
    cum[i] = cum[i - 1] + math.sqrt(dx * dx + dy * dy)
  end
  -- giro del eje (rad, + a la izquierda) en una ventana de ±curveWin m: decide qué lado es el exterior
  local W, curv, ia, ib = M.BANK.curveWin, {}, 1, 1
  for i = 1, #pts do
    while ia < i and cum[i] - cum[ia + 1] >= W do ia = ia + 1 end
    if ib < i then ib = i end
    while ib < #pts and cum[ib] - cum[i] < W do ib = ib + 1 end
    local ax, ay, bx, by = pts[i][1] - pts[ia][1], pts[i][2] - pts[ia][2], pts[ib][1] - pts[i][1], pts[ib][2] - pts[i][2]
    curv[i] = (ax * ax + ay * ay > 0.01 and bx * bx + by * by > 0.01) and math.atan2(ax * by - ay * bx, ax * bx + ay * by) or 0
  end
  road = { pts = pts, hw = hw or 3, cum = cum, done = {}, curv = curv }
end

-- Cruces (3 o más calles) junto al eje en el recuadro dado: el banco no los cierra (22-nov: "nunca cortando el camino")
local function junctionsIn(x0, y0, x1, y1)
  local list = {}
  local ok, mp = pcall(map.getMap)
  if not ok or not (mp and mp.nodes) then return list end
  local props = require('earthRaid/props')
  local R = M.BANK.junctionR + M.BANK.junctionFade
  for name, n in pairs(mp.nodes) do
    local px, py = n.pos.x, n.pos.y
    if px > x0 - R and px < x1 + R and py > y0 - R and py < y1 + R then
      local deg = 0
      for _ in pairs(props.neighbors(name)) do deg = deg + 1 end
      if deg >= 3 then list[#list + 1] = { px, py } end
    end
  end
  return list
end

-- Levanta el banco de un trozo del eje (índices i0..i1)
local function buildChunk(tb, i0, i1)
  local okP, pg = pcall(require, 'earthRaid/pathgen')
  if not okP then pg = nil end
  local B, pts, hw, curv = M.BANK, road.pts, road.hw, road.curv
  local from, to = math.max(1, i0 - 1), math.min(#pts, i1 + 1)
  local pad = hw + B.gap + B.rise + B.flat + B.fall
  -- (23-nov, 4.ª) los segmentos se miran también de los trozos vecinos (hasta pad + 4 m de eje a cada lado): una casilla de
  -- la calzada del trozo siguiente (una esquina de calle) quedaba a «distancia de banco» del último segmento de este y se
  -- levantaba, cruzando la calle: eran los badenes a 5-8 m de la salida y a 118 m de ella
  local fromE, toE = from, to
  while fromE > 1 and road.cum[from] - road.cum[fromE] < pad + 4 do fromE = fromE - 1 end
  while toE < #pts and road.cum[toE] - road.cum[to] < pad + 4 do toE = toE + 1 end
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for i = from, to do
    x0, y0, x1, y1 = math.min(x0, pts[i][1]), math.min(y0, pts[i][2]), math.max(x1, pts[i][1]), math.max(y1, pts[i][2])
  end
  local axLo, axHi = fromE, math.max(fromE, toE - 1)
  while axLo > 1 and road.cum[fromE] - road.cum[axLo] < 150 do axLo = axLo - 1 end
  while axHi < #pts - 1 and road.cum[axHi] - road.cum[toE] < 150 do axHi = axHi + 1 end
  local junc = junctionsIn(x0 - pad, y0 - pad, x1 + pad, y1 + pad)
  local segs = {}      -- tramos de otras calles del grafo (los que no van pegados al eje) con su semianchura + margen
  pcall(function()
    local mp = map.getMap()
    local function axisD(px, py)
      local bd = math.huge
      -- (8-dic, tirones de 40-65 ms al ir del TC a la salida: esto recorría los 23 km del trazado por cada nodo del
      -- grafo cercano) solo el trazado de alrededor del trozo (±150 m). MARK:banks-local-axis
      for i = axLo, axHi do
        local ax, ay, vx, vy = pts[i][1], pts[i][2], pts[i + 1][1] - pts[i][1], pts[i + 1][2] - pts[i][2]
        local l2 = vx * vx + vy * vy
        local u = l2 > 0 and math.max(0, math.min(1, ((px - ax) * vx + (py - ay) * vy) / l2)) or 0
        local ex, ey = px - (ax + vx * u), py - (ay + vy * u)
        bd = math.min(bd, ex * ex + ey * ey)
      end
      return math.sqrt(bd)
    end
    for name, n in pairs(mp.nodes) do
      local px, py = n.pos.x, n.pos.y
      if px > x0 - pad - 30 and px < x1 + pad + 30 and py > y0 - pad - 30 and py < y1 + pad + 30 then
        for nb in pairs(n.links or {}) do
          local m2 = mp.nodes[nb]
          if m2 then
            local own = axisD(px, py) < hw + 6 and axisD(m2.pos.x, m2.pos.y) < hw + 6
            if not own then segs[#segs + 1] = { px, py, m2.pos.x, m2.pos.y, math.max(n.radius or 2.5, m2.radius or 2.5, 2.5) + 1.0 } end
          end
        end
      end
    end
  end)
  for gx = math.floor(x0 - pad), math.ceil(x1 + pad) do
    for gy = math.floor(y0 - pad), math.ceil(y1 + pad) do
      local best, bi, bside, bt = math.huge, fromE, 1, 0
      for i = fromE, toE - 1 do
        local ax, ay, bx, by = pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2]
        local dx, dy = bx - ax, by - ay
        local l2 = dx * dx + dy * dy
        local t = l2 > 0 and math.max(0, math.min(1, ((gx - ax) * dx + (gy - ay) * dy) / l2)) or 0
        local ex, ey = gx - (ax + dx * t), gy - (ay + dy * t)
        local d2 = ex * ex + ey * ey
        if d2 < best then best, bi, bside, bt = d2, i, (dx * ey - dy * ex) >= 0 and 1 or -1, t end
      end
      local d = math.sqrt(best)
      -- (23-nov, el usuario: "los bancos están perpendiculares cortando el paso como resaltos") una casilla cuyo punto más
      -- cercano es el EXTREMO del trozo (que sigue en el trozo vecino) caería sobre la calzada de delante, a distancia
      -- de banco del extremo: se deja al vecino. Solo los extremos reales del eje tienen remate.
      local capped = (bi == fromE and bt == 0 and fromE > 1) or (bi == toE - 1 and bt == 1 and toE < #pts)
      -- (23-nov, el usuario: «en la salida hay un banco perpendicular, de badén»): más allá de los extremos REALES del eje
      -- (salida y final) no hay banco: la calle sigue y un banco ahí cruzaría la calzada
      if (bi == 1 and bt == 0) or (bi == #pts - 1 and bt == 1) then capped = true end
      if d < pad and not capped and pg and pg.hasCell and pg.hasCell(gx, gy) then capped = true end   -- el camino generado no se toca
      -- (23-nov) tampoco en los 20 m de cada extremo del eje (salida/final): ahí la calzada sigue y cualquier banco la cruzaría
      if d < pad and not capped and (road.cum[bi] + (road.cum[bi + 1] - road.cum[bi]) * bt < B.endClear
         or road.cum[#pts] - (road.cum[bi] + (road.cum[bi + 1] - road.cum[bi]) * bt) < B.endClear) then capped = true end
      -- ni encima de otra calle (el asfalto no se levanta nunca) ni cruzándola
      if d < pad and not capped then
        for _, sg in ipairs(segs) do
          local vx, vy = sg[3] - sg[1], sg[4] - sg[2]
          local l2 = vx * vx + vy * vy
          local u = l2 > 0 and math.max(0, math.min(1, ((gx - sg[1]) * vx + (gy - sg[2]) * vy) / l2)) or 0
          local ex, ey = gx - (sg[1] + vx * u), gy - (sg[2] + vy * u)
          if ex * ex + ey * ey < sg[5] * sg[5] then capped = true break end
        end
      end
      if d < pad and not capped then
        -- exterior de la curva más alto, interior más bajo (bside +1 = a la izquierda; curv + = giro a la izquierda)
        local k = math.max(-1, math.min(1, -bside * (curv[bi] or 0) / 0.5))
        local scale = 1 + B.outer * k + (k < 0 and B.outer * 0.4 * k or 0)
        for _, j in ipairs(junc) do
          local jd = math.sqrt((gx - j[1]) ^ 2 + (gy - j[2]) ^ 2)
          if jd < B.junctionR + B.junctionFade then scale = scale * smooth((jd - B.junctionR) / B.junctionFade) end
        end
        local h = scale > 0.02 and M.bankHeight(d, hw, gx, gy, scale) or 0
        if h > 0.03 then
          local h00 = tb:getHeightWs(vec3(gx, gy, 0))
          if inWater(gx, gy, h00) then h = 0 end
        end
        -- (23-nov, el usuario: «hay zonas de superficie mud en la arbolada estrecha; que solo pase con bancos de nieve») el barro
        -- de Earth (el mismo material que los bancos, con groundmodel MUD) cerca de la calzada y SIN banco pasa a césped nevado
        if h <= 0.12 then
          local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(gx, gy, 0)) end)
          if okM and mi == M.BANK_MAT and not inWater(gx, gy, tb:getHeightWs(vec3(gx, gy, 0))) then
            local key = gx * 100003 + gy
            local o = banks.orig[key]
            if not o then
              o = { x = gx, y = gy, h0 = tb:getHeightWs(vec3(gx, gy, 0)), m0 = mi }
              banks.orig[key] = o
            end
            pcall(function() tb:setMaterialIdxWs(vec3(gx, gy, 0), M.PLAIN_MAT) end)
          end
        end
        if h > 0.03 then
          local key = gx * 100003 + gy
          local o = banks.orig[key]
          if not o then
            o = { x = gx, y = gy, h0 = tb:getHeightWs(vec3(gx, gy, 0)) }
            local okM, mi = pcall(function() return tb:getMaterialIdxWs(vec3(gx, gy, 0)) end)
            if okM and type(mi) == 'number' and mi ~= 0 then o.m0 = mi else o.asph = true end      -- el asfalto no se pinta ni se levanta
            banks.orig[key] = o
          end
          if o.m0 and h > 0.12 then pcall(function() tb:setMaterialIdxWs(vec3(gx, gy, 0), M.BANK_MAT) end) end
          if not o.asph and h > (banks.add[key] or 0) then
            banks.add[key] = h
            tb:setHeightWs(vec3(gx, gy, 0), o.h0 + h)
          end
        end
      end
    end
  end
  tb:updateGrid(vec3(x0 - pad, y0 - pad, 0), vec3(x1 + pad, y1 + pad, 0))
  pcall(function() tb:updateGridMaterials(vec3(x0 - pad, y0 - pad, 0), vec3(x1 + pad, y1 + pad, 0)) end)
end

local function updateBanks()
  if not road then return end
  local tb, veh = terrain(), be:getPlayerVehicle(0)
  if not (tb and veh) then return end
  local key = terrainKey(tb)
  if banks and banks.file ~= key then dropBanks() end   -- otro bloque de terreno: lo levantado se perdió con él
  if not banks then banks = { file = key, orig = {}, add = {} } end
  local p = veh:getPosition()
  -- (23-nov) un salto lejos (viaje de BeamNG.Earth, recuperar): el terreno de allí se recarga y lo levantado antes se perdió o
  -- nunca llegó a ponerse; se rehace desde cero con el terreno ya cargado
  if road.lastP and (p.x - road.lastP.x) ^ 2 + (p.y - road.lastP.y) ^ 2 > 150 * 150 then road.done = {} end
  road.lastP = { x = p.x, y = p.y }
  local pts, B = road.pts, M.BANK
  local t0 = os.clock()
  -- (23-nov, el usuario: «las rodadas parpadean») cada updateGrid sobre un trozo hace que el juego rehaga los decals (rodadas)
  -- de esa zona: se hace por tandas grandes y poco frecuentes (a ~130 m del primer trozo sin hacer), no un trozo por metro
  local nearest = math.huge
  do
    local ii = 1
    while ii < #pts do
      local jj = ii
      while jj < #pts and road.cum[jj + 1] - road.cum[ii] < B.chunk do jj = jj + 1 end
      if jj == ii then jj = ii + 1 end
      if not road.done[ii] then
        local dx, dy = pts[ii][1] - p.x, pts[ii][2] - p.y
        nearest = math.min(nearest, dx * dx + dy * dy)
      end
      ii = jj
    end
  end
  if nearest > B.trigger * B.trigger then return end
  local built = 0
  -- trozos de ~B.chunk m cuyo inicio está dentro de la ventana alrededor del coche, y aún sin hacer
  local i = 1
  while i < #pts do
    local c0 = i
    local startD = road.cum[c0]
    local j = c0
    while j < #pts and road.cum[j + 1] - startD < B.chunk do j = j + 1 end
    if j == c0 then j = c0 + 1 end
    local id = c0
    if not road.done[id] then
      local dx, dy = pts[c0][1] - p.x, pts[c0][2] - p.y
      if dx * dx + dy * dy < B.window * B.window then
        local ok, err = pcall(buildChunk, tb, c0, j)
        if not ok then log('W', TAG, 'bank: ' .. tostring(err)) end
        road.done[id] = true
        built = built + 1
        if built >= B.batch or (os.clock() - t0) * 1000 > B.budgetMs * 4 then return end
      end
    end
    i = j
  end
end

-- (10-dic, el usuario: «se ve todo demasiado oscuro, esto no puede quedarse así») de noche (hora real) BeamNG.Earth deja
-- la neblina del cielo (ScatterSky atmoMie*) con mucha más extinción que dispersión: una bruma que absorbe la luz. Con
-- el sol a 20-23° (Mónaco a mediodía forzado) la escena salía gris oscura y sin sombras; medido: extinción 9,62 y
-- dispersión 0,74 (la luz que se dispersa es el 8 %). Con dispersión ≈ 0,9 × extinción y la extinción a lo sumo
-- SKY_EXT_MAX vuelve la luz del día (comprobado en Mónaco). Se mira cada SKY_CHECK_S y solo se escribe si hace falta.
-- MARK:sky-mie-absorb
-- (10-dic, 21 h, el usuario en Córdoba: «veo el cielo muy nublado»; con 1,2 el cielo de un día despejado salía blanco
-- lechoso; con 0,35 sale azul) MARK:sky-mie-absorb
M.SKY_CHECK_S, M.SKY_EXT_MAX, M.SKY_ALBEDO = 2, 0.35, 0.9
M.skyGuardOn = true
local skyT = 0
local function vec3of(str)
  local a, b, c = tostring(str or ''):match('([%-%d%.eE]+)%s+([%-%d%.eE]+)%s+([%-%d%.eE]+)')
  return tonumber(a), tonumber(b), tonumber(c)
end
-- (13-dic, el usuario: «al salir del rally el cielo parpadea») con el tiempo real nevando, BeamNG.Earth sube la neblina
-- poco a poco y el guardián la bajaba a 0,35 cada 2 s: el cielo se apagaba y encendía. Solo actúa con algo nuestro en
-- marcha (tramo, rally, nieve o nuestro tiempo puesto). MARK:sky-guard-ours
local function oursActive()
  if saved or mieSaved or M.wxHeld then return true end
  local stg = package.loaded['earthRaid/stage']
  local st = stg and stg.state and stg.state()
  if st and st.phase ~= nil and st.phase ~= 'done' then return true end
  local rl = package.loaded['earthRaid/rally']
  return (rl and rl.state and rl.state()) ~= nil
end
function M.skyGuard(dt)
  if not M.skyGuardOn or not oursActive() then return end
  skyT = skyT + (dt or 0)
  if skyT < M.SKY_CHECK_S then return end
  skyT = 0
  local names = scenetree.findClassObjects and scenetree.findClassObjects('ScatterSky')
  local sky = names and names[1] and scenetree.findObject(names[1])
  if not sky then return end
  local e = vec3of(sky:getField('atmoMieExtinction', 0))
  local sc = vec3of(sky:getField('atmoMieScattering', 0))
  if not (e and sc) or e <= 0 then return end
  local ne = math.min(e, M.SKY_EXT_MAX)
  local ns = math.max(math.min(sc, ne), ne * M.SKY_ALBEDO)
  if math.abs(ne - e) < 1e-3 and math.abs(ns - sc) < 1e-3 then return end
  local fmt = function(v) return string.format('%.4f %.4f %.4f', v, v, v) end
  sky:setField('atmoMieExtinction', 0, fmt(ne))
  sky:setField('atmoMieScattering', 0, fmt(ns))
  log('I', TAG, string.format('sky: mie ext %.2f->%.2f scat %.2f->%.2f', e, ne, sc, ns))
end

-- Cada fotograma (barato si no hay nieve): bancos y vegetación que cargó tarde
-- (9-dic noche, tanda BJ, rehecho el 10-dic: el arreglo se perdió al sincronizar winter.lua) BeamNG.Earth cambia el agarre
-- en vivo con el tiempo real (beamngEarth/winter, «Frost, 0 °C»: el asfalto a 0,35/0,28 y tipo ICE al tercer reinicio en
-- Montecarlo). En los tramos que no son de nieve se le fuerza 'dry' cada GRIP_EVERY_S y al terminar se le devuelve
-- (force(nil)). Con el ajuste weather='real' fuera de online, no se toca. MARK:rally-grip
M.GRIP_COND, M.GRIP_EVERY_S = 'dry', 5
local gripT, gripOn, gripEw = 0, false, nil
-- Blanco del suelo según la nieve k (0..1) donde va el coche, en los rallies con nieve por altitud: abajo el suelo de
-- Earth tal cual y, subiendo, cada vez más blanco (en 8 pasos). Los materiales se suben al terreno de uno en uno, uno por
-- fotograma (~4 ms cada uno; todos a la vez eran 30 ms de tirón). MARK:ground-by-altitude
local gq = nil
function M.groundSnow(k)
  if not (saved and saved.mats) then return end
  k = math.floor(math.max(0, math.min(1, k)) * 8 + 0.5) / 8
  if saved.groundK == k then return end
  saved.groundK = k
  for n, s in pairs(saved.mats) do
    local m = scenetree.findObject(n)
    if m then
      if k <= 0 or not FS:fileExists(M.TEXTURE) then
        m.baseColorDetailTex = s.tex
        m.baseColorDetailStrength = Point2F(s.sx, s.sy)
      else
        local ds = (n == 'bngEarthGroundMud') and M.BANK_DETAIL or M.DETAIL_STRENGTH
        m.baseColorDetailTex = M.TEXTURE
        m.baseColorDetailStrength = Point2F(ds[1] * k, ds[2] * k)
      end
    end
  end
  saved.ownWhite = k > 0
  local tb = terrain()
  if tb then
    local okC, count = pcall(function() return tb:getMaterialCount() end)
    gq = okC and count and { tb = tb, i = 0, n = count } or nil
  end
end
local function groundPump()
  if not gq then return end
  local tb = gq.tb
  if gq.i < gq.n then
    local i = gq.i
    gq.i = i + 1
    pcall(function() local nm = tb:getMaterialName(i) if nm and nm ~= '' then tb:updateMaterial(i, nm) end end)
  else
    gq = nil
    pcall(function() tb:updateGridMaterials(vec3(-1e6, -1e6, 0), vec3(1e6, 1e6, 0)) end)
  end
end

function M.gripTick(dt)
  local stg = package.loaded['earthRaid/stage']
  local st = stg and stg.state and stg.state()
  local real = st and st.opt and st.opt.weather == 'real' and not st.session
  -- (15-dic) con la nieve por zonas (snowroad) la calzada la lleva el mod: BeamNG.Earth se queda en 'dry'. MARK:snowroad
  local zoned = false
  pcall(function() zoned = require('earthRaid/snowroad').wanted(st) == true end)
  local want = st ~= nil and st.phase ~= nil and (tostring(st.surface or ''):lower() ~= 'snow' or zoned) and not real
  -- (13-dic) en un rally con el tiempo del rally, también en la asistencia y los enlaces. MARK:rally-grip
  if not want and M.wxHeld and not saved then want = true end
  if not want and not gripOn then return end
  local okW, ew = pcall(require, 'beamngEarth/winter')
  if not (okW and ew and ew.force) then return end
  if want then
    -- (12-dic, pasada de rendimiento del TSN SS5: 5 tirones en winter.update en un tramo de TIERRA) force() rehace todos
    -- los modelos de suelo (apply) y se llamaba cada 5 s, aunque BeamNG.Earth guarda el valor forzado hasta force(nil).
    -- Ahora una sola vez, y otra solo si BeamNG.Earth se ha recargado (otro módulo). MARK:grip-once
    if not gripOn or gripEw ~= ew then
      if not gripOn then log('I', TAG, 'rally grip: road condition forced to ' .. M.GRIP_COND) end
      gripOn, gripEw = true, ew
      pcall(ew.force, M.GRIP_COND)
    end
  else
    gripOn, gripEw = false, nil
    pcall(ew.force, nil)
    log('I', TAG, 'rally grip: road condition back to BeamNG.Earth')
  end
end

function M.update(dt)
  pcall(M.skyGuard, dt)   -- MARK:sky-mie-absorb
  pcall(M.gripTick, dt)   -- MARK:rally-grip
  -- (13-dic) cediendo la nieve a Snow Anywhere el hielo de los ríos sigue siendo el nuestro (la losa con colisión y sus
  -- mallas): sin esto no había ni hielo ni vallas naranjas en el río helado. MARK:snow-anywhere-yield
  if not saved then if M.yieldOn then pcall(ice.update, dt) end return end
  if not saved.zoned then pcall(ice.update, dt) end   -- (15-dic) con nieve por altitud no hay ríos helados que mantener (daba tirones de 20 ms cada pocos segundos)
  groundPump()
  vegT = vegT + (dt or 0)
if vegT >= M.VEG_CHECK_S then
    vegT = 0
    snowVeg()
    local f = nil
    pcall(function() f = require('earthRaid/snowroad').vegSnow() end)
    if f ~= nil then   -- MARK:ground-by-altitude
      saved.zoned, saved.earthSnow = true, false
      if not saved.iceOff then saved.iceOff = true pcall(ice.clear) end
      M.groundSnow(smooth((f - M.GROUND_FROM) / math.max(0.01, M.GROUND_TO - M.GROUND_FROM)))
    end
  end
  -- (8-dic, pasada de rendimiento: 0,5 ms y 40 MB/min de basura de media) los bancos recorrían todo el trazado en cada
  -- fotograma para ver si había trozo cerca: 4 veces por segundo basta (a 100 km/h, 7 m). MARK:banks-throttle
  bankT = bankT + (dt or 0)
  if bankT >= M.BANK_CHECK_S then bankT = 0 updateBanks() end
  -- (9-dic) el servidor de BeamNG.Earth vuelve a 'real' al cambiar de zona (visto al saltar del km 1 al 11,5): se
  -- comprueba cada EARTH_CHECK_S y se pide otra vez (tras un salto contesta con retraso: no insistir más a menudo). MARK:earth-snow-keep
  if saved.earthSnow then
    earthT = earthT + (dt or 0)
    if earthT >= M.EARTH_CHECK_S then
      earthT = 0
      local wl = earthLook()
      local st = wl and wl.status and wl.status()
      local mode = st and st.state and st.state.mode
      if wl and mode ~= M.EARTH_SNOW then pcall(wl.request, M.EARTH_SNOW) log('I', TAG, 'earth snow look: again (' .. tostring(mode) .. ')') end
      -- (13-dic, auditoría Suecia SS4: tras saltar de zona Earth volvió a 'real' y el suelo quedó marrón, con el blanco del
      -- mod ya quitado) mientras Earth no confirme su nieve, vuelve el blanco del mod. MARK:earth-snow-fallback-back
      if wl and mode ~= M.EARTH_SNOW and not saved.ownWhite and FS:fileExists(M.TEXTURE) then
        saved.ownWhite = true
        for n in pairs(saved.mats) do
          local m = scenetree.findObject(n)
          if m then
            m.baseColorDetailTex = M.TEXTURE
            local ds = (n == 'bngEarthGroundMud') and M.BANK_DETAIL or M.DETAIL_STRENGTH
            m.baseColorDetailStrength = Point2F(ds[1], ds[2])
          end
        end
        local tb = terrain()
        if tb then pcall(refresh, tb) end
        log('I', TAG, 'earth snow look lost: own white ground back')
      end
      -- Earth ya tiene su nieve: fuera el blanco uniforme del mod (MARK:earth-snow-fallback)
      if wl and mode == M.EARTH_SNOW and saved.ownWhite then
        saved.ownWhite = false
        for n, s in pairs(saved.mats) do
          local m = scenetree.findObject(n)
          if m then m.baseColorDetailTex = s.tex m.baseColorDetailStrength = Point2F(s.sx, s.sy) end
        end
        local tb = terrain()
        if tb then pcall(refresh, tb) end
        log('I', TAG, 'earth snow look confirmed: own white ground off')
      end
    end
  end
end

-- (9-dic, el usuario: «en los vídeos hay mucha más nieve: montículos a los lados en sombra y zonas con mucha nieve en la
-- calzada») BeamNG.Earth trae su propio invierno (expWinter, del servidor): calzada con nieve pisada y rodadas, bancos de
-- nieve de quitanieves a los lados, suelo blanco cortado por el relieve (menos en solanas) y hierba bajo la nieve. Se pide
-- su preset mientras dura el tramo de nieve y al terminar vuelve el modo que tenía (normalmente 'real'). Sin tocar el
-- terreno (los bancos del mod siguen en alpha). Comparado con el Col de Turini 2026 (calzada blanca, bancos altos).
-- MARK:earth-snow-look
M.EARTH_SNOW = 'alpine'
M.EARTH_CHECK_S = 20   -- el servidor tarda en contestar mientras texturiza una zona nueva: no repetir antes
earthLook = function()
  local ok, wl = pcall(require, 'beamngEarth/winterlook')
  if not (ok and wl and wl.request) then return nil end
  local on = true
  pcall(function() on = beamngEarth_settings.get('expWinter') ~= false end)
  return on and wl or nil
end
earthSnowOn = function()
  local wl = earthLook()
  if not wl then return nil end
  local prev = 'real'
  pcall(function() local st = wl.status() prev = (st and st.state and st.state.mode) or 'real' end)
  if prev == M.EARTH_SNOW then prev = 'real' end
  pcall(wl.request, M.EARTH_SNOW)
  log('I', TAG, 'earth snow look: ' .. M.EARTH_SNOW .. ' (was ' .. tostring(prev) .. ')')
  return prev
end
local function earthSnowOff(prev)
  if not prev then return end
  local wl = earthLook()
  if wl then pcall(wl.request, prev) log('I', TAG, 'earth snow look: back to ' .. tostring(prev)) end
end

function M.enable()
  if M.SNOW_ROAD then M.earthRoad(M.SNOW_ROAD) end   -- MARK:earth-road
  if saved then return true end
  local tb = terrain()
  if not tb then log('W', TAG, 'no terrain block (bngEarthTerrain): no winter') return false end
  saved = { mats = {}, preset = nil }
  local roadOk = roadGroundReady()
  local useTex = FS:fileExists(M.TEXTURE)
  if not useTex then log('W', TAG, 'missing ' .. M.TEXTURE .. ': snow grip and weather only') end
  -- (9-dic) con el invierno de BeamNG.Earth su suelo ya va nevado según el relieve (sin nieve en roca ni en solanas): el
  -- blanco uniforme del mod lo tapaba todo. Se deja el suyo; el agarre y los árboles nevados siguen siendo del mod.
-- (15-dic) con nieve por zonas no se pide el aspecto de nieve a BeamNG.Earth (su servidor volvía a 'real' y el mod lo
  -- pedía otra vez cada 20 s): el blanco del suelo lo pone el mod según la altitud (M.groundSnow). MARK:ground-by-altitude
  local zoned = false
  pcall(function() zoned = require('earthRaid/snowroad').vegSnow() ~= nil end)
  saved.zoned = zoned
  saved.earthSnow = (not zoned) and earthSnowOn() or false   -- MARK:earth-snow-look
  -- (10-dic, el usuario en el Shakedown de Umeå: «no veo nieve en el suelo, ¿Suecia no era todo nevado?»: el servidor de
  -- Earth se quedaba en 'real' toda la pasada —«earth snow look: again (real)» cada 20 s— y el blanco del mod estaba
  -- apagado esperándolo) el suelo blanco del mod se pone siempre y solo se quita cuando Earth confirma su nieve.
  -- MARK:earth-snow-fallback
  local groundTex = useTex
  saved.ownWhite = useTex
  for _, n in ipairs(M.MATERIALS) do
    local m = scenetree.findObject(n)
    if m then
      local s = m.baseColorDetailStrength
      saved.mats[n] = { tex = m.baseColorDetailTex, sx = s and s.x or 0.25, sy = s and s.y or 0, gm = m.groundmodelName }
      local gm = M.GROUNDMODELS[n] or M.GROUNDMODEL
      if gm == M.ROAD_GM and not roadOk then gm = 'GRAVEL_WET' end
      if gm == M.GROUNDMODEL and be:getGroundModelIDByName(gm) < 0 then gm = M.GROUNDMODEL_FALLBACK end   -- MARK:er-snow-offroad
      m.groundmodelName = gm
      if groundTex then
        m.baseColorDetailTex = M.TEXTURE
        local ds = (n == 'bngEarthGroundMud') and M.BANK_DETAIL or M.DETAIL_STRENGTH
        m.baseColorDetailStrength = Point2F(ds[1], ds[2])
      end
    end
  end
  refresh(tb)
  pcall(function() require('earthRaid/snowroad').setOpenNames('SNOW', 'SLUSH') end)   -- MARK:open-gm-game
  if saved.zoned then pcall(M.groundSnow, 0) end   -- MARK:ground-by-altitude
  pcall(M.snowDust, true)
  local w = extensions.beamngEarth_weather
  if w and w.setPreset then
    -- (7-dic, noche: en Grecia seguía nevando) preset() devuelve el último preset manual aunque el tiempo esté en real;
    -- se guarda también el modo y, si era real, al quitar la nieve se vuelve a real (y se deja guardado así en los
    -- ajustes de BeamNG.Earth, para que no arranque nevando la próxima vez). MARK:winter-weather-mode
    saved.preset = w.preset and w.preset() or nil   -- MARK:weather-preset-override
    pcall(mieOff)
    pcall(w.setPreset, 'snow')
  end
  -- el color de otoño de las hojas (seasonlook) se congela mientras dura la nieve; después vuelve a ir solo
  local sl = extensions.beamngEarth_seasonlook
  if sl and sl.update then saved.seasonUpdate = sl.update sl.update = function() end end
  if useTex then snowVeg() end
  pcall(jsonWriteFile, M.SAVED_FILE, { mats = saved.mats, veg = saved.veg, wet = saved.wet, preset = saved.preset,
    earthSnow = saved.earthSnow }, true)
  log('I', TAG, 'winter on (' .. (useTex and 'white ground' or 'no texture') .. ', roads ' .. (roadOk and M.ROAD_GM or 'GRAVEL_WET') .. ')')
  return true
end

-- (27-nov, el usuario: «la nieve del exterior de la calzada está bien; me gustaría que soltase un poco más de polvo de nieve»)
-- el polvo que levantan las ruedas en la nieve es el emisor del juego BNGP_83 (partícula BNG_snow_contact): con nieve, el
-- doble de partículas, algo más grandes, que duran más y caen más despacio; al terminar se deja como estaba
M.DUST = { emitter = 'BNGP_83', particle = 'BNG_snow_contact',
  e = { ejectionPeriodMS = '5', ejectionVelocity = '1.8', velocityVariance = '0.6' },
  p = { sizes = '0.18', lifetimeMS = '2100', gravityCoefficient = '0.45' } }
local dustSaved = nil
function M.snowDust(on)
  local e, p = scenetree.findObject(M.DUST.emitter), scenetree.findObject(M.DUST.particle)
  if not (e and p) then return false end
  if on then
    if dustSaved then return true end
    dustSaved = { e = {}, p = {} }
    for f, v in pairs(M.DUST.e) do dustSaved.e[f] = e:getField(f, 0) e:setField(f, 0, v) end
    for f, v in pairs(M.DUST.p) do dustSaved.p[f] = p:getField(f, 0) p:setField(f, 0, v) end
  else
    if not dustSaved then return true end
    for f, v in pairs(dustSaved.e) do e:setField(f, 0, v) end
    for f, v in pairs(dustSaved.p) do p:setField(f, 0, v) end
    dustSaved = nil
  end
  pcall(function() p:reload() end)
  pcall(function() e:reload() end)
  return true
end

-- (27-nov, el usuario: «Suecia carga sin la nieve y al salir de boxes se activa; la nieve tiene que aparecer mientras carga y
-- desaparecer una vez finaliza el tramo o el rally completo») en un rally de nieve, la nieve se pone al cargar el rally (el
-- parque de asistencia incluido) y se mantiene entre tramos y en los enlaces: hold(true). Los tramos solo quitan lo suyo
-- (hielo del río, bancos); la nieve se va al terminar o cancelar el rally (hold(false) + disable). MARK:winter-hold-v1
local held = false
function M.hold(on) held = on == true end
function M.held() return held end

function M.disable(force)
  if M.swFrozenWater then   -- MARK:snow-anywhere-ice-check
    M.swFrozenWater = nil
    pcall(function() local sw = rawget(_G, 'snowWeather_core') if sw and sw.setOption then sw.setOption('frozenWater', true) end end)
  end
  if not M.wxHeld then pcall(wxRestore) end
  M.earthRoad(M.wxHeld and 'dry' or nil)   -- MARK:earth-road
  pcall(ice.clear)
  if held and not force then
    pcall(restoreBanks)
    road = nil
    return false
  end
  pcall(M.snowDust, false)
  if not saved then
    local f = jsonReadFile(M.SAVED_FILE)
    if type(f) == 'table' and type(f.mats) == 'table' then saved = f log('I', TAG, 'winter: restoring from ' .. M.SAVED_FILE) end
  end
  if not saved then return false end
  local s = saved
  pcall(FS.removeFile, FS, M.SAVED_FILE)
  saved = nil
  local tb = terrain()
  for n, o in pairs(s.mats) do
    local m = scenetree.findObject(n)
    if m then
      m.groundmodelName = o.gm
      m.baseColorDetailTex = o.tex
      m.baseColorDetailStrength = Point2F(o.sx, o.sy)
    end
  end
  refresh(tb)
  restoreVeg(s.veg)
  restoreWet(s.wet)
  earthSnowOff(s.earthSnow)   -- MARK:earth-snow-look
  restoreBanks()
  local sl = extensions.beamngEarth_seasonlook
  if sl and s.seasonUpdate then sl.update = s.seasonUpdate end
  local w = extensions.beamngEarth_weather
  -- (7-dic) se quita el preset de nieve (o vuelve el que hubiera): setPreset('real') lo quita, el modo no se toca
  if w and w.setPreset then pcall(w.setPreset, s.preset or 'real') end   -- MARK:weather-preset-override
  pcall(mieRestore)
  if w and w.getMode and w.getMode() == 'real' then
    pcall(function()
      local es = beamngEarth_settings
      if es and es.get('weatherMode') ~= 'real' then es.set('weatherMode', 'real') if es.save then es.save() end end
    end)
  end
  log('I', TAG, 'winter off')
  return true
end

function M.toggle() if saved then return M.disable() else return M.enable() end end

-- Llamada por el tramo: snow = true si su superficie es nieve
-- ---- el tiempo del rally (7-dic) ------------------------------------------------------------------------------------------
-- (7-dic, el usuario, viendo nieve en Kefalari en diciembre: el tiempo real de BeamNG.Earth era −4 °C y nevada; el Acrópolis
-- se corre en junio) Ajuste «weather»: 'rally' (por defecto) pone en los tramos que no son de nieve el tiempo del rally
-- (despejado y seco) y al terminar vuelve al tiempo real; 'real' deja el de hoy. En una prueba online siempre el del
-- rally, para que los tiempos se puedan comparar. Lo que había se guarda en disco (como la nieve). MARK:rally-weather
M.WX_FILE = '/temp/earthRaid/weather_saved.json'
-- (13-dic) estado de la calzada de BeamNG.Earth (beamngEarth/winter.force): 'dry' = agarre normal, 'packed_icy' = la
-- nieve compactada helada que le gusta al usuario, nil = la del tiempo real. MARK:earth-road
M.SNOW_ROAD = false   -- (13-dic) la calzada no se fuerza a nieve: el usuario quiere barro en la calzada
function M.earthRoad(cond)
  local w = extensions.beamngEarth_winter
  if w and w.force then pcall(w.force, cond) log('I', TAG, 'earth road: ' .. tostring(cond or 'real')) end
end
M.WX_DRY = 'clear'
local wxSaved
wxRestore = function()
  if not wxSaved then
    local f = jsonReadFile(M.WX_FILE)
    if type(f) == 'table' and f.mode then wxSaved = f end
  end
  if not wxSaved then return false end
  local s = wxSaved
  wxSaved = nil
  pcall(FS.removeFile, FS, M.WX_FILE)
  local w = extensions.beamngEarth_weather
  if not w then return false end
  pcall(w.setPreset, s.preset or 'real')   -- 'real' no es un preset: quita el que pusimos
  if s.look then pcall(function() local wl = earthLook() if wl then wl.request(s.look) end end) end   -- MARK:rally-weather-ground
  if not saved then M.earthRoad(nil) end
  pcall(mieRestore)
  if s.mode and w.getMode and w.getMode() ~= s.mode and w.setMode then pcall(w.setMode, s.mode) end
  if s.mode == 'real' then
    pcall(function()
      local es = beamngEarth_settings
      if es and es.get('weatherMode') ~= 'real' then es.set('weatherMode', 'real') if es.save then es.save() end end
    end)
  end
  log('I', TAG, 'weather: back to ' .. tostring(s.mode == 'real' and 'real' or s.preset))
  return true
end
M.wxRestore = wxRestore
local function wxApply(preset, opts, always)
  local want = 'rally'
  pcall(function() want = require('earthRaid/settings').get().weather or 'rally' end)
  if want == 'real' and not always and not (opts and opts.online) then return false end
  local w = extensions.beamngEarth_weather
  if not (w and w.setPreset and w.getMode) then return false end
  if not wxSaved then
    -- (7-dic, leído en beamngEarth/weather.lua) setPreset(nombre) pone un preset ENCIMA del modo (el modo no cambia) y
    -- preset() devuelve ese preset o nil; setPreset con un nombre que no es preset (p. ej. 'real') lo quita y vuelve el
    -- tiempo del modo. Se guarda el preset que hubiera (nil = ninguno). MARK:weather-preset-override
    wxSaved = { mode = w.getMode(), preset = w.preset and w.preset() or nil }
    -- (13-dic, el usuario: Finlandia nevada y con agarre de nieve en asfalto con «Del rally») el suelo blanco es el aspecto
    -- de invierno de Earth en modo 'real' y el agarre, su estado de la calzada (beamngEarth/winter: «Icy packed snow»):
    -- se guarda el aspecto y se ponen 'none' y calzada seca. MARK:rally-weather-ground
    pcall(function() local wl = earthLook() if wl then local st = wl.status() wxSaved.look = (st and st.state and st.state.mode) or 'real' end end)
    pcall(jsonWriteFile, M.WX_FILE, wxSaved, true)
  end
  pcall(mieOff)
  pcall(w.setPreset, preset)
  pcall(function() local wl = earthLook() if wl and wxSaved and wxSaved.look then wl.request('none') end end)   -- MARK:rally-weather-ground
  if not saved then M.earthRoad('dry') end
  log('I', TAG, 'weather: rally (' .. preset .. ')')
  return true
end
-- un rally sin nieve: el tiempo del rally desde la carga hasta el final (también en los enlaces)
function M.wxHold(on, opts)
  if on then M.wxHeld = wxApply(M.WX_DRY, opts) == true
  else M.wxHeld = false pcall(wxRestore) end
end
-- (13-dic, el usuario prueba el mod «Snow Anywhere» de duckstz, snowWeather_*: «me gusta cómo se ve y cómo se siente...
-- puede que dejemos esta nieve y eliminemos la nuestra; que la nieve de Earth no coincida con la del mod, para optimizar
-- el rendimiento») Con ese mod encendido, en un tramo de nieve Earth.Raid le cede la nieve: no pone su suelo blanco, sus
-- árboles ni su agarre, y a BeamNG.Earth le quita su nevada (2.700 copos encima de los 8.800 del mod), su aspecto de
-- invierno y su calzada helada, igual que en un rally seco. Al terminar el tramo vuelve todo (wxRestore en disable).
-- MARK:snow-anywhere-yield
M.YIELD_EXTERNAL = true
function M.externalSnow()
  if not M.YIELD_EXTERNAL then return false end
  local sw = rawget(_G, 'snowWeather_core')
  if not (sw and sw.getState) then return false end
  local ok, st = pcall(sw.getState)
  return ok and type(st) == 'table' and st.enabled == true and st.modEnabled ~= false
end
function M.yielded() return M.yieldOn == true end
function M.forStage(isSnow, opts)
  M.yieldOn = false
  if isSnow and M.externalSnow() then
    if saved and not held then M.disable() end
    M.wxHeld = false
    M.yieldOn = wxApply(M.WX_DRY, opts, true) == true
    -- (13-dic, medido en la repetición del shakedown de Umeå: 17 parones de 0,6-1,6 s en 150 s, todos en la comprobación
    -- de agua helada de Snow Anywhere, que repasa el agua cada vez que BeamNG.Earth carga zona; sin ella, 0 parones y de
    -- 28,8 a 36,5 fps) el hielo de los ríos ya lo pone Earth.Raid (losa con colisión): durante el tramo se apaga su
    -- opción «agua helada» (su ajuste público) y al terminar se le devuelve. MARK:snow-anywhere-ice-check
    pcall(function()
      local sw = rawget(_G, 'snowWeather_core')
      local st = sw and sw.getState and sw.getState()
      if st and st.frozenWater ~= false and sw.setOption then
        M.swFrozenWater = true
        sw.setOption('frozenWater', false)
        log('I', TAG, 'Snow Anywhere: frozen water off for the stage (own river ice)')
      end
    end)
    log('I', TAG, 'snow stage: external snow mod (Snow Anywhere) on, own winter and BeamNG.Earth snow off')
    return
  end
  if isSnow then
    M.wxHeld = false
    wxRestore()   -- la nieve guarda y repone el tiempo por su cuenta
    M.enable()
  else
    if not held then M.disable() end
    wxApply(M.WX_DRY, opts)
  end
end

return M
