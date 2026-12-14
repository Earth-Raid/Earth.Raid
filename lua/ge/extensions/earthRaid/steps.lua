-- Earth.Raid: escalones en la carretera de BeamNG.Earth (8-dic).
--
-- El usuario, en Montecarlo SS15 (Turini): «durante la subida hay un trozo de carretera mal generado que no permite seguir
-- avanzando; un poco más adelante está perfecta». Allí la superficie sube unos 3 m en 6 m (una pieza de BeamNG.Earth
-- 4 m por encima del terreno). Lo que pidió: 1) detectarlo solo, para avisar; 2) intentar salvarlo con un puente o una
-- rampa que quede perfecta, sin quitar la colisión del suelo de Earth; si no se puede, se queda en obras; 3) que el
-- auditor lo anote para llevar un registro de obras y ver si mejoran.
--
-- Cómo: por el eje de la línea de guía, cada metro, la superficie que pisa el coche (rayo desde arriba). Un salto de más
-- de JUMP m en un metro es un escalón. El trozo roto va desde EDGE_PAD m antes hasta que la superficie vuelve a ser
-- seguida durante SMOOTH_N m. Se intenta salvar con placas de acero de obra (la malla de las placas de hielo, con material
-- de asfalto) siguiendo la envolvente superior de la superficie en todo el ancho: ningún punto queda por encima de las
-- placas y empalman con la carretera buena en los dos extremos. Si la rampa resultante es demasiado empinada o larga,
-- no se pone nada y el trozo se avisa como obras. MARK:steps-v1
--
-- (8-dic, el usuario lo arregló a mano en el F11: primero «Flatten» para aplanar el suelo y luego «Smooth» para quitar
-- escalones e irregularidades; «aprende esta skill y que al pasar el jugador se lo aplane y cuando pase vuelva como estaba
-- en Earth; si se aplana, antes de que el jugador tenga visión del trabajo») PRIMERA OPCIÓN: aplanar y suavizar el terreno
-- por el ancho de la calzada (como sus dos pinceles), entre la carretera buena de antes y la de después, con el coche aún
-- a más de TF_MIN_AHEAD m; se vigila por si BeamNG.Earth recarga el terreno, y al dejarlo TF_RESTORE_M atrás se devuelve
-- cada celda a su altura original. Las placas quedan para cuando el terreno no se puede tocar. MARK:steps-terraform
local M = {}
local TAG = 'earthRaid.steps'

M.SHAPE = '/art/earthRaid/obras/plate.dae'
M.MATS = '/art/earthRaid/obras/main.materials.json'
M.STEP = 1            -- m entre muestras
M.JUMP = 0.35         -- salto de altura en un metro que se considera escalón
M.SMOOTH_N = 8        -- metros seguidos sin saltos para dar por buena la carretera de después
M.SMOOTH_DH = 0.2     -- salto máximo por metro en la carretera buena
M.EDGE_PAD = 12       -- metros de carretera buena antes del escalón en los que empieza la rampa
M.MAX_FIX_LEN = 45    -- trozo más largo que se intenta salvar
M.MAX_GRADE = 0.22    -- pendiente máxima de la rampa
M.HALF_W = 2.5        -- media anchura de la rampa (la que se mide)
M.SEG = 2.5           -- largo máximo de cada placa
M.SURE_AHEAD = 250    -- más lejos que esto el grafo de Earth puede no estar cargado: lo dudoso se espera
M.AHEAD = 700         -- metros por delante del coche que se miran
M.PER_TICK = 10       -- muestras por fotograma
M.WARN_M = 350        -- se avisa al jugador de un trozo sin arreglar a esta distancia

local S = { t = nil, upTo = 0, prevH = nil, run = nil, found = {}, objs = {}, matsLoaded = false, serial = 0 }

-- MARK:grid-bounds (14-dic) la zona, siempre recortada al terreno (pathgen.gridUpdate)
local function GU(tb) local ok, pg = pcall(require, 'earthRaid/pathgen') if ok and pg.gridUpdate then pg.gridUpdate(tb) end end

local function api() return rawget(_G, 'beamngEarth_api') end
local function guide() return package.loaded['earthRaid/guide'] end

-- punto del eje de la línea de guía, su dirección y la normal
local function axis(t, s)
  local a, g = api(), guide()
  if not (a and g and g.linePoint) then return nil end
  local ok, p = pcall(g.linePoint, a, t, s)
  local ok2, q = pcall(g.linePoint, a, t, s + 1)
  if not (ok and ok2 and p and q) then return nil end
  local dx, dy = q.x - p.x, q.y - p.y
  local l = math.sqrt(dx * dx + dy * dy)
  if l < 0.05 then return nil end
  return p, dx / l, dy / l
end

-- superficie más alta a lo ancho (y la del centro) en `s`
-- (8-dic, prueba en Montecarlo SS15: un «escalón de 5,9 m» en el pueblo, a 252 m, era el alero de una casa o un paso por
-- debajo, y se aplanaron 376 celdas para nada) el rayo sale a REF_UP m por encima de la superficie anterior (la que pisa
-- el coche), no desde 30 m: así no ve tejados, puentes ni ramas por encima. Devuelve también si lo pisado es terreno
-- (solo un escalón del terreno se arregla aplanando; uno de una malla de Earth no).
M.REF_UP = 2.5
M.ROAD_SURE_M, M.ROAD_FAR_M = 3, 40
M.OFF_ROAD_Z = 1.5
local function surfaceAt(t, s, ref)
  local p, fx, fy = axis(t, s)
  if not p then return false end   -- (punto de la línea repetido o sin línea: se salta, no se espera)
  local th = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(p.x, p.y, 0))
  if not th or th < -15 then return nil end
  local z0 = (ref and ref > th - 20 and ref < th + 20) and (ref + M.REF_UP) or (th + M.REF_UP)
  local hi, mid
  for _, l in ipairs({ -M.HALF_W, -M.HALF_W / 2, 0, M.HALF_W / 2, M.HALF_W }) do
    local x, y = p.x - fy * l, p.y + fx * l
    local h = be:getSurfaceHeightBelow(vec3(x, y, z0))
    -- (si el suelo sube más de REF_UP el rayo sale por debajo de él: vale el terreno de ese punto)
    local thl = core_terrain.getTerrainHeight(vec3(x, y, 0))
    if not h or h < -1e5 or (thl and h < thl - 0.3) then h = thl end
    if not h then return nil end
    hi = math.max(hi or -1e9, h)
    if l == 0 then mid = h end
  end
  -- (8-dic, misma prueba: con el grafo aún a medias la línea iba 18-35 m fuera de la carretera, por el pueblo, y eso
  -- parecía un escalón) un punto a entre ROAD_SURE_M y ROAD_FAR_M de la carretera del juego es dudoso: ni carretera ni
  -- camino sin cartografiar; no se mide. MARK:steps-sure-line
  local okR, n1, n2, dR = pcall(map.findClosestRoad, vec3(p.x, p.y, th))
  if okR and dR and dR > M.ROAD_SURE_M and dR < M.ROAD_FAR_M then return false end
  -- la altura de la carretera según el grafo del juego (la que BeamNG.Earth le da a la vía): un escalón solo es «carretera
  -- rota» si la superficie se separa de ella más de OFF_ROAD_Z m (si no, es la propia carretera: rampas, badenes)
  local zr
  if okR and n1 and n2 and dR and dR <= M.ROAD_SURE_M then
    pcall(function()
      local m = map.getMap()
      local A, B = m.nodes[n1].pos, m.nodes[n2].pos
      local sx, sy = B.x - A.x, B.y - A.y
      local L2 = sx * sx + sy * sy
      local u = L2 > 0.01 and math.max(0, math.min(1, ((p.x - A.x) * sx + (p.y - A.y) * sy) / L2)) or 0
      zr = A.z + (B.z - A.z) * u
    end)
  end
  return mid, hi, p, fx, fy, math.abs(mid - th) < 0.2, zr
end

local function addPlate(x, y, z, fx, fy, fz, len)
  local ok, o = pcall(function()
    local s = createObject('TSStatic')
    s:setField('shapeName', 0, M.SHAPE)
    s:setField('collisionType', 0, 'Visible Mesh')
    s:setField('decalType', 0, 'Visible Mesh')
    s:setField('canSave', 0, '0')
    local q = quatFromDir(vec3(fx, fy, fz):normalized(), vec3(0, 0, 1))
    local m = QuatF(q.x, q.y, q.z, q.w):getMatrix()
    m:setPosition(vec3(x, y, z))
    s:setTransform(m)
    s.scale = vec3(M.HALF_W * 2 / 20, (len + 0.2) / 20, 0.3)
    S.serial = S.serial + 1
    s:registerObject(('earthRaid_obrasPlate_%d_%d'):format(S.serial, os.time()))
    if scenetree.MissionGroup then scenetree.MissionGroup:addObject(s) end
    return s
  end)
  if ok and o then S.objs[#S.objs + 1] = o return true end
  return false
end

-- la rampa de un trozo roto: envolvente superior de la superficie (más alta a lo ancho), de `a` a `b`
local function plan(t, a, b)
  local pts = {}
  for s = a, b, M.STEP do
    local _, hi, p, fx, fy = surfaceAt(t, s)
    if not hi then return nil, 'surface not loaded' end
    pts[#pts + 1] = { s = s, z = hi + 0.03, p = p, fx = fx, fy = fy }
  end
  if #pts < 3 then return nil, 'too short' end
  local hull, i = { pts[1] }, 1
  while i < #pts do
    local q, bestJ, bestK = pts[i], nil, -1e9
    for j = i + 1, #pts do
      local k = (pts[j].z - q.z) / (pts[j].s - q.s)
      if k >= bestK then bestK, bestJ = k, j end
    end
    hull[#hull + 1] = pts[bestJ]
    i = bestJ
  end
  local grade = 0
  for h = 1, #hull - 1 do grade = math.max(grade, math.abs((hull[h + 1].z - hull[h].z) / (hull[h + 1].s - hull[h].s))) end
  return { pts = pts, hull = hull, grade = grade }
end

local function build(t, r)
  local pl, why = plan(t, r.from, r.to)
  if not pl then return false, why end
  if pl.grade > M.MAX_GRADE then return false, ('ramp too steep (%.0f%%)'):format(pl.grade * 100) end
  if not S.matsLoaded then S.matsLoaded = true pcall(loadJsonMaterialsFile, M.MATS) end
  local n = 0
  local hull = pl.hull
  for h = 1, #hull - 1 do
    local s0, z0, s1, z1 = hull[h].s, hull[h].z, hull[h + 1].s, hull[h + 1].z
    local k = math.max(1, math.ceil((s1 - s0) / M.SEG))
    for q = 0, k - 1 do
      local sa, sb = s0 + (s1 - s0) * q / k, s0 + (s1 - s0) * (q + 1) / k
      local za, zb = z0 + (z1 - z0) * q / k, z0 + (z1 - z0) * (q + 1) / k
      local pa, pb = axis(t, sa), axis(t, sb)
      if not (pa and pb) then return false, 'axis' end
      local hx, hy = pb.x - pa.x, pb.y - pa.y
      local len = math.sqrt(hx * hx + hy * hy + (zb - za) ^ 2)
      if addPlate((pa.x + pb.x) / 2, (pa.y + pb.y) / 2, (za + zb) / 2, hx, hy, zb - za, len) then n = n + 1 end
    end
  end
  pcall(function() be:reloadStaticCollision(false) end)
  return true, ('%d plates, max grade %.0f%%'):format(n, pl.grade * 100)
end

-- ---- aplanar y suavizar el terreno (Flatten + Smooth) -------------------------------------------------------------------
M.TF_HALF = 4.0          -- media anchura aplanada del todo (calzada y arcén)
M.TF_BLEND = 5.0         -- y a cada lado, de transición con el terreno de Earth
M.TF_END = 4.0           -- metros de transición a lo largo, en los dos extremos
M.TF_SMOOTH = 2          -- pasadas de suavizado (media de los vecinos)
M.TF_MIN_AHEAD = 180     -- se aplana con el coche a más de esto del trozo (que no se vea hacerlo)
M.TF_RESTORE_M = 200     -- y se devuelve con el coche a esto pasado el trozo
M.TF_SIDE_DZ = 1.5      -- (diferencia entre los dos lados a partir de la que uno es muro o barranco)
M.TF_ALONG = 4         -- suavizado a lo largo: media de ±4 m
M.TF_CHECK_S = 1         -- cada cuánto se mira si BeamNG.Earth ha vuelto a poner su terreno

local function terrainBlock() return scenetree.findObject('bngEarthTerrain') end
-- (8-dic, el usuario: tras aplanar, el césped seguía a la altura de antes y tapaba el coche) la hierba (GroundCover) no
-- se entera sola de que el terreno ha cambiado: se vuelve a sembrar sobre el terreno de ahora. MARK:steps-regrass
local function regrass()
  for _, nm in ipairs(scenetree.findClassObjects('GroundCover') or {}) do
    local g = scenetree.findObject(nm)
    if g then pcall(function() g:postApply() end) end
  end
end
-- media anchura de la calzada en `s` (la del grafo del juego) y el material del terreno de la carretera buena
local function roadHalf(p)
  local ok, r = pcall(function()
    local n1, n2, d = map.findClosestRoad(p)
    local m = map.getMap()
    if n1 and n2 and d and d < 6 then return ((m.nodes[n1].radius or 3) + (m.nodes[n2].radius or 3)) / 2 end
  end)
  return ok and r or nil
end
local function thAt(x, y)
  local h = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
  return type(h) == 'number' and h > -15 and h or nil
end

-- la superficie buena en los dos extremos, y en medio una recta suave (como pasar Flatten de un extremo al otro)
local function terraform(t, r)
  local tb = terrainBlock()
  if not tb then return false, 'no terrain' end
  -- la superficie buena de cada extremo: el primer punto medible a partir del extremo hacia fuera (hasta 10 m)
  local function goodEnd(s0, dir)
    for k = 0, 10, 1 do
      local h = surfaceAt(t, s0 + dir * k)
      if h then return h end
    end
    return nil
  end
  local hA = goodEnd(r.from, -1)
  local hB = goodEnd(r.to, 1)
  if not (hA and hB) then return false, 'surface not loaded' end
  -- (8-dic, «lo más parejo y simétrico posible») el ancho, el de la calzada del juego (más 1 m de arcén) y centrado en su
  -- eje; el suelo aplanado se pinta con el material de la carretera buena de los extremos
  local pA, pB = axis(t, r.from), axis(t, r.to)
  local half = M.TF_HALF
  local hw = (pA and roadHalf(pA)) or (pB and roadHalf(pB))
  if hw then half = math.max(2.5, math.min(6, hw + 1)) end
  local mat
  pcall(function() if pA then local mi = tb:getMaterialIdxWs(vec3(pA.x, pA.y, 0)) if mi and mi ~= 0 then mat = mi end end end)
  local cells, order = {}, {}
  local from, to = r.from - M.TF_END, r.to + M.TF_END
  -- (8-dic, el usuario: «no quiero bajar el césped; quiero aplanar el suelo a ras del césped para que quede más
  -- natural») la altura de cada corte de la calzada es la del suelo natural a sus dos lados (donde está el césped), no una
  -- recta entre los extremos: así no se cava una zanja ni el césped queda por encima. Si un lado es un muro o un
  -- barranco (más de TF_SIDE_DZ de diferencia con el otro), vale el otro lado; si los dos, la recta. Luego se suaviza a lo
  -- largo (media de ±TF_ALONG m) y en los extremos empalma con la carretera buena. MARK:steps-grass-level
  local side = {}
  for sv = from, to, 0.5 do
    local p, fx, fy = axis(t, sv)
    if not p then goto nextSide end
    do
    local u = math.max(0, math.min(1, (sv - r.from) / math.max(1, r.to - r.from)))
    local line = hA + (hB - hA) * (u * u * (3 - 2 * u))
    local dist = half + 1.5
    local zl = thAt(p.x + fy * dist, p.y - fx * dist)
    local zr = thAt(p.x - fy * dist, p.y + fx * dist)
    local z
    if zl and zr and math.abs(zl - zr) <= M.TF_SIDE_DZ then z = (zl + zr) / 2
    elseif zl and math.abs(zl - line) <= M.TF_SIDE_DZ then z = zl
    elseif zr and math.abs(zr - line) <= M.TF_SIDE_DZ then z = zr
    else z = line end
    side[#side + 1] = { s = sv, z = z }
    end
    ::nextSide::
  end
  local k = math.floor(M.TF_ALONG / 0.5)
  local prof = {}
  for i = 1, #side do
    local sum, n = 0, 0
    for j = math.max(1, i - k), math.min(#side, i + k) do sum, n = sum + side[j].z, n + 1 end
    prof[i] = sum / n
  end
  local profS = {}
  for i = 1, #side do profS[side[i].s] = prof[i] end
  for sv = from, to, 0.5 do
    local p, fx, fy = axis(t, sv)
    if not p or not profS[sv] then goto nextCut end
    do
    -- en los extremos (TF_END) se va pasando a la carretera buena
    local e = math.min(1, math.max(0, (sv - (r.from - M.TF_END)) / M.TF_END), math.max(0, ((r.to + M.TF_END) - sv) / M.TF_END))
    local zEnd = sv < (r.from + r.to) / 2 and hA or hB
    local zt = profS[sv] * e + zEnd * (1 - e)
    local ws = 1
    if sv < r.from then ws = 1 - (r.from - sv) / M.TF_END elseif sv > r.to then ws = 1 - (sv - r.to) / M.TF_END end
    for l = -(half + M.TF_BLEND), half + M.TF_BLEND, 0.5 do
      local x, y = p.x - fy * l, p.y + fx * l
      local gx, gy = math.floor(x + 0.5), math.floor(y + 0.5)
      local key = gx .. ':' .. gy
      local wl = math.abs(l) <= half and 1 or math.max(0, 1 - (math.abs(l) - half) / M.TF_BLEND)
      local w = wl * ws
      local c = cells[key]
      if not c then
        local h0 = thAt(gx, gy)
        if not h0 then return false, 'terrain not loaded' end
        c = { x = gx, y = gy, h0 = h0, w = 0 }
        cells[key] = c
        order[#order + 1] = c
      end
      if w > c.w then c.w, c.z = w, zt end
      if math.abs(l) <= half - 0.5 and ws >= 1 then c.road = true end
    end
    end
    ::nextCut::
  end
  for _, c in ipairs(order) do c.h1 = c.w > 0 and (c.h0 * (1 - c.w) + c.z * c.w) or c.h0 end
  -- Smooth: media con los vecinos (solo donde se ha tocado), TF_SMOOTH pasadas
  for _ = 1, M.TF_SMOOTH do
    local new = {}
    for _, c in ipairs(order) do
      if c.w > 0 then
        local sum, n = 0, 0
        for dx = -1, 1 do
          for dy = -1, 1 do
            local nb = cells[(c.x + dx) .. ':' .. (c.y + dy)]
            local h = nb and nb.h1 or thAt(c.x + dx, c.y + dy)
            if h then sum, n = sum + h, n + 1 end
          end
        end
        new[c] = n > 0 and (c.h1 * 0.4 + sum / n * 0.6) or c.h1
      end
    end
    for c, h in pairs(new) do c.h1 = h end
  end
  local n = 0
  for _, c in ipairs(order) do
    if c.w > 0 and math.abs(c.h1 - c.h0) > 0.01 then
      pcall(function() tb:setHeightWs(vec3(c.x, c.y, 0), c.h1) end)
      n = n + 1
    end
    if mat and c.road then
      pcall(function()
        local mi = tb:getMaterialIdxWs(vec3(c.x, c.y, 0))
        if mi and mi ~= 0 and mi ~= mat then c.m0 = mi tb:setMaterialIdxWs(vec3(c.x, c.y, 0), mat) end
      end)
    end
  end
  GU(tb)
  regrass()
  r.half = half
  r.cells = order
  r.tf = true
  r.checkAt = os.clock() + M.TF_CHECK_S
  -- ¿ha quedado conducible? (puede quedar una malla de Earth por encima del terreno: eso no se toca)
  local left = M.scanRange(t, r.from, r.to)
  local worst = 0
  for _, w in ipairs(left) do worst = math.max(worst, math.abs(w.maxJump or 0)) end
  return true, ('terrain flattened and smoothed: %d cells, ends %.1f -> %.1f m%s'):format(n, hA, hB,
    worst > M.OFF_ROAD_Z and (', still %.1f m off the road height (BeamNG.Earth mesh)'):format(worst) or '')
end

-- BeamNG.Earth ha vuelto a poner su terreno (al recargar la zona): se vuelve a aplanar con las mismas alturas
local function reapply(r)
  local tb = terrainBlock()
  if not (tb and r.cells) then return end
  local n = 0
  for _, c in ipairs(r.cells) do
    if c.w > 0 then
      local cur = thAt(c.x, c.y)
      if cur and math.abs(cur - c.h1) > 0.05 then
        c.h0 = cur   -- lo de ahora es lo de Earth: es lo que se devolverá
        pcall(function() tb:setHeightWs(vec3(c.x, c.y, 0), c.h1) end)
        n = n + 1
      end
    end
  end
  if n > 0 then GU(tb) regrass() log('I', TAG, ('broken road at %.0f m: terrain reloaded by Earth, %d cells flattened again'):format(r.from, n)) end
end

-- se devuelve el terreno como lo tenía BeamNG.Earth
local function restore(r)
  local tb = terrainBlock()
  if not (tb and r.cells) then r.cells, r.tf = nil, false return end
  local n = 0
  for _, c in ipairs(r.cells) do
    if c.w > 0 then
      local cur = thAt(c.x, c.y)
      if cur and math.abs(cur - c.h1) < 0.05 then pcall(function() tb:setHeightWs(vec3(c.x, c.y, 0), c.h0) end) n = n + 1 end
    end
    if c.m0 then pcall(function() tb:setMaterialIdxWs(vec3(c.x, c.y, 0), c.m0) end) end
  end
  if n > 0 then GU(tb) regrass() end
  log('I', TAG, ('broken road at %.0f-%.0f m: terrain given back to BeamNG.Earth (%d cells)'):format(r.from, r.to, n))
  r.cells, r.tf, r.restored = nil, false, true
end

-- trozos rotos encontrados (para el auditor y el informe): { from, to, rise, fixed, why }
function M.found() return S.found end
-- (8-dic, noche, Montecarlo SS15 km 22,52: «carretera rota de 2,2 m» que era un puente pequeño de Earth; el piloto lo
-- cruzó sin problema) el tablero de un puente no sigue la altura del grafo, pero es una superficie seguida: un trozo
-- que se pisa sobre una malla (no terreno) y sin ningún salto de más de MESH_STEP m entre un metro y el siguiente no es
-- carretera rota. MARK:steps-deck
M.MESH_STEP = 0.6
function M.isDeck(run) return run.terrain == false and (run.jmp or 0) < M.MESH_STEP end

function M.debug()
  local f = {}
  for _, r in ipairs(S.found) do
    f[#f + 1] = ('%.0f-%.0f tried=%s fixed=%s why=%s tf=%s ahead=%s'):format(r.from, r.to, tostring(r.tried), tostring(r.fixed), tostring(r.why), tostring(r.tf ~= nil), tostring(r.firstSeenAhead and math.floor(r.firstSeenAhead)))
  end
  return { upTo = S.upTo, prevH = S.prevH, run = S.run ~= nil, n = #S.found, found = f }
end

function M.set(t)
  if S.t == t then return end   -- (el montaje lo vuelve a llamar al rehacer la meta: no se pierde lo hecho)
  M.clear()
  S.t = t
end

-- mide [from, to] del trazado sin colocar nada (auditor): devuelve los trozos rotos
function M.scanRange(t, from, to)
  -- (8-dic, 3.ª prueba en Montecarlo SS15) criterio final: un trozo roto es donde lo que pisa el coche se separa de la
  -- altura de la carretera del grafo del juego más de OFF_ROAD_Z m (la carretera de Earth dice una altura y el suelo otra:
  -- el montículo del km 1,24 iba 2,5-3 m por encima). Los saltos por sí solos daban falsos positivos (pueblos, rampas).
  -- El trozo sigue hasta SMOOTH_N m seguidos ya sin separarse, y se amplía EDGE_PAD m por cada lado. MARK:steps-graph-z
  local out, run, prev = {}, nil, nil
  for s = math.max(0, from), math.min(t.total, to), M.STEP do
    local mid, _, _, _, _, onTerr, zr = surfaceAt(t, s, prev)
    if mid == false then mid = nil end
    if mid and zr then
      local dev = mid - zr
      if math.abs(dev) > M.OFF_ROAD_Z then
        if not run then run = { from = math.max(0, s - M.EDGE_PAD), at = s, rise = 0, smooth = 0, terrain = true, maxDev = 0 } end
        if not onTerr then run.terrain = false end
        if math.abs(dev) > math.abs(run.rise) then run.rise = dev end
        run.maxJump = math.max(run.maxJump or 0, math.abs(dev))
        if prev then run.jmp = math.max(run.jmp or 0, math.abs(mid - prev)) end
        run.smooth = 0
      elseif run then
        run.smooth = run.smooth + M.STEP
        if run.smooth >= M.SMOOTH_N then
          run.to = math.min(t.total, s - M.SMOOTH_N + M.EDGE_PAD)
          if not M.isDeck(run) then out[#out + 1] = run end
          run = nil
        end
      end
    end
    prev = mid or prev
  end
  if run then run.to = math.min(t.total, to) if not M.isDeck(run) then out[#out + 1] = run end end
  return out
end

local function announce(r)
  local km = r.at / 1000
  local msg = r.fixed and ('Obras en el km %.2f: carretera de BeamNG.Earth reparada provisionalmente'):format(km)
    or ('¡Atención! Obras en el km %.2f: carretera de BeamNG.Earth rota (escalón de %.1f m)'):format(km, math.abs(r.rise))
  pcall(function() ui_message(msg, 8, 'earthRaid_steps', r.fixed and 'info' or 'warning') end)
end

-- durante el tramo: mira por delante del coche, intenta salvar los trozos rotos lejos de la vista y avisa
function M.update(along)
  local t = S.t
  if not (t and along) then return end
  local target = math.min(t.total, along + M.AHEAD)
  local n = 0
  -- (9-dic, medido con el jugador conduciendo: este repaso era el tirón más repetido del mod, 21 de 37 fotogramas
  -- lentos y hasta 62 ms) dos causas: tras un salto en el tramo medía todo lo de detrás del coche, y en la frontera
  -- (donde el mapa aún no ha cargado) reintentaba el mismo punto en cada fotograma, con la búsqueda cara de la línea de
  -- guía cada vez. Ahora no mide nada por detrás del coche y, cuando tiene que esperar al mapa, espera medio segundo.
  -- MARK:steps-wait-throttle
  if S.upTo < along - 20 then S.upTo = math.floor(along - 20) S.run = nil end
  local nowT = os.clockhp()
  if S.waitT and nowT < S.waitT then target = S.upTo end
  local function waitMap() S.waitT = os.clockhp() + 0.5 end
  while S.upTo < target and n < M.PER_TICK do
    local s = S.upTo
    S.upTo = S.upTo + M.STEP
    n = n + 1
    local mid, hi, _, _, _, onTerr, zr = surfaceAt(t, s, S.prevH)
    -- (8-dic, 14:50, el usuario bloqueado otra vez en el km 1,25: «¿por qué no se arregla como teníamos hecho?») la zona
    -- se medía con el coche a 700 m, con el grafo de allí aún sin cargar: la línea iba por el trazado (dudosa) y esos
    -- metros se saltaban para siempre. Lejos del coche (> SURE_AHEAD m) un punto dudoso o sin carretera se ESPERA; solo
    -- cerca, con el grafo ya cargado, se salta. MARK:steps-wait-graph
    if mid == false then
      if s > along + M.SURE_AHEAD then S.upTo = s waitMap() break end
      goto nextSample
    end
    if not mid then S.upTo = s waitMap() break end   -- aún sin cargar: se vuelve a intentar en el siguiente fotograma
    if not zr and s > along + M.SURE_AHEAD then S.upTo = s waitMap() break end
    if zr then
      local dev = mid - zr
      -- (la carretera inclinada de lado, km 1,13-1,15: el centro 1,1-1,4 m sobre la vía pero un lado 3-4 m más alto que
      -- el otro) también cuenta lo más alto a lo ancho. MARK:steps-cross
      if hi and hi - zr > M.OFF_ROAD_Z + 0.5 and math.abs(dev) <= M.OFF_ROAD_Z then dev = hi - zr end
      if math.abs(dev) > M.OFF_ROAD_Z then
        if not S.run then S.run = { from = math.max(0, s - M.EDGE_PAD), at = s, rise = 0, smooth = 0, terrain = true } end
        if not onTerr then S.run.terrain = false end
        if math.abs(dev) > math.abs(S.run.rise) then S.run.rise = dev end
        if S.prevH then S.run.jmp = math.max(S.run.jmp or 0, math.abs(mid - S.prevH)) end
        S.run.smooth = 0
      elseif S.run then
        S.run.smooth = S.run.smooth + M.STEP
        if S.run.smooth >= M.SMOOTH_N then
          S.run.to = math.min(t.total, s - M.SMOOTH_N + M.EDGE_PAD)
          S.run.firstSeenAhead = S.run.from - along
          if not M.isDeck(S.run) then
            S.found[#S.found + 1] = S.run
            log('W', TAG, ('broken road at %.0f-%.0f m (ground %.1f m off the road height)'):format(S.run.from, S.run.to, S.run.rise))
          end
          S.run = nil
        end
      end
    end
    S.prevH = mid
    ::nextSample::
  end
  for _, r in ipairs(S.found) do
    -- aplanado: vigilado mientras dura y devuelto a Earth cuando el coche lo ha dejado atrás
    if r.tf then
      if along > r.to + M.TF_RESTORE_M then restore(r)
      elseif os.clock() >= (r.checkAt or 0) then r.checkAt = os.clock() + M.TF_CHECK_S pcall(reapply, r) end
    end
    -- (8-dic) antes de que se vea: con el coche a más de TF_MIN_AHEAD m; si se encontró ya más cerca (en la salida),
    -- se hace igualmente: mejor un cambio a la vista que un tramo que no se puede pasar
    if not r.tried and (r.from - along > M.TF_MIN_AHEAD or (r.firstSeenAhead or 0) <= M.TF_MIN_AHEAD) and r.to > along then
      r.tried = true
      if r.to - r.from > M.MAX_FIX_LEN then r.why = 'too long'
      else
        local ok, info
        -- se vuelve a medir justo antes (la línea puede haber cambiado al llegar el grafo): si ya no hay escalón, nada
        local again = M.scanRange(t, r.from - 5, r.to + 5)
        if #again == 0 then r.gone = true ok, info = false, 'no step any more'
        elseif r.terrain ~= false then ok, info = terraform(t, r)
        else ok, info = false, 'mesh step' end
        if not ok and not r.gone and info ~= 'surface not loaded' and info ~= 'terrain not loaded' then ok, info = build(t, r) end
        r.fixed, r.why = ok, info
        if not ok and (info == 'surface not loaded' or info == 'terrain not loaded') then r.tried = false end   -- otra vez cuando haya cargado
      end
      if r.tried then log(r.fixed and 'I' or 'W', TAG, ('broken road at %.0f-%.0f m: %s'):format(r.from, r.to, r.fixed and ('fixed, ' .. tostring(r.why)) or ('NOT fixed: ' .. tostring(r.why)))) end
    end
    if not r.warned and r.tried and not r.gone and r.at - along < M.WARN_M and r.at > along then
      r.warned = true
      announce(r)
    end
  end
end

function M.clear()
  for _, r in ipairs(S.found or {}) do if r.tf then pcall(restore, r) end end
  local had = #S.objs > 0
  for _, o in ipairs(S.objs) do pcall(function() o:delete() end) end
  S.t, S.upTo, S.prevH, S.run, S.found, S.objs = nil, 0, nil, nil, {}, {}
  if had then pcall(function() be:reloadStaticCollision(false) end) end
end

return M
