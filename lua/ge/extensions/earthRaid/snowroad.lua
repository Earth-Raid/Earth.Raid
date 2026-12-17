-- Earth.Raid: superficies de invierno por zonas en los rallies de asfalto con nieve (Montecarlo). MARK:snowroad
-- (15-dic, el usuario, tras probar el tramo vanilla «SS Sawmill West» de North Cascades, BeamNG 0.41: «hay que imitar el
-- mapa nuevo; su carretera era espectacular en cambios de terreno, superficies y agarre. Usarlo con cabeza: en las sombras
-- y penumbras donde haga frío, placas de hielo; deshelándose hacia abajo; y nieve donde debería haberla. Las rodadas, como
-- si hubiese nevado y hubieran pasado coches»).
--
-- El tramo se parte en segmentos de SEG_M. Cada uno tiene su estado según la ALTITUD real (en BeamNG.Earth la z del juego
-- es la altitud) y la SOMBRA (rayos hacia el sol bajo de enero: sureste, sur y suroeste):
--   dry (seco) -> wet (mojado, deshielo) -> slush (aguanieve) -> packed (nieve pisada con rodadas), y placas de hielo
--   (ice) solo en sombra, de ICE_LEN segmentos como mucho cada ICE_GROUP.
-- ASPECTO: DecalRoad sobre la calzada, centrados en la carretera del grafo (por donde pasan los coches), con las texturas
-- del juego (/assets/materials/decalroad/snow y /wet); materiales en art/earthRaid/snowroad/main.materials.json. Se montan
-- por trozos de 100 m solo por delante del coche y se quitan por detrás.
-- AGARRE: la calzada de Earth es una capa del terreno con un solo modelo de suelo; se le dan los valores del modelo del
-- juego que toca (ASPHALT_WET, SLUSH, SNOW_PACKED, ICE) cuando el coche cambia de segmento (be:setGroundModel por
-- nombre: no recarga la colisión). Fuera de la calzada, lo mismo con los dos suelos propios (ER_SNOW campo, ER_SNOWMUD
-- arcén): hierba y aguanieve abajo, nieve y banco de nieve arriba. winter.gripTick deja la calzada de BeamNG.Earth en
-- 'dry' mientras tanto para que no la reescriba.
--   local s = require('earthRaid/snowroad')   s.status()   s.test(0.9) (nieve fija)   s.test() (por altitud)
local geo = require('earthRaid/geo')
local M = {}

-- rallies donde la nieve va por altitud: metros sin nieve (low) y con nieve completa (high)
M.EVENTS = { ['imp-rallye-monte-carlo-2026'] = { low = 900, high = 1400 } }
M.SEG_M = 20
M.WET_RUN_M = 60        -- el agua del deshielo corre cuesta abajo hasta esto
M.CHUNK_M = 100
M.STEP_M = 4
M.AHEAD_M = 320          -- más lejos el terreno de Earth aún no es el definitivo (la calcomanía queda hundida y parpadea)
M.BEHIND_M = 80
M.SETTLE_M = 140         -- al acercarse se comprueba que el suelo no ha cambiado bajo el trozo; si cambió, se rehace
M.TICK_S = 0.1
M.OVER_OBJECTS = false   -- con true, el primer DecalRoad de cada fotograma cuesta ~22 ms
M.MAT_FILE = '/art/earthRaid/snowroad/main.materials.json'
M.SUN = { { 150, 22 }, { 180, 24 }, { 210, 22 } }   -- azimut (0 norte, 90 este) y elevación del sol de enero
M.SHADE_RAY_M = 220
M.ICE_GROUP, M.ICE_LEN, M.ICE_P = 8, 2, 0.45
-- (15-dic, el usuario: «cuesta mucho frenar bajando antes de las horquillas») sin placas de hielo en la frenada de una
-- curva cerrada (giro de ICE_NO_TURN_DEG o más en 24 m dentro de los ICE_NO_TURN_M siguientes) ni bajando más de ICE_NO_DOWN
M.ICE_NO_TURN_DEG, M.ICE_NO_TURN_M, M.ICE_NO_DOWN = 45, 90, 0.07
-- (15-dic, el usuario: «el aguanieve queda genial, pero no suena a agua ni hace aquaplaning») el SLUSH del juego con
-- pérdida de agarre con la velocidad (hydrodynamicFriction) y el sonido y las salpicaduras del asfalto mojado
M.SLUSH = { hydro = 0.010, ctype = 'ASPHALT_WET' }
M.BRIDGE_MAX_M = 220     -- donde el KML recorta una curva, la nieve sigue la carretera por el grafo hasta esta longitud; si no, se corta
M.REGEN_PER_TICK = 3     -- calcomanías que se rehacen por llamada cuando BeamNG.Earth cambia el bloque de terreno
-- (15-dic, el usuario: «la nieve resbala demasiado para llevar ruedas de nieve, y sin nieve agarra demasiado en el
-- asfalto») multiplicador del agarre del suelo del juego en cada estado (el neumático de nieve multiplica igual en todo)
M.GRIP = { dry = 0.88, edge = 0.88, dust = 0.92, wet = 0.92, slush = 1.0, packed = 1.3, ice = 1.3 }
M.DECALS_PER_TICK = 2    -- calcomanías creadas por llamada (1-5 ms cada una): un trozo entero de golpe daba tirones de 20-60 ms
M.ROAD_GM = { wet = 'ASPHALT_WET', dust = 'ASPHALT_WET', slush = 'SLUSH', packed = 'SNOW_PACKED', ice = 'ICE' }   -- dry: el suyo
M.ROAD_NAMES = { 'ASPHALT_OLD', 'GROUNDMODEL_ASPHALT_OLD', 'ASPHALT', 'GROUNDMODEL_ASPHALT1' }
M.OPEN_GM = { bare = { 'GRASS', 'SLUSH' }, thaw = { 'SLUSH', 'SLUSH' }, mid = { 'SNOW', 'SLUSH' }, high = { 'SNOW', 'SNOWBANK' } }
M.OPEN_NAMES = { 'ER_SNOW', 'ER_SNOWMUD' }
M.SA_LEVEL = { bare = 0.0, thaw = 0.2, mid = 0.5, high = 0.8 }

local line, prof, curKey, fixed, refGame = nil, nil, nil, nil, nil
local segs, chunks, serial = {}, {}, 0
local tickT, assertT = 0, 0
local tbFile, lost = nil, 0
local clock = 0
local curCond, curBand, curF = nil, nil, nil

local function api() return rawget(_G, 'beamngEarth_api') end
local function gms() local e = rawget(_G, 'core_environment') return e and e.groundModels or nil end
local function rnd(k) local x = math.sin(k * 12.9898 + 4.1) * 43758.5453 return x - math.floor(x) end

function M.loadMaterials()
  if scenetree.findObject('er_iceplate') then return true end
  pcall(function() loadJsonMaterialsFile(M.MAT_FILE) end)
  return scenetree.findObject('er_iceplate') ~= nil
end

local function groundZ(x, y)
  local v = be:getPlayerVehicle(0)
  local top = (v and v:getPosition().z or 1000) + 250
  local ok, h = pcall(function() return be:getSurfaceHeightBelow(vec3(x, y, top)) end)
  if ok and type(h) == 'number' and h > -1e6 and h < top then return h end
  return nil
end

-- centro y semianchura de la carretera del grafo junto a un punto (a menos de 9 m)
local function roadAt(x, y, z)
  local ok, cx, cy, hw = pcall(function()
    local n1, n2, d = map.findClosestRoad(vec3(x, y, z))
    local nodes = map.getMap().nodes
    local a, b = n1 and nodes[n1], n2 and nodes[n2]
    if not (a and b and d and d < 9) then return nil end
    local sx, sy = b.pos.x - a.pos.x, b.pos.y - a.pos.y
    local l2 = sx * sx + sy * sy
    if l2 < 0.01 then return nil end
    local u = math.max(0, math.min(1, ((x - a.pos.x) * sx + (y - a.pos.y) * sy) / l2))
    local ra, rb = a.radius or 3, b.radius or 3
    local l = math.sqrt(l2)
    return { a.pos.x + sx * u, a.pos.y + sy * u, math.max(2.2, math.min(5, ra + (rb - ra) * u)), n1, n2, sx / l, sy / l }
  end)
  if ok and type(cx) == 'table' then return cx[1], cx[2], cx[3], cx[4], cx[5], cx[6], cx[7] end
  return nil
end

local function gameXY(t, s)
  local a = api()
  local la, lo = geo.toGeo(t, geo.at(t, math.max(0, math.min(t.total, s))))
  local x, y = a.toGame(la, lo, 0)
  if type(x) == 'table' then x, y = x.x, x.y end
  return x, y
end

function M.setTrack(t)
  if not (t and api()) then line = nil return false end
  local pts, s = {}, 0
  while s <= t.total do
    local x, y = gameXY(t, s)
    if not x then break end
    pts[#pts + 1] = { x, y }
    s = s + M.STEP_M
  end
  line = { pts = pts, total = (#pts - 1) * M.STEP_M, t = t }
  refGame = pts[1] and { pts[1][1], pts[1][2] } or nil
  segs, chunks = {}, {}
  return #pts
end

local function shadeAt(x, y, z)
  local hit = 0
  for _, s in ipairs(M.SUN) do
    local az, el = math.rad(s[1]), math.rad(s[2])
    local dir = vec3(math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el))
    local d = castRayStatic(vec3(x, y, z + 1.5), dir, M.SHADE_RAY_M)
    if d and d < M.SHADE_RAY_M - 0.5 then hit = hit + 1 end
  end
  return hit / #M.SUN
end

-- estado de un segmento (se calcula una vez, con el suelo ya cargado, y no cambia: sin parpadeos)
local function segInfo(si)
  local g = segs[si]
  if g then return g end
  if not line or si < 0 then return nil end
  local i = math.floor((si + 0.5) * M.SEG_M / M.STEP_M) + 1
  local p = line.pts[math.min(#line.pts, i)]
  if not p then return nil end
  local z = groundZ(p[1], p[2])
  if not z then return nil end
  local shade = shadeAt(p[1], p[2], z)
  local f = fixed or math.max(0, math.min(1, (z - prof.low) / math.max(1, prof.high - prof.low)))
  local fe = f + (shade - 0.34) * 0.22 + (rnd(math.floor(si / 5)) - 0.5) * 0.06
  -- (15-dic, 4.ª pasada: «nieve más progresiva: poca abajo, algo manchado al subir y cada vez más capa») escalones:
  -- seco -> manchas en los bordes (edge) -> placas sueltas (dust) -> aguanieve -> nieve pisada a trozos -> blanca entera
  local base
  if fe < 0.15 then base = 'dry'
  elseif fe < 0.30 then base = 'edge'
  elseif fe < 0.45 then base = (rnd(si * 1.7 + 3) < (fe - 0.30) / 0.15 * 0.6 + 0.2) and 'dust' or 'edge'
  elseif fe < 0.60 then base = 'slush'
  else
    local cover = math.min(1, 0.45 + (fe - 0.60) / 0.25 * 0.55)
    base = rnd(si * 2.3 + 7) < cover and 'packed' or 'slush'
  end
  local ice = false
  if shade >= 0.66 and f >= 0.04 then
    local grp = math.floor(si / M.ICE_GROUP)
    local off = math.floor(rnd(grp * 3 + 1) * (M.ICE_GROUP - M.ICE_LEN + 1))
    local pos = si - grp * M.ICE_GROUP
    ice = rnd(grp * 5 + 2) < M.ICE_P and pos >= off and pos < off + M.ICE_LEN
  end
  if ice then
    local brake = false
    local function hd(j)
      local a, b = line.pts[math.max(1, math.min(#line.pts, j))], line.pts[math.max(1, math.min(#line.pts, j + 2))]
      return math.atan2(b[2] - a[2], b[1] - a[1])
    end
    for j = i, math.min(#line.pts - 8, i + math.floor(M.ICE_NO_TURN_M / M.STEP_M)), 3 do
      local d = math.abs(hd(j + 6) - hd(j))
      if d > math.pi then d = 2 * math.pi - d end
      if math.deg(d) >= M.ICE_NO_TURN_DEG then brake = true break end
    end
    local q = line.pts[math.min(#line.pts, i + 5)]
    local z2 = q and groundZ(q[1], q[2])
    if z2 and (z2 - z) / (5 * M.STEP_M) < -M.ICE_NO_DOWN then brake = true end
    if brake then ice = false end
  end
  g = { z = z, f = f, shade = shade, base = base, ice = ice }
  segs[si] = g
  -- (15-dic: «demasiada agua; solo donde se deshiele nieve o hielo; al sol se seca; siempre hacia abajo») la calzada
  -- mojada solo en la sombra y hasta WET_RUN_M por debajo de un tramo con nieve, aguanieve o hielo (el agua baja)
  return g
end

-- agua del deshielo: a la sombra y hasta WET_RUN_M por debajo de nieve, aguanieve o hielo (se mira a los dos lados)
local function wetOf(g, si)
  g.wetDone = true
  if not ((g.base == 'dry' or g.base == 'edge' or g.base == 'dust') and g.shade >= 0.34) then return end
  for d = 1, math.floor(M.WET_RUN_M / M.SEG_M) do
    for _, j in ipairs({ si - d, si + d }) do
      local h = segInfo(j)
      if h and h.z and h.z > g.z + 0.3 and (h.base == 'slush' or h.base == 'packed' or h.ice) then g.wet = true return end
    end
  end
end

local function decal(mat, texLen, prio, nodes, fs, fe, over)
  if #nodes < 2 then return nil end
  local d = createObject('DecalRoad')
  d:setField('material', 0, mat)
  d:setField('textureLength', 0, tostring(texLen))
  d:setField('renderPriority', 0, tostring(prio))
  d:setField('breakAngle', 0, '3')
  d:setField('improvedSpline', 0, 'true')
  d:setField('overObjects', 0, (over or M.OVER_OBJECTS) and 'true' or 'false')
  d:setField('startEndFade', 0, (fs or 0) .. ' ' .. (fe or 0))
  d.canSave = false
  for i, p in ipairs(nodes) do d:insertNode(vec3(p[1], p[2], p[3]), p[4], i - 1) end
  serial = serial + 1
  d:registerObject(('earthRaid_snowroad_%d_%d'):format(serial, os.time()))
  if scenetree.MissionGroup then scenetree.MissionGroup:addObject(d) end
  return d
end

-- una capa: tiras seguidas donde `pred` se cumple; funde solo donde cambia el estado (no en la unión de dos trozos)
local function layer(objs, N, prevG, nextG, pred, mat, texLen, prio, fade, nodeFn, reverse)
  local n, a = #N, nil
  local function emit(b, fe)
    local fs = (a > 1 or (prevG and not pred(prevG))) and fade or 0
    local nodes = {}
    for i = a, b do local q = nodeFn(N[i]) if q then nodes[#nodes + 1] = q end end
    if reverse then
      local r = {}
      for i = #nodes, 1, -1 do r[#r + 1] = nodes[i] end
      nodes, fs, fe = r, fe, fs
    end
    if #nodes >= 2 then objs[#objs + 1] = { mat, texLen, prio, nodes, fs, fe } end
    a = nil
  end
  for j = 1, n + 1 do
    local nd = N[j]
    local on = nd ~= nil and pred(nd.g) or false
    if a and nd and nd.brk then emit(j - 1, fade) end      -- corte de carretera: la tira acaba en el nodo anterior
    if on and not a then a = j end
    if not on and a then
      local b = j - 1
      if nd and not nd.brk then b = j end                   -- hasta el nodo del límite (lo comparte con la tira siguiente)
      emit(b, (nd ~= nil or (nextG and not pred(nextG))) and fade or 0)
    end
  end
end

-- (15-dic, el usuario, horquilla del km 4,4: «la nieve se ve antes de la curva, por donde iba la línea del GPS; esto no
-- debe pasar nunca») donde el KML recorta la curva, dos puntos seguidos caen en ramas distintas de la carretera: la
-- nieve sigue la carretera por el grafo (los nodos del camino, remuestreados) y nunca cruza por fuera de la calzada.
local function graphPath(a, b)
  local ok, res = pcall(function()
    local nodes = map.getMap().nodes
    local best, bestLen
    for _, s in ipairs({ a.n1, a.n2 }) do
      for _, e in ipairs({ b.n1, b.n2 }) do
        local path = (s == e) and { s } or map.getPath(s, e)
        if path and #path > 0 and path[1] == s and path[#path] == e then
          local pts = { { a.x, a.y } }
          for _, nm in ipairs(path) do
            local nn = nodes[nm]
            if nn then pts[#pts + 1] = { nn.pos.x, nn.pos.y, nn.radius or 3 } end
          end
          pts[#pts + 1] = { b.x, b.y }
          local len = 0
          for i = 2, #pts do len = len + math.sqrt((pts[i][1] - pts[i - 1][1]) ^ 2 + (pts[i][2] - pts[i - 1][2]) ^ 2) end
          if not bestLen or len < bestLen then best, bestLen = pts, len end
        end
      end
    end
    if not best or bestLen > M.BRIDGE_MAX_M then return nil end
    local out, acc, nextAt = {}, 0, M.STEP_M
    for i = 2, #best do
      local x0, y0, x1, y1 = best[i - 1][1], best[i - 1][2], best[i][1], best[i][2]
      local sl = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
      if sl > 0.01 then
        local ux, uy = (x1 - x0) / sl, (y1 - y0) / sl
        while nextAt <= acc + sl do
          local d = nextAt - acc
          if bestLen - nextAt > 1.5 then
            out[#out + 1] = { x0 + ux * d, y0 + uy * d, math.max(2.2, math.min(5, best[i][3] or best[i - 1][3] or a.hw)), ux, uy }
          end
          nextAt = nextAt + M.STEP_M
        end
        acc = acc + sl
      end
    end
    return out
  end)
  return ok and res or nil
end

local function isPacked(g) return g.base == 'packed' end
local function isWhite(g) return g.base == 'packed' and g.f >= 0.8 end
local function isSlush(g) return g.base == 'slush' end
local function isWet(g) return g.wet == true or g.base == 'slush' end
local function isDust(g) return g.base == 'dust' end
local function isEdge(g) return g.base == 'edge' or g.base == 'dust' end
local function isIce(g) return g.ice end
local function hasBank(g) return g.f >= 0.30 or (g.shade >= 0.66 and g.f >= 0.20) end

local function buildChunk(k)
  local per = math.floor(M.CHUNK_M / M.STEP_M)
  local i0, i1 = k * per + 1, math.min(#line.pts, (k + 1) * per + 1)
  if i1 - i0 < 1 then return { objs = {}, pts = {}, settled = true } end
  local segPer = math.floor(M.CHUNK_M / M.SEG_M)
  local N, over = {}, false
  local function push(nd)
    nd.z = nd.z or groundZ(nd.x, nd.y)
    if not nd.z then return end
    -- sobre una malla (puente, calle de malla) la calcomanía solo se ve con overObjects
    local okT, th = pcall(function() return core_terrain.getTerrainHeight(vec3(nd.x, nd.y, 0)) end)
    if okT and type(th) == 'number' and nd.z - th > 0.08 then over = true end
    N[#N + 1] = nd
  end
  local function copyOf(a, g) return { x = a.x, y = a.y, hw = a.hw, g = g, n1 = a.n1, n2 = a.n2, rx = a.rx, ry = a.ry } end
  -- el último nodo sobre carretera: el del trozo anterior, para empalmar
  local last = chunks[k - 1] and chunks[k - 1].lastNode or nil
  local matched = 0
  for i = i0, i1 do
    local p = line.pts[i]
    local s = (i - 1) * M.STEP_M
    local si = math.floor(math.min(s, (k + 1) * M.CHUNK_M - 0.01) / M.SEG_M)
    local g = segInfo(si)
    if g and not g.wetDone then wetOf(g, si) end
    local z0 = groundZ(p[1], p[2])
    if not (g and z0) then return nil end      -- suelo sin cargar: se intenta después
    local q, pp = line.pts[math.min(#line.pts, i + 1)], line.pts[math.max(1, i - 1)]
    local tx, ty = q[1] - pp[1], q[2] - pp[2]
    local tl = math.sqrt(tx * tx + ty * ty)
    local cx, cy, hw, n1, n2, rx, ry = roadAt(p[1], p[2], z0)
    -- solo la carretera que va en el sentido del tramo (ni la que cruza ni la otra rama de una horquilla)
    if cx and tl > 0.01 and math.abs((tx * rx + ty * ry) / tl) < 0.6 then cx = nil end
    if cx then
      matched = matched + 1
      local nd = { x = cx, y = cy, hw = hw, g = g, n1 = n1, n2 = n2, rx = rx, ry = ry }
      if not last then
        push(nd) last = nd
      else
        local dx, dy = cx - last.x, cy - last.y
        local d = math.sqrt(dx * dx + dy * dy)
        if d < 1.5 then
          if #N == 0 then push(nd) last = nd end      -- el nodo que comparte con el trozo anterior
        elseif d <= 2.6 * M.STEP_M and math.abs((dx * last.rx + dy * last.ry) / d) >= 0.7 then
          if #N == 0 then push(copyOf(last, g)) end
          push(nd) last = nd
        else
          -- salto: el KML recorta la curva o cambia de carretera. Por el grafo; sin camino corto, se corta la capa
          local path = graphPath(last, nd)
          if path then
            if #N == 0 then push(copyOf(last, g)) end
            for _, w in ipairs(path) do push({ x = w[1], y = w[2], hw = w[3], g = last.g or g, rx = w[4], ry = w[5] }) end
          else
            nd.brk = true
          end
          push(nd) last = nd
        end
      end
    end
  end
  if #N < 2 then return { objs = {}, pts = {}, settled = true, lastNode = last, matched = matched, partial = true } end
  for j, nd in ipairs(N) do
    local a, b = N[math.max(1, j - 1)], N[math.min(#N, j + 1)]
    local dx, dy = b.x - a.x, b.y - a.y
    local l = math.sqrt(dx * dx + dy * dy)
    nd.nx, nd.ny = l > 0.01 and -dy / l or 0, l > 0.01 and dx / l or 0
  end
  local prevG, nextG = segs[k * segPer - 1], segs[(k + 1) * segPer]
  if k > 0 and not prevG then prevG = segInfo(k * segPer - 1) end
  if not nextG then nextG = segInfo((k + 1) * segPer) end
  local objs = {}
  local function centre(extra) return function(nd) return { nd.x, nd.y, nd.z, nd.hw * 2 + extra } end end
  local function side(sgn, off, w)
    return function(nd)
      local o = type(off) == 'function' and off(nd) or off
      local x, y = nd.x + nd.nx * o * sgn, nd.y + nd.ny * o * sgn
      return { x, y, groundZ(x, y) or nd.z, type(w) == 'function' and w(nd) or w }
    end
  end
  layer(objs, N, prevG, nextG, isWet, 'er_wet', 60, 1, 12, centre(0))
  layer(objs, N, prevG, nextG, isWhite, 'er_snowroad_base', 32, 1, 15, centre(0.4))
  layer(objs, N, prevG, nextG, isSlush, 'er_slush', 128, 2, 10, centre(0.4))
  layer(objs, N, prevG, nextG, isPacked, 'er_snowroad_v1', 110, 2, 10, centre(0.8))
  layer(objs, N, prevG, nextG, isDust, 'er_snowroad_v2', 128, 2, 12, centre(-0.6))
  for _, sgn in ipairs({ 1, -1 }) do
    -- nieve vieja en los bordes de la calzada (sin pisar): manchas desde abajo
    layer(objs, N, prevG, nextG, isEdge, 'er_snowroad_v2', 128, 2, 10, side(sgn, function(nd) return nd.hw - 0.5 end, 1.6), sgn < 0)
  end
  for _, sgn in ipairs({ 1, -1 }) do
    layer(objs, N, prevG, nextG, isWet, 'er_wetedge', 128, 3, 6, side(sgn, function(nd) return nd.hw - 1.3 end, 3.5), sgn < 0)
    layer(objs, N, prevG, nextG, hasBank, 'er_snowbank', 12, 2, 15,
      side(sgn, function(nd) return nd.hw + 0.9 end, function(nd) return 2.2 + nd.g.f end), sgn < 0)
  end
  layer(objs, N, prevG, nextG, isIce, 'er_iceplate', 30, 4, 4, centre(0.2))
  local pts = {}
  for _, nd in ipairs(N) do pts[#pts + 1] = { nd.x, nd.y, nd.z } end
  -- partial: faltan carreteras del grafo bajo el trazado (lejos del coche aún no han cargado): se volverá a intentar
  return { objs = {}, todo = objs, pts = pts, settled = false, over = over, lastNode = last, matched = matched,
    partial = matched < 0.85 * (i1 - i0 + 1) }
end

local function clearChunk(k)
  local c = chunks[k]
  if c then for _, o in ipairs(c.objs) do pcall(function() o:delete() end) end end
  if c and c.old then for _, o in ipairs(c.old) do pcall(function() o:delete() end) end end
  chunks[k] = nil
end

function M.clear()
  for k in pairs(chunks) do clearChunk(k) end
  chunks = {}
  -- y los que se quedaran sueltos (Ctrl+L con nieve puesta)
  for _, o in ipairs(getObjectsByClass('DecalRoad') or {}) do
    local nm = o:getName() or ''
    if nm:sub(1, 19) == 'earthRaid_snowroad_' then pcall(function() o:delete() end) end
  end
end

-- monta por delante y quita por detrás; `maxBuild` trozos como mucho por llamada
function M.update(along, maxBuild)
  if not line then return 0 end
  local kFrom = math.floor(math.max(0, along - M.BEHIND_M) / M.CHUNK_M)
  local kTo = math.floor(math.min(line.total, along + M.AHEAD_M) / M.CHUNK_M)
  for k in pairs(chunks) do if k < kFrom or k > kTo then clearChunk(k) end end
  local built = 0
  for k = kFrom, kTo do
    local c = chunks[k]
    if not c then
      c = buildChunk(k)          -- nil: suelo sin cargar; se intenta en la siguiente llamada sin frenar a los demás
      if c then
        chunks[k] = c
        built = built + 1
        if k * M.CHUNK_M - along < M.SETTLE_M then c.settled = true end
      end
    elseif c.partial and not c.todo and (c.nextTry or 0) <= clock and (k + 1) * M.CHUNK_M > along then
      -- (15-dic, «la nieve a veces desaparece un buen rato») el trozo se montó cuando las carreteras de Earth aún no
      -- habían cargado ahí y quedó vacío o a medias: se reintenta cada segundo hasta que salgan (lo viejo sigue a la vista)
      c.nextTry = clock + 1.0
      local c2 = buildChunk(k)
      if c2 and (c2.matched or 0) > (c.matched or 0) then
        c2.settled, c2.old = c.settled, c.objs
        for _, o in ipairs(c.old or {}) do c2.old[#c2.old + 1] = o end
        chunks[k] = c2
        built = built + 1
      end
    elseif not c.settled and k * M.CHUNK_M - along < M.SETTLE_M then
      -- el terreno de Earth se afina al acercarse: si el suelo se ha movido bajo el trozo, se rehace una vez
      c.settled = true
      local moved = false
      for _, p in ipairs(c.pts) do
        local z = groundZ(p[1], p[2])
        if z and math.abs(z - p[3]) > 0.04 then moved = true break end
      end
      if moved then
        local c2 = buildChunk(k)
        if c2 then
          -- lo viejo sigue a la vista hasta que lo nuevo esté creado (sin hueco)
          c2.settled, c2.old = true, c.objs
          for _, o in ipairs(c.old or {}) do c2.old[#c2.old + 1] = o end
          chunks[k] = c2
          built = built + 1
        end
      end
    end
    if built >= (maxBuild or 2) then break end
  end
  -- las calcomanías pendientes: pocas por llamada y primero las del trozo donde va el coche
  local made, kCar = 0, math.floor(along / M.CHUNK_M)
  local function pump(k)
    local c = chunks[k]
    if not (c and c.todo) then return end
    while #c.todo > 0 and made < M.DECALS_PER_TICK do
      local s = table.remove(c.todo, 1)
      local d = decal(s[1], s[2], s[3], s[4], s[5], s[6], c.over)
      if d then c.objs[#c.objs + 1] = d end
      made = made + 1
    end
    if #c.todo == 0 then
      c.todo = nil
      if c.old then for _, o in ipairs(c.old) do pcall(function() o:delete() end) end c.old = nil end
    end
  end
  for k = kCar, kTo do if made < M.DECALS_PER_TICK then pump(k) end end
  for k = kFrom, kCar - 1 do if made < M.DECALS_PER_TICK then pump(k) end end
  -- tras un cambio de bloque de terreno de BeamNG.Earth: las calcomanías se rehacen sobre el terreno nuevo, pocas por
  -- llamada; y la que haya desaparecido (borrada por otro) hace que su trozo se monte otra vez
  local rg = 0
  local function regen(k)
    local c = chunks[k]
    if not (c and c.regen) or c.todo then return end
    while c.regen <= #c.objs and rg < M.REGEN_PER_TICK do
      local o = c.objs[c.regen]
      local okR = pcall(function() o:regenerate() end)
      if not okR then lost = lost + 1 clearChunk(k) return end
      c.regen = c.regen + 1
      rg = rg + 1
    end
    if c.regen and c.regen > #c.objs then c.regen = nil end
  end
  for k = kCar, kTo do if rg < M.REGEN_PER_TICK then regen(k) end end
  for k = kFrom, kCar - 1 do if rg < M.REGEN_PER_TICK then regen(k) end end
  return built
end

-- ---- agarre ------------------------------------------------------------------------------------------------------------
local custom = {}
local GM_FIELDS = { 'staticFrictionCoefficient', 'slidingFrictionCoefficient', 'hydrodynamicFriction', 'stribeckVelocity',
  'strength', 'roughnessCoefficient', 'fluidDensity', 'flowConsistencyIndex', 'flowBehaviorIndex', 'dragAnisotropy',
  'skidMarks', 'shearStrength', 'defaultDepth', 'collisiontype' }
-- el modelo de suelo de un estado para un nombre de calzada: el del juego con su agarre multiplicado (M.GRIP); el
-- aguanieve, además, con aquaplaning y el sonido del asfalto mojado
local function model(t, cond, name, own)
  local key = cond .. '|' .. name
  if custom[key] then return custom[key] end
  local srcName = M.ROAD_GM[cond]
  local src = srcName and t[srcName] and t[srcName].cdata or own
  local mult = M.GRIP[cond] or 1
  local res = src
  if src and ground_model and (mult ~= 1 or cond == 'slush') then
    local ok, gm = pcall(function()
      local g = ground_model()
      for _, f in ipairs(GM_FIELDS) do g[f] = src[f] end
      g.staticFrictionCoefficient = src.staticFrictionCoefficient * mult
      g.slidingFrictionCoefficient = src.slidingFrictionCoefficient * mult
      if cond == 'slush' then
        g.hydrodynamicFriction = M.SLUSH.hydro
        local wet = t[M.SLUSH.ctype] and t[M.SLUSH.ctype].cdata
        if wet then g.collisiontype = wet.collisiontype end
      end
      return g
    end)
    if ok and gm then res = gm end
  end
  custom[key] = res
  return res
end

local function setRoad(cond)
  local t = gms()
  if not t then return end
  for _, n in ipairs(M.ROAD_NAMES) do
    local own = t[n]
    if own and own.cdata then
      local from = cond and model(t, cond, n, own.cdata) or own.cdata
      pcall(function() be:setGroundModel(n, from) end)
    end
  end
  curCond = cond
end

-- los dos suelos propios de fuera de la calzada toman los valores de dos suelos del juego (también lo llama winter.enable)
function M.setOpenNames(open, verge)
  local t = gms()
  if not t then return false end
  for i, src in ipairs({ open, verge }) do
    local n = M.OPEN_NAMES[i]
    if t[n] and t[src] and t[src].cdata then pcall(function() be:setGroundModel(n, t[src].cdata) end) end
  end
  return true
end

-- metros del tramo donde está el coche: el `along` del tramo, salvo que el coche esté lejos de ese punto
function M.carAlong(a)
  a = math.max(0, a or 0)
  local v = be:getPlayerVehicle(0)
  if not (v and line and #line.pts > 0) then return a end
  local p = v:getPosition()
  local i = math.max(1, math.min(#line.pts, math.floor(a / M.STEP_M) + 1))
  local q = line.pts[i]
  -- (15-dic) solo si está MUY lejos (salto de pruebas): con 50 m, en las horquillas saltaba a la otra rama y la nieve
  -- de delante se quitaba y se ponía
  if (q[1] - p.x) ^ 2 + (q[2] - p.y) ^ 2 < 62500 then return a end
  local best, bi = math.huge, i
  for j, r in ipairs(line.pts) do
    local d = (r[1] - p.x) ^ 2 + (r[2] - p.y) ^ 2
    if d < best then best, bi = d, j end
  end
  return (bi - 1) * M.STEP_M
end

-- (16-dic, el usuario: «la nieve parpadea y, subiendo, el terreno se vuelve blanco de repente; que sea progresiva»)
-- El suelo de Snow Anywhere es uno para todo el mapa y cambia por escalones (polvo 1-4 hasta 0,33 y luego cubierto). Antes
-- se le mandaba la banda del segmento de 20 m (0 / 0,2 / 0,5 / 0,8): de 0,2 a 0,5 se saltaban dos escalones de polvo y
-- el terreno entero pasaba a blanco de golpe, y en el límite entre bandas (sombra, segmentos sueltos) iba y venía:
-- parpadeo. Ahora la nieve del coche se suaviza (~4 s), se pasa a nivel continuo y se recorren TODOS los escalones de uno
-- en uno, con histéresis y como mucho uno cada SA_MIN_S. MARK:sa-level-smooth
M.SA_STEPS = { 0, 0.03, 0.09, 0.16, 0.24, 0.33, 0.45, 0.6, 0.8 }
M.SA_MIN_S, M.SA_SMOOTH_S, M.SA_MARGIN = 6, 4, 0.015
local saF, saIdx, saT = nil, nil, 0
function M.saTarget(f)
  if f < 0.10 then return 0 end
  if f < 0.60 then return 0.03 + (f - 0.10) / 0.50 * 0.30 end
  return math.min(0.8, 0.33 + (f - 0.60) / 0.35 * 0.47)
end
local function saApply(i)
  pcall(function()
    local sw = rawget(_G, 'snowWeather_core')
    local stg = package.loaded['earthRaid/stage']
    if sw and sw.setOption and sw.getState().modEnabled and not (stg and stg.replayActive and stg.replayActive()) then
      sw.setOption('snowLevel', M.SA_STEPS[i])
      log('I', 'earthRaid.snowroad', ('Snow Anywhere level %.2f (car snow %.2f)'):format(M.SA_STEPS[i], saF or -1))
    end
  end)
  saIdx, saT = i, 0
end
local function saTick(f, dt)
  dt = dt or 0
  saT = saT + dt
  saF = saF and (saF + (f - saF) * math.min(1, dt / M.SA_SMOOTH_S)) or f
  local lv = M.saTarget(saF)
  local want = 1
  for i, s in ipairs(M.SA_STEPS) do if lv >= s then want = i end end
  if saIdx == nil then saApply(want) return end
  if want == saIdx or saT < M.SA_MIN_S then return end
  if want > saIdx and lv >= M.SA_STEPS[saIdx + 1] + M.SA_MARGIN then saApply(saIdx + 1)
  elseif want < saIdx and lv <= M.SA_STEPS[saIdx] - M.SA_MARGIN then saApply(saIdx - 1) end
end
function M.saReset() saF, saIdx, saT = nil, nil, 0 end

local function grip(a, dt)
  local g = segInfo(math.floor(a / M.SEG_M))
  if not g then return end
  if not g.wetDone then wetOf(g, math.floor(a / M.SEG_M)) end
  local cond = g.ice and 'ice' or (g.wet and (g.base == 'dry' or g.base == 'edge') and 'wet') or g.base
  assertT = assertT + (dt or 0)
  if cond ~= curCond or assertT > 0.5 then assertT = 0 setRoad(cond) end
  local band = g.f < 0.08 and 'bare' or g.f < 0.35 and 'thaw' or g.f < 0.7 and 'mid' or 'high'
  if band ~= curBand then
    curBand = band
    M.setOpenNames(M.OPEN_GM[band][1], M.OPEN_GM[band][2])
    -- (Snow Anywhere ya no sigue la banda a saltos: ver MARK:sa-level-smooth)
  end
  saTick(g.f, dt)   -- MARK:sa-level-smooth
  curF = g.f
end

function M.wanted(S)
  if not (S and S.track and S.surface == 'snow' and M.EVENTS[S.eventId or '']) then return false end
  if S.opt and S.opt.weather == 'real' and not S.session then return false end   -- con el tiempo real manda BeamNG.Earth
  return true
end

local function stop()
  M.clear()
  if curCond then setRoad(nil) end
  if curBand then M.setOpenNames('SNOW', 'SLUSH') end
  M.saReset()
  line, curKey, curCond, curBand, curF = nil, nil, nil, nil, nil
  segs = {}
end

-- desde stage.update, cada fotograma
function M.tick(S, dt)
  if not M.wanted(S) then
    if curKey then stop() end
    return
  end
  local key = tostring(S.eventId) .. '/' .. tostring(S.stageId) .. '/' .. tostring(S.reverse)
  if key ~= curKey then
    M.clear()
    prof = M.EVENTS[S.eventId]
    M.loadMaterials()
    M.setTrack(S.track)
    curKey = key
  end
  if not line then return end
  local a = M.carAlong(S.along)
  clock = clock + (dt or 0)
  grip(a, dt)
  tickT = tickT + (dt or 0)
  if tickT < M.TICK_S then return end
  tickT = 0
  -- BeamNG.Earth cambia el bloque de terreno cada ~128 m: las calcomanías se comprueban y se rehacen sobre el nuevo
  local tb = scenetree.findObject('bngEarthTerrain')
  local tf = tb and tostring(tb.terrainFile) or nil
  if tf ~= tbFile then
    if tbFile then for _, c in pairs(chunks) do if c then c.regen, c.settled = 1, false end end end
    tbFile = tf
  end
  M.update(a, 1)
end

-- nieve (0..1) donde va el coche, para los árboles nevados de winter.lua; nil: el tramo es todo de nieve
function M.vegSnow()
  local stg = package.loaded['earthRaid/stage']
  local S = stg and stg.state and stg.state()
  if not S then
    -- sin tramo (parque de asistencia, enlaces): por el rally en marcha
    local ok, ev = pcall(function()
      local r = package.loaded['earthRaid/rally']
      local rs = r and r.state and r.state()
      return rs and (rs.eventId or (type(rs.event) == 'table' and rs.event.id))
    end)
    if ok and ev and M.EVENTS[ev] then return 0 end
    return nil
  end
  if not M.wanted(S) then return nil end
  return curF or 0
end

-- BeamNG.Earth ha movido el origen (viaje, salto): si las coordenadas del juego han cambiado, se rehace todo
function M.onRebased()
  if not (line and refGame) then return end
  local ok, x, y = pcall(gameXY, line.t, 0)
  if ok and x and (x - refGame[1]) ^ 2 + (y - refGame[2]) ^ 2 < 0.25 then return end
  M.clear()
  curKey = nil
end

function M.status()
  local n, o = 0, 0
  for _, c in pairs(chunks) do if c then n = n + 1 o = o + #c.objs end end
  local stg = package.loaded['earthRaid/stage']
  local S = stg and stg.state and stg.state()
  local a = S and M.carAlong(S.along) or 0
  local si, near = math.floor(a / M.SEG_M), {}
  for j = si - 2, si + 14 do
    local g = segs[j]
    near[#near + 1] = g and string.format('%d:%s%s f%.2f s%.1f', j * M.SEG_M, g.base, g.ice and '+ICE' or '', g.f, g.shade) or (j * M.SEG_M .. ':?')
  end
  return { cond = curCond, band = curBand, f = curF, along = a, chunks = n, objs = o, near = near, lost = lost }
end

-- prueba: nieve fija f (0..1) o por altitud (nil); se vuelve a montar todo
function M.test(f)
  fixed = f
  M.clear()
  segs, curCond, curBand = {}, nil, nil
  return true
end

return M
