-- Earth.Raid: el montaje de un tramo como el rally del juego (medido en Utah NGRC26):
--   control horario antes de la salida (preaviso, cartel, sensores hacia la carretera, carpa, mesa, sillas, conos)
--   salida (2 carteles enfrentados, 2 sensores con el láser hacia el coche, semáforo con reloj delante a la derecha,
--   vallas con publicidad, fin de zona), avisos de peligro (1, 2 o 3 según el peligro), flechas en las curvas,
--   puntos de radio y médicos, público en las curvas lentas, cintas en las calles que salen del tramo,
--   meta (preaviso, 2 carteles, sensores, reloj), tablillas 3-2-1 y STOP con su carpa, y un parque de asistencia en el
--   aparcamiento más cercano a la salida.
local geo = require('earthRaid/geo')
local props = require('earthRaid/props')
local M = {}
local TAG = 'earthRaid'

-- Distancias del reglamento FIA (Anexo I, señalización de controles): control horario y salida = cartel amarillo,
-- >= 25 m, control rojo, 50-200 m, salida, 25 m, fin de zona beige; fin de tramo = aviso amarillo 100 m antes de la
-- meta lanzada y STOP 150-300 m después; radio y médico con preaviso a 100 m
M.STOP_AFTER_M = 150       -- el STOP, tras la meta
M.TC_BEFORE_M = 150        -- el control horario (punto de fichaje), antes de la salida (FIA: 50-200 m). En el mismo
                           -- sitio que el STOP del tramo al revés (FIA: 150-300 m tras la meta): un solo puesto por extremo
M.TC_ENTRY_M = 25          -- cartel amarillo antes del control
M.END_ZONE_M = 25          -- fin de zona beige tras la salida y tras el STOP
M.FINISH_WARN_M = 100      -- aviso amarillo de meta lanzada
M.SNAP_M = 8               -- el eje de la carretera del juego, si está a menos de esto del trazado del KMZ
-- Distribución estándar de la salida (la colocada a mano por el jugador en Córdoba SS1, 16-nov-2026), para todos los
-- tramos y eventos: carteles un poco antes de la línea y a la altura de los sensores (no los tapan), girados al
-- revés que los demás; semáforo con el reloj mirando al coche, 5,5 m por delante, a la derecha.
M.SIGN_BEFORE_M = 0.55     -- carteles de salida / meta / control: esto antes de su línea de sensores
M.SIGN_SIDE_M = 0.4        -- ... y su centro esto por fuera del radio de la carretera del grafo. Medido en Obejo (vista
                           -- cenital, 16-nov): la línea continua de borde está en el radio (BeamNG.Earth la pinta ahí) y el
                           -- asfalto sigue ~0,6 m más; el cartel mide 0,62 m: queda entre la línea y el final del asfalto
M.START_SIGN_YAW = 0
-- Carteles de las líneas con dos sentidos (salida = meta del tramo al revés): como en el rally del juego y como los
-- colocó el usuario (16-nov), uno a cada lado de los sensores: el de nuestro sentido antes de la línea, en el borde; el
-- del otro sentido pasada la línea y un poco más afuera (los dos se ven y ninguno tapa los sensores)
-- NORMA (22-nov, el usuario): los carteles de los dos sentidos van CUADRADOS, espalda con espalda en la misma línea
-- lateral, cada uno mirando hacia el origen de su sentido, con el hueco justo para el sensor entre los dos: el sensor
-- queda tapado desde el tramo en ambos sentidos. Vale para salidas, metas y parciales (siempre con sensor).
M.PAIR_FWD_M = 0.55         -- cada cartel, a esto de la línea (uno antes y otro después): 1,1 m de hueco para el sensor
M.PAIR_OUT_M = 0            -- el del otro sentido, en la misma línea lateral (antes 0,45 m más afuera: descuadrado)
M.SENSOR_SIDE_M = 1.0       -- (22-nov) el sensor, centrado ENTRE los dos carteles (medido: con 0,5 asomaba 0,4 m hacia la calzada)
M.SIGN_YAW = 0             -- todos los carteles de rally del juego: la cara está en -Y (vista en Córdoba SS1: a 180 se
                           -- veían por detrás desde el coche)
M.TREE_FWD_M = 6.3         -- semáforo: por delante de la línea...
M.TREE_SIDE_M = 0.4        -- ... fuera del borde derecho...
M.TREE_FWD_TRY = { 6.3, 5.8, 6.8, 7.4 }       -- (29-nov) sitios de Utah que se prueban si el de siempre cae en una calzada
M.TREE_SIDE_TRY = { 0.4, 1.2, 2.0, 2.8, 3.6 }
M.TREE_YAW = 15            -- ... con el reloj hacia el coche, un poco abierto hacia la carretera
M.RADIO_EVERY_M = 5000
M.SPECTATOR_MAX = 6
M.TAPE_MAX = 120
M.SIDE_PAD_M = 0.5         -- del radio de la carretera a los demás carteles (al final del asfalto)
M.ARROW_MIN_DEG = 40
M.BALES = 3                -- pacas de paja por curva peligrosa
M.SHIFT_TRY = { 4, -4, 8, -8, 12, -12, 18, -18, 25, -25 }

local function api() return rawget(_G, 'beamngEarth_api') end

-- Superficie del tramo (norma FIA: asfalto, tierra/grava, nieve/hielo o mixto). Cambia la anchura supuesta donde el
-- juego no tiene la carretera: una pista de tierra es más estrecha que una carretera asfaltada.
M.surface = 'asphalt'
M.DEFAULT_HW = { asphalt = 3.5, tarmac = 3.5, gravel = 2.75, dirt = 2.75, snow = 3.0, ice = 3.0, mixed = 3.25 }
function M.defaultHalfWidth() return M.DEFAULT_HW[M.surface] or 3.25 end

-- media anchura de la carretera en (lat, lon): del grafo de carreteras del juego si la carretera está ahí mismo (a
-- menos de SNAP_M); si no (un camino que el juego no tiene), la de la superficie del tramo
local function halfWidth(lat, lon)
  local ok, hw = pcall(function()
    local x, y, z = props.ground(lat, lon)
    local n1, n2, d = map.findClosestRoad(vec3(x, y, z))
    if not (d and d < M.SNAP_M) then return nil end
    local m = map.getMap()
    local r1 = n1 and m.nodes[n1] and m.nodes[n1].radius
    local r2 = n2 and m.nodes[n2] and m.nodes[n2].radius
    return math.max(r1 or 0, r2 or 0)
  end)
  if not ok or not hw or hw <= 0 then return M.defaultHalfWidth() end
  return math.max(2.5, math.min(8, hw))
end
M.halfWidth = halfWidth

-- ¿Carretera de doble sentido en lat, lon? (grafo del juego; sin saberlo, sí)
local function twoWay(lat, lon)
  local a = api()
  local ok, r = pcall(function()
    local x, y, z = props.ground(lat, lon)
    local n1, n2 = map.findClosestRoad(vec3(x, y, z))
    local m = map.getMap()
    local l = n1 and n2 and ((m.nodes[n1] and m.nodes[n1].links and m.nodes[n1].links[n2]) or (m.nodes[n2] and m.nodes[n2].links and m.nodes[n2].links[n1]))
    if not l then return nil end
    return not l.oneWay
  end)
  if ok and r ~= nil then return r end
  return true
end

-- lat, lon a `along` + `fwd` metros del tramo (siguiendo sus curvas), `right` metros a la derecha (negativo:
-- izquierda). Antes de la salida, en la prolongación recta; tras la meta, por t.after (la carretera que sigue a la
-- meta, la pone stage.lua) o en recta si no se conoce.
local function at(t, along, right, fwd)
  local d = along + (fwd or 0)
  local tr, x, y, dx, dy = t, nil, nil, nil, nil
  if t.startDir and along == 0 and d > -20 and d < 8 then
    -- salida con línea marcada por el usuario: marco recto en su dirección (MARK:user-start-line)
    x, y = t.pts[1][1] + t.startDir[1] * d, t.pts[1][2] + t.startDir[2] * d
    dx, dy = t.startDir[1], t.startDir[2]
  elseif d < 0 and t.before then
    -- antes de la salida, por la carretera que llega a ella (t.before va hacia atrás desde la salida)
    tr = t.before
    local e = math.min(-d, tr.total)
    x, y = geo.at(tr, e)
    local bx, by = geo.dirAt(tr, e)
    dx, dy = -bx, -by
    local over = -d - e
    x, y = x + bx * over, y + by * over
  elseif d > t.total and t.after then
    tr = t.after
    -- la carretera tras la meta no empieza justo en la línea (en Obejo, ~1 m antes): se mide desde la proyección de la
    -- meta sobre ella, o lo de "pasada la línea" caía encima de la línea
    if not t.afterOff then
      local ok, off = pcall(function()
        local fx, fy = geo.at(t, t.total)
        local fla, flo = geo.toGeo(t, fx, fy)
        local ax, ay = geo.toLocal(tr, fla, flo)
        local along = geo.project(tr, ax, ay, 1, 0, math.min(#tr.pts, 40))
        return along
      end)
      t.afterOff = (ok and type(off) == 'number' and off < 30) and off or 0
    end
    local e = math.min(d - t.total + t.afterOff, tr.total)
    x, y = geo.at(tr, e)
    dx, dy = geo.dirAt(tr, e)
    local over = (d - t.total + t.afterOff) - e
    x, y = x + dx * over, y + dy * over
  elseif d >= 0 and d <= t.total then
    x, y = geo.at(t, d)
    dx, dy = geo.dirAt(t, d)
  else
    local base = d < 0 and 0 or t.total
    x, y = geo.at(t, base)
    dx, dy = geo.dirAt(t, base)
    x, y = x + dx * (d - base), y + dy * (d - base)
  end
  -- todo se apoya en el eje de la carretera del juego (el KMZ va desplazado y girado respecto a ella): el punto del
  -- trazado se lleva al eje y la dirección es la de la carretera
  local blat, blon = geo.toGeo(tr, x, y)
  local cl, co, rx, ry = M.snap(blat, blon, dx, dy)
  -- (8-dic, el usuario: «el trazado de rally-maps o el que se importe debe seguir la carretera de Earth, para no colocar
  -- objetos fuera de la calzada ni mostrar el GPS fuera, salvo que sea necesario») donde el trazado se separa más de lo
  -- que alcanza snap (horquillas que corta, hasta 28 m en Montecarlo SS15), el mismo camino que la línea de guía: la
  -- carretera del juego entre los puntos buenos de antes y de después (guide.detourAt). MARK:track-follows-road
  if not cl and tr == t and d >= 0 and d <= t.total then
    pcall(function()
      local g = package.loaded['earthRaid/guide']
      local a = api()
      if not (g and g.detourAt and a) then return end
      local q = g.detourAt(a, t, d)
      local q2 = q and (g.detourAt(a, t, math.min(t.total, d + 2)) or nil)
      if not (q and q2) then return end
      local ex, ey = q2.x - q.x, q2.y - q.y
      local el = math.sqrt(ex * ex + ey * ey)
      if el < 0.2 then return end
      local la, lo = a.toGeo(q.x, q.y, q.z)
      local la2, lo2 = a.toGeo(q.x + ex / el, q.y + ey / el, q.z)
      if not (la and la2) then return end
      local k = math.cos(math.rad(la)) * 111195
      local gx, gy = (lo2 - lo) * k, (la2 - la) * 111195
      local gl = math.sqrt(gx * gx + gy * gy)
      if gl < 0.1 then return end
      cl, co, rx, ry = la, lo, gx / gl, gy / gl
    end)
  end
  if cl and (d < 0 or d > t.total) and d > -12 and d < t.total + 12 then
    -- cerca de la salida o de la meta, por fuera del trazado: la distancia a la línea se mide sobre la carretera (el
    -- camino de antes/después no empieza justo en la línea; en Obejo lo de "1 m pasada la meta" caía en la línea)
    local key = d < 0 and '_snap0' or '_snapT'
    if t[key] == nil then
      local base = d < 0 and 0 or t.total
      local bx, by = geo.at(t, base)
      local ddx, ddy = geo.dirAt(t, base)
      local la0, lo0 = geo.toGeo(t, bx, by)
      local sl, so = M.snap(la0, lo0, ddx, ddy)
      -- (sin carretera cargada todavía no se guarda nada: se vuelve a intentar en la siguiente llamada)
      t[key] = sl and { sl, so } or nil
    end
    local ref = t[key]
    if ref then
      local k = math.cos(math.rad(cl)) * 111195
      local ex, ny = (co - ref[2]) * k, (cl - ref[1]) * 111195
      local want = d < 0 and d or (d - t.total)
      local delta = want - (ex * rx + ny * ry)
      if math.abs(delta) < 5 then
        cl, co = cl + (ry * delta) / 111195, co + (rx * delta) / k
      end
    end
  end
  if cl then
    local r = right or 0
    local k = math.cos(math.rad(cl)) * 111195
    return cl + (-rx * r) / 111195, co + (ry * r) / k, rx, ry
  end
  x, y = x + dy * (right or 0), y - dx * (right or 0)
  local lat, lon = geo.toGeo(tr, x, y)
  return lat, lon, dx, dy
end

-- El eje de la carretera del juego junto a (lat, lon), con la dirección (dx, dy) del tramo: lat, lon del eje y su
-- dirección (este, norte) en el sentido del tramo; nil si no hay carretera cargada cerca o la cruza
local function snapMin(lat, lon, dx, dy, minDot, farM)
  if M.dry then return nil end
  local a = api()
  local ok, cl, co, rx, ry = pcall(function()
    local x, y, z = props.ground(lat, lon)
    local n1, n2, d = map.findClosestRoad(vec3(x, y, z))
    if not (n1 and n2 and d and d < M.SNAP_M) then return nil end
    local m = map.getMap()
    local p1, p2 = m.nodes[n1].pos, m.nodes[n2].pos
    local sx, sy = p2.x - p1.x, p2.y - p1.y
    local L2 = sx * sx + sy * sy
    if L2 < 0.01 then return nil end
    local u = math.max(0, math.min(1, ((x - p1.x) * sx + (y - p1.y) * sy) / L2))
    local cx, cy, cz = p1.x + sx * u, p1.y + sy * u, p1.z + (p2.z - p1.z) * u
    local L = math.sqrt(L2)
    local ux, uy = sx / L, sy / L
    local dot = ux * dx + uy * dy
    if math.abs(dot) < minDot then return nil end
    if dot < 0 then ux, uy = -ux, -uy end
    local la, lo = a.toGeo(cx, cy, cz)
    return la, lo, ux, uy
  end)
  if ok and cl then return cl, co, rx, ry end
  -- 18-nov (Pravia): findClosestRoad daba la carretera de al lado (un cruce, una paralela) y el punto se quedaba en el
  -- trazado del KMZ, desplazado: la línea de salida acababa medio fuera de la calzada. Se busca entre todas las
  -- carreteras cargadas a menos de SNAP_FAR_M la más cercana que vaya en el sentido del tramo
  local ok2, l2, o2, ux2, uy2 = pcall(function()
    local x, y = props.ground(lat, lon)
    if not x then return nil end
    local ix = props.roadIndex()
    if not ix then return nil end
    local C = props.CELL_M
    local best, bd = nil, farM ^ 2
    local seen = {}
    for gx = math.floor((x - farM) / C), math.floor((x + farM) / C) do
      for gy = math.floor((y - farM) / C), math.floor((y + farM) / C) do
        for _, sg in ipairs(ix.cells[gx .. ':' .. gy] or {}) do
          if not sg.virtual and not seen[sg] then
            seen[sg] = true
            local sx, sy = sg.bx - sg.ax, sg.by - sg.ay
            local L2 = sx * sx + sy * sy
            if L2 > 0.01 then
              local L = math.sqrt(L2)
              local dot = (sx * dx + sy * dy) / L
              if math.abs(dot) >= minDot then
                local u = math.max(0, math.min(1, ((x - sg.ax) * sx + (y - sg.ay) * sy) / L2))
                local cx, cy = sg.ax + sx * u, sg.ay + sy * u
                local dd = (x - cx) ^ 2 + (y - cy) ^ 2
                if dd < bd then
                  local ux, uy = sx / L, sy / L
                  if dot < 0 then ux, uy = -ux, -uy end
                  best, bd = { cx, cy, ux, uy }, dd
                end
              end
            end
          end
        end
      end
    end
    if not best then return nil end
    local la, lo = a.toGeo(best[1], best[2], 0)
    return la, lo, best[3], best[4]
  end)
  if ok2 and l2 then return l2, o2, ux2, uy2 end
  return nil
end
-- (28-nov, Umeå Sprint: la salida está en un cruce y el semáforo, 6 m pasada la línea, cogía la dirección de la calle
-- que cruza (55° de giro): quedaba de lado y la cámara de la cuenta atrás le veía la espalda) primero la carretera
-- que va de verdad en el sentido del tramo (menos de ~35°) y cerca; solo si no hay, la más cercana aunque cruce hasta 60°.
-- MARK:snap-aligned-first
M.SNAP_ALIGN_DOT = 0.82
function M.snap(lat, lon, dx, dy)
  local cl, co, rx, ry = snapMin(lat, lon, dx, dy, M.SNAP_ALIGN_DOT, M.SNAP_M)
  if cl then return cl, co, rx, ry end
  return snapMin(lat, lon, dx, dy, 0.5, M.SNAP_FAR_M)
end
M.SNAP_FAR_M = 22
M.TRACE_CLEAR_M = 2.2     -- (3-dic) barreras y mallas de curva, a más de esto del eje del tramo en cualquier punto
M.TIREWALL_LEN_M = 5.2    -- (3-dic) pared de neumáticos con flechas: 5,4 m de largo, un poco solapadas
M.TIREWALL_YAW = 0         -- su lona, mirando a quien llega por el tramo (eje Y del modelo hacia la calle cerrada)
M.ESCAPE_ARROW_SCALE = 1.4   -- (11-dic: a 2 se veían raras junto a las de tamaño normal; MARK:escape-one-sign) -- (2-dic) las flechas de las zonas de escape, al doble (la de Utah mide 0,47 x 1,28 m)

-- La línea en `along` + `fwd` (salida, meta, control): su centro en el eje de la carretera y su dirección
function M.lineAt(t, along, fwd)
  local lat, lon, dx, dy = at(t, along, 0, fwd)
  return lat, lon, dx, dy
end

-- metros de la meta al STOP (más corto si la carretera tras la meta lo es: el "Stop Control" del organizador)
function M.stopAt(t) return t.stopAt or M.STOP_AFTER_M end
-- metros de la salida al control horario: como el STOP, más cerca si la carretera de antes es más corta (así el TC de un
-- sentido y el STOP del otro caen en el mismo sitio)
function M.tcAt(t)
  if t.tcAlong then return t.tcAlong end
  -- (2-dic, auditoría: Suecia shakedown y SS8, aviso del TC a 13-19 m) el aviso amarillo, 25 m antes del TC, también tiene
  -- que caber en la carretera de antes: si es corta, el TC se acerca a la salida. MARK:tc-entry-fits
  if t.before and t.before.total > 1 then return math.max(60, math.min(M.TC_BEFORE_M, t.before.total - M.TC_ENTRY_M)) end
  return M.TC_BEFORE_M
end

-- tras el final del trazado, en línea recta
local function beyond(t, extra, right)
  return at(t, t.total, right, extra)
end

-- ---- edificios: nada se pone si hay un edificio o un muro entre la carretera y su sitio --------------------------------
M.AVOID = { hayBale = true, hayBale2 = true, fencePlain = true, fenceNgrc = true, fenceBlastr = true, fenceRotopad = true, fenceApm = true, fenceApmSpecial = true,
  specTarp = true, specTarp2 = true, specTarp3 = true, specTape = true, specGrid = true, gazebo3x3 = true, gazebo3x6 = true,
  gazebo3x6b = true, table = true, chair = true, cushion = true, ambulance = true, extinguisher = true }
M.PULL_IN = { start = true, finish = true, tc = true, tcEntry = true, finishEntry = true, stop = true, endArea = true,
  medical = true, medicalWarn = true, radio = true, radioWarn = true, board1 = true, board2 = true, board3 = true,
  danger = true, bendL = true, bendR = true, sensor = true, tree = true }
M.RAY_H = 1.5
M.dry = false                -- simulación: se cuenta lo que se pondría, sin crear nada (M.simulate)
M.skipped = 0

-- metros libres desde la carretera (`from` m al lado) hacia `right` antes de chocar con algo, o nil si está libre
local function freeTo(t, along, right, fwd, from)
  if M.dry or math.abs(right) < 0.5 then return nil end
  local a = api()
  local ok, hit = pcall(function()
    local la0, lo0 = at(t, along, from or 0, fwd)
    local la1, lo1 = at(t, along, right, fwd)
    local x0, y0, z0 = props.ground(la0, lo0)
    local x1, y1 = a.toGame(la1, lo1, 0)
    if not (x0 and x1) then return nil end
    local dir = vec3(x1 - x0, y1 - y0, 0)
    local d = dir:length()
    if d < 0.3 then return nil end
    local h = castRayStatic(vec3(x0, y0, z0 + M.RAY_H), dir / d, d + 0.6)
    if h and h < d + 0.5 then return h end
    return nil
  end)
  return ok and hit or nil
end

-- Norma (16-nov): en la calzada solo conos en el eje. Distancia mínima del centro de cada objeto a la línea de borde
-- (el radio de la carretera más cercana del juego, sea la del tramo o una que cruce); nil: puede ir en la calzada
-- (29-nov, auditoría: conos amarillos de peligro en la calzada de Sierra Morena SS1) coneY va en la cuneta: 0,5 m
M.CLEAR_M = { hayBale = 1.4, hayBale2 = 1.4, meshBarricade = 0.5, plasticBarrier = 0.8, plasticBarrierW = 0.8, barrel = 0.6, cone = false, coneS = false, coneY = 0.5, tapeY = false, markY = 0.5, lamp = 2.0, sndCrowd = false, sndCheer = false, sndGenerator = false, gazebo3x3 = 2.0, gazebo3x6 = 2.0, gazebo3x6b = 2.0, table = 0.9, chair = 0.9, tree = 0.8,
  cushion = 0.8, ambulance = 1.6, extinguisher = 0.3, laptop = false, specTape = 1.5, specGrid = 1.5, specGridA = 1.5, specGridB = 1.5, specTapeBigA = 1.5, specTapeBigB = 1.5, specTapeBigCenter = 1.5, specTarpAngle = 1.5, meshBarricade = 1.5, specTarp = 2.0, specTarp2 = 2.0, specTarp3 = 2.0 }
local function clearOf(kind)
  local c = M.CLEAR_M[kind]
  if c == false then return nil end
  if c then return c end
  if kind:find('^fence') then return 1.0 end
  return M.SIGN_SIDE_M
end
M.pushed = 0
M.rejected = 0
-- Si (lat, lon) cae en una calzada (o a menos de su margen de la línea de borde de cualquier carretera cargada), se
-- lleva hacia fuera; si al sacarlo de una cae en otra (cruces), se repite; si no hay sitio, nil: no se pone.
-- M._seen: había carreteras cargadas alrededor (la comprobación vale).
local function offRoad(kind, lat, lon)
  local c = clearOf(kind)
  if not c or M.dry or not lat then return lat, lon end
  local a = api()
  local ok, la, lo = pcall(function()
    local x, y, z = props.ground(lat, lon)
    if not x then return lat, lon end
    local ox, oy = x, y
    for _ = 1, 6 do
      local segs = props.roadsAt(x, y)
      if not segs then return lat, lon end
      if #segs > 0 then M._seen = true end
      local worst, wx, wy, wneed, wd = 0, nil, nil, nil, nil
      for _, sg in ipairs(segs) do
        local sx, sy = sg.bx - sg.ax, sg.by - sg.ay
        local L2 = sx * sx + sy * sy
        local u = L2 > 0.01 and math.max(0, math.min(1, ((x - sg.ax) * sx + (y - sg.ay) * sy) / L2)) or 0
        local cx, cy = sg.ax + sx * u, sg.ay + sy * u
        local need = sg.ra + (sg.rb - sg.ra) * u + c
        local d = math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
        if need - d > worst + 0.05 then
          worst, wx, wy, wneed, wd = need - d, cx, cy, need, d
          if d < 0.05 then
            -- justo en el eje: hacia la derecha del tramo
            local L = math.sqrt(L2)
            if L > 0.01 then wx, wy, wd = cx - sy / L * 0.05, cy + sx / L * 0.05, 0.05 end
          end
        end
      end
      if not wx then
        if x == ox and y == oy then return lat, lon end
        M.pushed = M.pushed + 1
        return a.toGeo(x, y, z)
      end
      local ex, ey = x - wx, y - wy
      if wd < 0.05 then ex, ey = ex / math.max(wd, 0.01), ey / math.max(wd, 0.01) wd = 1 end
      local k = (wneed + 0.1) / wd
      x, y = wx + ex * k, wy + ey * k
    end
    return false
  end)
  if not ok then return lat, lon end
  if la == false then M.rejected = M.rejected + 1 return nil end
  return la, lo
end
M.offRoad = offRoad

-- Repaso continuo (norma del usuario: "en todo momento"): lo colocado antes de que el juego cargara la carretera de
-- ese sitio se comprueba otra vez cuando el jugador se acerca, y si cae en una calzada se saca fuera. Lo que ya se
-- comprobó con la carretera cargada no se vuelve a mirar.
M.RECHECK_M = 600
M.NEAR_FREEZE_M = 130
-- (2-dic) lo que va DENTRO de la carpa de un control y se ata a ella (las vallas de los lados no: se repasan solas)
M.TENT_KIT = { table = true, chair = true, extinguisher = true }
-- (2-dic, el usuario: «no quiero ver objetos volando») lo que está cerca del jugador pero FUERA de la vista de la cámara
-- (detrás o a un lado, con 15° de margen sobre el campo de visión) sí se puede corregir: nadie lo ve moverse. Así una
-- tablilla o un portátil que quedó en la calzada porque BeamNG.Earth trajo la carretera tarde no se queda ahí. MARK:fix-unseen
M.VIEW_MARGIN_DEG = 15
function M.unseen(it)
  local ok, r = pcall(function()
    local q = it.obj and it.obj:getPosition()
    if not q then return false end
    local c, f = core_camera.getPosition(), core_camera.getForward()
    local v = vec3(q.x - c.x, q.y - c.y, q.z - c.z)
    local L = v:length()
    if L < 2 then return false end
    local vf = math.rad(core_camera.getFovDeg() or 70)
    local w, h = 16, 9
    pcall(function() local cv = scenetree.findObject('Canvas') w, h = cv:getWindowClientSizeXY() end)
    local half = math.atan(math.tan(vf / 2) * (w or 16) / math.max(1, h or 9)) + math.rad(M.VIEW_MARGIN_DEG)
    return v:dot(f) / L < math.cos(math.min(half, math.pi * 0.9))
  end)
  return ok and r == true
end
-- durante la pantalla de carga sí se recoloca todo (no se ve)
function M.loading()
  -- la auditoría mide con el coche ya junto a la meta: el repaso que al conducir se hace al acercarse se hace ahí
  if M.forceGuard then return true end
  local ok, r = pcall(function() return require('earthRaid/loader').active() end)
  return ok and r == true
end
M.SKIP_RECHECK = { line = true, cone = true, coneS = true, tapeY = true, lamp = true, tape = true, tape6 = true, tape10 = true, sndCrowd = true, sndCheer = true,
  sndGenerator = true }
function M.recheck(plat, plon)
  if M.dry or not plat then return 0 end
  -- el grafo cambió (carreteras nuevas): todo se vuelve a comprobar
  local ix = props.roadIndex()
  if ix and ix.version ~= M._roadVersion then
    M._roadVersion = ix.version
    -- (26-nov, auditoría) también el visto bueno del guardián del borde: con calles nuevas, se vuelve a mirar
    for _, it in ipairs(props.all()) do it.roadOk = nil it.checks = nil it.edgeOk = nil end
  end
  local k = math.cos(math.rad(plat))
  local moved, hidden = 0, 0
  for _, it in ipairs(props.all()) do
    -- (20-nov: lo de un corte —pacas, barreras— va en la calzada a propósito; al cambiar el grafo se borraba su roadOk y
    -- acababan apartadas a los lados, dejando el paso abierto)
    if not it.roadOk and not it.closure and not it.parent and not it.userFixed and not M.SKIP_RECHECK[it.kind] and it.lat and not it.hidden then
      local ex, ny = (it.lon - plon) * 111195 * k, (it.lat - plat) * 111195
      -- NORMA (22-nov, el usuario: "hay objetos que se mueven mientras me acerco"): nada se recoloca a la vista; lo que
      -- está a menos de NEAR_FREEZE_M del jugador se queda como está
      local d2 = ex * ex + ny * ny
      if d2 < M.RECHECK_M * M.RECHECK_M and (d2 > M.NEAR_FREEZE_M * M.NEAR_FREEZE_M or M.loading() or M.unseen(it)) then
        M._seen = false
        local la, lo = offRoad(it.kind, it.lat, it.lon)
        it.checks = (it.checks or 0) + 1
        if M._seen or it.checks >= 4 then it.roadOk = true end
        if not la then
          -- no cabe fuera de la calzada: se quita
          props.hide(it) hidden = hidden + 1
        elseif la ~= it.lat or lo ~= it.lon then
          props.move(it, la, lo) moved = moved + 1
        end
      end
    end
  end
  -- Última comprobación (21-nov, auditoría): con el grafo ya cargado, lo que haya quedado pisando una calzada medido como
  -- el juego (findClosestRoad: eje y radio del nodo) se aparta; las piezas de una fila (vallas, barreras, pacas) se
  -- quitan, porque desplazadas quedarían encima de sus vecinas. Una vez por objeto y solo cerca. MARK:edge-guard-v1
  local okG, g1, g2 = pcall(M.edgeGuard, plat, plon)
  if okG then moved, hidden = moved + (g1 or 0), hidden + (g2 or 0) end
  if moved + hidden > 0 then log('I', TAG, ('recheck: %d objects moved off the road, %d removed'):format(moved, hidden)) end
  return moved
end
M.EDGE_GUARD_M = 350
M.EDGE_MARGIN_M = 0.45
-- (22-nov, el usuario: «las señales de salida están pegadas a las vallas, deberían estar al borde de la calzada»: el guardián
-- las empujaba de r+0,4 a r+1,05 m.) Los carteles de línea (salida, meta, fin de zona, aviso de meta) se colocan a r+0,4 y
-- ahí se quedan: solo se mueven si de verdad pisan la calzada (r+0,25).
M.EDGE_SIGN = { start = true, finish = true, endArea = true, finishEntry = true, stop = true }   -- (28-nov) STOP también, estándar del usuario. MARK:sign-edge-std
M.EDGE_SIGN_MARGIN_M, M.EDGE_SIGN_TARGET_M = 0.25, 0.4
-- (29-nov, auditoría) también el aviso amarillo del TC (norma del 28-nov: todos los carteles de línea); y desde 0,7 m, para
-- que ninguno quede a más de 1 m midiendo el borde con otro tramo del grafo. MARK:sign-edge-std
M.BOARD_PULL = { start = true, finish = true, stop = true, tc = true, endArea = true, finishEntry = true, tcEntry = true }
M.WARN_FAR_HIDE = { tcEntry = true, finishEntry = true }   -- avisos que se quitan si quedan lejos de toda carretera
M.BOARD_PULL_MIN_M, M.BOARD_PULL_MAX_M = 0.7, 8.0   -- (28-nov) a más de 1 m del borde se acercan (antes 2); 29-nov: 0,7
-- el puesto de un control o de un médico se coloca con su propia lógica (carpa libre, calle cortada): no se toca
M.POST_KINDS = { gazebo3x3 = true, gazebo3x6 = true, gazebo3x6b = true, table = true, chair = true,
  laptop = true, extinguisher = true, ambulance = true, rallyCar = true, tc = true }
-- (29-nov, auditoría) el aviso amarillo del TC (tcEntry) ya no: va suelto 25 m antes y es un cartel de línea (norma 28-nov)
M.ROW_KINDS = { plasticBarrier = true, plasticBarrierW = true, hayBale = true, hayBale2 = true,
  fenceNgrc = true, fenceBlastr = true, fenceRotopad = true, fenceApm = true, fenceApmSpecial = true }
function M.edgeGuard(plat, plon)
  local a = api()
  if not (a and map and map.findClosestRoad) then return 0, 0 end
  local m = map.getMap()
  local k = math.cos(math.rad(plat))
  local moved, hidden = 0, 0
  for _, it in ipairs(props.all()) do
    if it.obj and it.lat and not it.edgeOk and not it.hidden and not it.closure and not it.line and not it.park and not it.parent and not it.userFixed
      and not (it.opts and it.opts.force) and not M.POST_KINDS[it.kind]
      and not M.SKIP_RECHECK[it.kind] and not M.SOUND_KINDS[it.kind] then
      local ex, ny = (it.lon - plon) * 111195 * k, (it.lat - plat) * 111195
      local d2 = ex * ex + ny * ny
      if d2 < M.EDGE_GUARD_M * M.EDGE_GUARD_M and (d2 > M.NEAR_FREEZE_M * M.NEAR_FREEZE_M or M.loading() or M.unseen(it)) then
        local okP, q = pcall(function() return it.obj:getPosition() end)
        if okP and q then
          local n1, n2, dd = map.findClosestRoad(q)
          if n1 and n2 and m.nodes[n1] and m.nodes[n2] then
            -- (se da por bueno solo de cerca, con el grafo de allí ya entero; de lejos se vuelve a mirar)
            if d2 < 300 * 300 then it.edgeOk = true end
            local p1, p2 = m.nodes[n1].pos, m.nodes[n2].pos
            local sx, sy = p2.x - p1.x, p2.y - p1.y
            local L2 = sx * sx + sy * sy
            local u = L2 > 0.01 and math.max(0, math.min(1, ((q.x - p1.x) * sx + (q.y - p1.y) * sy) / L2)) or 0
            local cx, cy = p1.x + sx * u, p1.y + sy * u
            local r1, r2 = m.nodes[n1].radius or 3, m.nodes[n2].radius or 3
            -- (junto a un cruce el radio no baja en línea recta: el del nodo más cercano manda si es mayor)
            local r = math.max(r1 + (r2 - r1) * u, u < 0.5 and r1 or r2)
            local d = math.sqrt((q.x - cx) ^ 2 + (q.y - cy) ^ 2)
            local margin = M.EDGE_SIGN[it.kind] and M.EDGE_SIGN_MARGIN_M or M.EDGE_MARGIN_M
            -- (27-nov, el usuario: «acerca los carteles que están a 4-5 m del borde al límite de la calzada») un cartel de
            -- línea colocado desde un eje del tramo desviado del de la carretera queda lejos del borde: se acerca a r+0,4
            -- (solo entre BOARD_PULL_MIN y BOARD_PULL_MAX m por fuera: más lejos puede ser otra carretera)
            if M.BOARD_PULL[it.kind] and d > r + M.BOARD_PULL_MIN_M and d < r + M.BOARD_PULL_MAX_M then
              local f = (r + M.EDGE_SIGN_TARGET_M) / d
              local nx, ny2 = cx + (q.x - cx) * f, cy + (q.y - cy) * f
              local la, lo = a.toGeo(nx, ny2, q.z)
              if la then
                local la0, lo0 = a.toGeo(q.x, q.y, q.z)
                props.move(it, it.lat + (la - la0), it.lon + (lo - lo0))
                it.roadOk, it.checks = nil, nil   -- (29-nov) MARK:edge-guard-recheck: que offRoad mire el sitio nuevo (cruces)
                moved = moved + 1
              end
            elseif M.WARN_FAR_HIDE[it.kind] and d >= r + M.BOARD_PULL_MAX_M and d2 < 300 * 300
              -- (10-dic) sobre el hielo o el camino generado no hay carretera del grafo: ahí el aviso es bueno. MARK:warn-far-generated
              and not (function()
                local ice = package.loaded['earthRaid/ice']
                local pg = package.loaded['earthRaid/pathgen']
                return (ice and ice.onRoute and ice.topAt and ice.topAt(q.x, q.y) ~= nil)
                  or (pg and pg.hasCell and pg.hasCell(q.x, q.y))
              end)() then
              -- (7-dic, auditoría de Finlandia SS19 y Monte-Carlo SS6) un aviso puesto sobre el eje del archivo donde este
              -- se aparta de la carretera queda a 20 m, en el campo: mejor sin aviso que un cartel perdido. MARK:warn-far-hide
              props.hide(it) hidden = hidden + 1
              log('I', 'earthRaid', ('edgeGuard: %s at %.0f m from the road, hidden'):format(it.kind, d - r))
            elseif d < r + margin then
              local row = M.ROW_KINDS[it.kind] or tostring(it.kind):find('^fence')
              if row or d < 0.3 then
                props.hide(it) hidden = hidden + 1
              else
                local f = (r + (M.EDGE_SIGN[it.kind] and M.EDGE_SIGN_TARGET_M or (M.EDGE_MARGIN_M + 0.6))) / d
                local nx, ny2 = cx + (q.x - cx) * f, cy + (q.y - cy) * f
                local la, lo = a.toGeo(nx, ny2, q.z)
                -- (el punto guardado es el del objeto: se desplaza lo mismo que su posición real)
                if la then
                  local la0, lo0 = a.toGeo(q.x, q.y, q.z)
                  props.move(it, it.lat + (la - la0), it.lon + (lo - lo0))
                  it.roadOk, it.checks = nil, nil   -- (29-nov) MARK:edge-guard-recheck: que offRoad mire el sitio nuevo (cruces)
                  moved = moved + 1
                end
              end
            end
          end
        end
      end
    end
  end
  return moved, hidden
end

-- de noche (19:30-7:30 en el reloj del juego): las luces de las carpas solo entonces
function M.night()
  local ok, tod = pcall(function() return core_environment.getTimeOfDay() end)
  if not ok or type(tod) ~= 'table' or not tod.time then return false end
  local h = ((tod.time + 0.5) % 1) * 24
  return h >= 19.5 or h < 7.5
end
M.SOUND_KINDS = { sndCrowd = true, sndCheer = true, sndGenerator = true }

-- Nada grande encima de otra cosa grande (19-nov, norma del usuario: "bien posicionados y con una separación
-- realista"): vallas, carpas y ambulancias guardan una distancia mínima entre sus centros, vengan de la fila que vengan
M.GROUP = { gazebo3x3 = 'tent', gazebo3x6 = 'tent', gazebo3x6b = 'tent', ambulance = 'van', plasticBarrier = 'barrier',
  plasticBarrierW = 'barrier' }
M.MIN_GAP_M = { ['fence|fence'] = 2.45, ['tent|tent'] = 3.3, ['fence|tent'] = 2.2, ['fence|van'] = 3.0, ['tent|van'] = 3.6,
  ['van|van'] = 4.5, ['barrier|barrier'] = 1.1 }
local function groupOf(kind)
  if M.GROUP[kind] then return M.GROUP[kind] end
  if tostring(kind):find('^fence') then return 'fence' end
  return nil
end
function M.tooClose(kind, lat, lon)
  local g = groupOf(kind)
  if not g or M.dry or not lat then return false end
  local k = math.cos(math.rad(lat)) * 111195
  for _, it in ipairs(props.all()) do
    if it.lat and not it.dead and not it.hidden and not it.line then
      local g2 = groupOf(it.kind)
      if g2 then
        local min = M.MIN_GAP_M[g .. '|' .. g2] or M.MIN_GAP_M[g2 .. '|' .. g]
        if min then
          local ex, ny = (it.lon - lon) * k, (it.lat - lat) * 111195
          if ex * ex + ny * ny < min * min then return true end
        end
      end
    end
  end
  return false
end

local function place(kind, t, along, right, yaw, fwd, opts)
  -- sonido de ambiente: solo si el jugador lo activa (por defecto no; el audio se entrecortaba en los tirones)
  -- (22-nov, el usuario: «me he cansado del ruido blanco en la salida») sin sonidos de ambiente propios, nunca
  if M.SOUND_KINDS[kind] then return nil end
  if kind == 'lamp' and not M.dry and not M.night() then return nil end
  local force = opts and opts.force
  if right and math.abs(right) > 0.5 and (M.AVOID[kind] or M.PULL_IN[kind]) and not force then
    local from = opts and opts.from or 0
    local hit = freeTo(t, along, right, fwd, from)
    -- piezas de una fila (vallas, lonas, mallas): si en su sitio hay un árbol o un muro, hueco. Antes se buscaba sitio
    -- unos metros antes o después y caía ENCIMA de sus vecinas (19-nov, Villaviciosa: vallas amontonadas) MARK:rows-v1
    if hit and M.AVOID[kind] and opts and (opts.row or opts.noPush) then M.skipped = M.skipped + 1 return nil end
    if hit and M.AVOID[kind] then
      -- en sitios estrechos (pueblos: casas, muros) se busca hueco unos metros antes o después, y si no, al otro lado,
      -- antes de renunciar (17-nov: las salidas junto a zonas urbanas se quedaban sin carpas ni equipo)
      local moved = false
      for _, sh in ipairs((opts and opts.gate) and {} or M.SHIFT_TRY) do
        if not freeTo(t, along + sh, right, fwd, from) then along, hit, moved = along + sh, nil, true break end
      end
      -- (6-dic, TSN «Sector 5»: un poste de la luz en el sitio del START izquierdo y el cartel acababa 5 m atrás y al
      -- lado DERECHO, los dos START al mismo lado) los carteles de una línea (salida, meta) no cambian de lado ni se van
      -- a lo largo: se arriman a la calzada hasta librar el obstáculo, cada uno en su lado. MARK:gate-keeps-side
      if not moved and opts and opts.gate then
        local sign = right > 0 and 1 or -1
        local r = math.max((opts and opts.minRight) or 0.6, math.abs(from) + hit - 0.6)
        right, hit, moved = sign * math.min(math.abs(right), r), nil, true
      end
      if not moved and not (opts and opts.keepSide) then
        for _, sh in ipairs({ 0, 5, -5, 10, -10 }) do
          if not freeTo(t, along + sh, -right, fwd, from and -from) then
            -- al otro lado, un cartel de frente a la calzada gira 180; el semáforo/reloj (de cara a quien llega por el eje)
            -- se refleja (19-nov: en la meta de Córdoba quedaba de espaldas al coche)
            along, right, yaw, hit, moved = along + sh, -right, (kind == 'tree') and -(yaw or 0) or ((yaw or 0) + 180), nil, true
            break
          end
        end
      end
      if moved then M.shifted = (M.shifted or 0) + 1 end
    end
    if hit then
      if M.AVOID[kind] then M.skipped = M.skipped + 1 return nil end
      -- un cartel, más cerca de la carretera (nunca dentro de ella)
      local sign = right > 0 and 1 or -1
      local minR = (opts and opts.minRight) or 0.6   -- offRoad lo devuelve fuera de la calzada si hace falta
      local r = math.max(minR, math.abs(from) + hit - 0.6)
      right = sign * math.min(math.abs(right), r)
    end
  end
  local lat, lon, dx, dy = at(t, along, right, fwd)
  -- opts.chord (vallas en fila): la pieza se orienta según la fila (la cuerda entre sus vecinas a 1,3 m), no según el eje de
  -- la carretera: en curvas y cruces el eje no es la dirección de la fila (21-nov: vallas de la salida mal orientadas)
  if lat and opts and opts.chord then
    local l1, o1 = at(t, along, right, (fwd or 0) - 1.3)
    local l2, o2 = at(t, along, right, (fwd or 0) + 1.3)
    if l1 and l2 then
      local kk = math.cos(math.rad(lat)) * 111195
      local ex, ny = (o2 - o1) * kk, (l2 - l1) * 111195
      local L = math.sqrt(ex * ex + ny * ny)
      if L > 0.5 then dx, dy = ex / L, ny / L end
    end
  end
  M._seen = false
  local lat0, lon0 = lat, lon
  -- force: se pone donde se pide (el puesto de un control, que siempre tiene que estar: tcPost)
  if not force then lat, lon = offRoad(kind, lat, lon) end
  local seen = M._seen or force
  if not lat then return nil end
  -- piezas de un perímetro (mallas, barreras en fila): si no caben donde toca, no se ponen desplazadas (18-nov, Salas:
  -- junto a un cruce las mallas se iban monte abajo)
  if opts and opts.noPush and lat0 and math.abs(lat - lat0) * 111195 + math.abs(lon - lon0) * 111195 * math.cos(math.rad(lat)) > 0.7 then
    return nil
  end
  if M.dry then
    M.counts[kind] = (M.counts[kind] or 0) + 1
    return { kind = kind, lat = lat, lon = lon }
  end
  if not force and M.tooClose(kind, lat, lon) then M.skipped = M.skipped + 1 return nil end
  local it = props.add(kind, lat, lon, dx, dy, yaw, opts)
  if it and seen then it.roadOk = true end
  -- (2-dic) lo que fijó el usuario no lo mueven ni lo esconden el repaso ni el guardián del borde. MARK:user-fixed
  if it and opts and opts.userFixed then it.userFixed = true it.roadOk, it.edgeOk = true, true end
  return it
end

-- ---- montaje por delante del coche: lo de más allá de la salida se coloca al acercarse (BeamNG.Earth carga carreteras
-- y terreno alrededor del jugador: así la anchura de la calzada, los edificios y la carretera tras la meta son reales)
local jobs = {}
M.JOB_RADIUS_M = 800       -- (12-dic: 450 → 800, con trabajos en cada fotograma; si el grafo aún no llega, el trabajo espera)       -- se monta cuando el jugador está a menos de esto (el grafo de carreteras ya está cargado)
-- t: el tramo (para saber dónde cae el trabajo); atM: metros del tramo (negativo: antes de la salida)
function M.later(atM, fn, t, delayS)
  t = t or M._t
  local decor = (M.decorPhase or M.runningDecor) and true or nil
  -- caché de montaje: con la caché válida, la decoración ya está encolada entera (MARK:dress-cache)
  if decor and M.useCache then M.cacheSkipped = (M.cacheSkipped or 0) + 1 return end
  if decor then M.decorQueued = (M.decorQueued or 0) + 1 end
  local j = { at = atM, fn = fn, notBefore = delayS and (os.clockhp() + delayS) or nil, decor = decor }
  if t then
    local d = math.max(0, math.min(t.total, atM))
    local x, y = geo.at(t, d)
    j.lat, j.lon = geo.toGeo(t, x, y)
  end
  jobs[#jobs + 1] = j
end
function M.resetJobs() jobs = {} end
function M.pendingJobs() return #jobs end
-- runJobs(upTo): por metros del tramo (simulación); runJobsNear(lat, lon): por distancia al jugador
-- maxJobs: como mucho tantos trabajos por llamada (uno: el montaje se reparte en varios fotogramas)
-- (8-dic, el usuario: «colocación eficiente y organizada, no colocar a lo loco e ir borrando») cada trabajo del montaje
-- se hace una sola vez y ya en su sitio: solo cuando el grafo de carreteras de BeamNG.Earth está estable (sin cambios
-- GRAPH_STABLE_S) y tiene carretera junto al punto. Antes se montaba con el grafo a medio cargar (Montecarlo SS15, la
-- horquilla del km 1,1: los objetos por el trazado de rally-maps, en el monte) y luego había que moverlos o quitarlos.
-- MARK:jobs-graph-ready
M.GRAPH_STABLE_S, M.JOB_ROAD_M = 1, 30
-- por trabajo (el grafo de Earth cambia sin parar mientras se conduce): la carretera más cercana a su punto tiene que
-- ser la misma en dos miradas separadas GRAPH_STABLE_S
local function roadAt(j)
  if not j.lat then return true end
  local a = api()
  if not a then return false end
  local x, y = a.toGame(j.lat, j.lon, 0)   -- (no `a and a.toGame(...)`: se queda solo con x)
  if not (x and y) then return false end
  local z = core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0
  local n1, n2, d = map.findClosestRoad(vec3(x, y, z))
  if not (n1 and d and d < M.JOB_ROAD_M) then
    -- (10-dic, Shakedown de Umeå: la meta cae en el lago helado, sin carretera del grafo a 30 m: su trabajo no se hacía
    -- nunca y no había meta ni vallas) donde el tramo va por un camino generado o por el hielo, vale eso. MARK:jobs-on-generated
    local okG, gen = pcall(function()
      local ice = package.loaded['earthRaid/ice']
      if ice and ice.topAt and ice.topAt(x, y) then return true end
      local pg = package.loaded['earthRaid/pathgen']
      return pg and pg.centerAt and j.at and M._t and pg.centerAt(M._t, math.max(0, math.min(M._t.total, j.at))) ~= nil
    end)
    if okG and gen then
      local now = os.clockhp()
      if not j.seen or j.seen.key ~= 'gen' then j.seen = { key = 'gen', d = 0, t = now } return false end
      return now - j.seen.t >= M.GRAPH_STABLE_S
    end
    j.seen = nil
    return false
  end
  local key = tostring(n1) .. '|' .. tostring(n2)
  local now = os.clockhp()
  if not j.seen or j.seen.key ~= key or math.abs(j.seen.d - d) > 0.5 then j.seen = { key = key, d = d, t = now } return false end
  return now - j.seen.t >= M.GRAPH_STABLE_S
end
-- (8-dic, el usuario conduciendo SS15: «los objetos se colocan después de yo pasar; en el cruce hay pocos y donde estoy
-- parado demasiados que salieron después») lo que el coche ya ha dejado atrás no se monta (se descarta), y entre lo que
-- está cerca y listo se monta primero lo más próximo por delante. MARK:jobs-ahead-first
M.JOB_BEHIND_M = 40
M.JOB_BUDGET_MS, M.JOB_ROAD_CACHE_S = 3, 1.0
function M.runJobsNear(lat, lon, maxJobs, along)
  if editor and editor.isEditorActive and editor.isEditorActive() then return 0 end   -- MARK:editor-freeze
  local k = math.cos(math.rad(lat))
  local n = 0
  -- MARK:perim-ms: los perímetros a medias siguen aquí, uno cada 0,15 s
  if M._perimT and M.perimPending and next(M.perimPending) and os.clock() - (M._perimLast or 0) > 0.15 then
    M._perimLast = os.clock()
    pcall(M.perimRetry, M._perimT)
  end
  -- fuera lo ya pasado (solo trabajos del tramo: 0..total)
  if along then
    local i = 1
    while jobs[i] do
      local j = jobs[i]
      if j.at and j.at >= 0 and j.at < along - M.JOB_BEHIND_M and not j.keep then
        table.remove(jobs, i)
        M.jobsDropped = (M.jobsDropped or 0) + 1
        if j.decor then M.decorDropped = (M.decorDropped or 0) + 1 end
      else
        i = i + 1
      end
    end
  end
  -- (12-dic, pasada de rendimiento del TSN SS5: 10 de 18 tirones en runJobsNear) presupuesto de tiempo: tras el
  -- primer trabajo, no se empieza otro si ya van JOB_BUDGET_MS en este fotograma; y la comprobación de carretera de cada
  -- trabajo (una consulta al grafo) se recuerda JOB_ROAD_CACHE_S en vez de repetirse en cada vuelta. MARK:jobs-budget
  local t0 = os.clockhp()
  while not maxJobs or n < maxJobs do
    if n > 0 and (os.clockhp() - t0) * 1000 > M.JOB_BUDGET_MS then break end
    local best, bestI = nil, nil
    local now = os.clockhp()
    for i, j in ipairs(jobs) do
      local near = not j.lat or ((j.lon - lon) * 111195 * k) ^ 2 + ((j.lat - lat) * 111195) ^ 2 < M.JOB_RADIUS_M ^ 2
      if near and j.notBefore and now < j.notBefore then near = false end
      if near then
        if not j.roadAt or now - j.roadAt > M.JOB_ROAD_CACHE_S then j.roadAt, j.roadOk = now, roadAt(j) end
        if not j.roadOk then near = false end
      end
      if near then
        local key = (along and j.at) and math.abs(j.at - along) or 0
        if not best or key < best then best, bestI = key, i end
      end
    end
    if not bestI then break end
    local j = table.remove(jobs, bestI)
    M.runningDecor, props.tagJob = j.decor, j.decor
    local ok, err = pcall(j.fn)
    M.runningDecor, props.tagJob = nil, nil
    if not ok then log('W', TAG, 'dressing job: ' .. tostring(err)) end
    n = n + 1
  end
  return n
end
-- El box del parque de asistencia (al empezar el rally desde la primera ronda): una carpa 3x6 junto a la carretera más
-- cercana a (lat, lon), fuera de la calzada, con cajas de herramientas, banco, neumáticos, taburete y luz; el coche
-- aparca debajo. Devuelve el sitio del coche { lat, lon, faceLat, faceLon } o nil (sin carretera cargada).
M.BOX_ROAD_M = 40            -- la asistencia más lejos que esto del asfalto: el box se monta en la propia asistencia
function M.serviceBox(lat, lon, towardLat, towardLon)
  local a = api()
  local x, y = a.toGame(lat, lon, 0)
  if not x then return nil end
  local z = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0
  -- junto a la carretera si pasa cerca de la asistencia; si no (un aparcamiento, un recinto), en el mismo punto
  local n1, n2, d, px, py = props.nearestRoad(x, y, z, 150)
  local m = map.getMap()
  local hx, hy, cx, cy, rx, ry
  if n1 and d and d < M.BOX_ROAD_M then
    local A, B = m.nodes[n1].pos, m.nodes[n2].pos
    local sx, sy = B.x - A.x, B.y - A.y
    local L = math.sqrt(sx * sx + sy * sy)
    if L < 0.5 then return nil end
    hx, hy = sx / L, sy / L
    if towardLat then
      local tx, ty = a.toGame(towardLat, towardLon, 0)
      if tx and ((tx - x) * hx + (ty - y) * hy) < 0 then hx, hy = -hx, -hy end
    end
    rx, ry = hy, -hx
    -- a la derecha de la carretera, la carpa con su borde a 1,5 m del asfalto
    local r = (m.nodes[n1].radius or 3) + 0.6 + 1.5 + 1.5
    cx, cy = px + rx * r, py + ry * r
  else
    -- mirando a la carretera más cercana (por donde se sale), o hacia el primer tramo
    local fx, fy
    if px then fx, fy = px, py elseif towardLat then fx, fy = a.toGame(towardLat, towardLon, 0) end
    local vx, vy = (fx or x + 1) - x, (fy or y) - y
    local L = math.sqrt(vx * vx + vy * vy)
    if L < 0.5 then vx, vy, L = 1, 0, 1 end
    hx, hy = vx / L, vy / L
    rx, ry = hy, -hx
    cx, cy = x, y
  end
  local function put(kind, fwd, side, yaw, opts)
    local la, lo = a.toGeo(cx + hx * fwd + rx * side, cy + hy * fwd + ry * side, z)
    return props.add(kind, la, lo, hx, hy, yaw or 0, opts)
  end
  put('gazebo3x6d', 0, 0, 180)
  put('lamp', 0, 0, 0, { dz = 2.6 })
  put('bigToolbox', -1.6, 2.1, -90)
  put('bigToolbox2', 0.2, 2.1, -90)
  put('smallToolbox', 1.6, 2.0, -90)
  put('workbench', 3.9, 1.0, 180)
  put('stool', 3.4, -0.4, 0)
  put('tireRack', -3.9, 1.2, 0)
  local la, lo = a.toGeo(cx, cy, z)
  local fla, flo = a.toGeo(cx + hx * 10, cy + hy * 10, z)
  return { lat = la, lon = lo, faceLat = fla, faceLon = flo }
end

function M.pendingJobsNear(lat, lon)
  local k = math.cos(math.rad(lat))
  local n = 0
  for _, j in ipairs(jobs) do
    if not j.lat or ((j.lon - lon) * 111195 * k) ^ 2 + ((j.lat - lat) * 111195) ^ 2 < M.JOB_RADIUS_M ^ 2 then n = n + 1 end
  end
  return n
end
function M.runJobs(upTo)
  local i, n = 1, 0
  while jobs[i] do
    if jobs[i].at <= upTo then
      local j = table.remove(jobs, i)
      M.runningDecor, props.tagJob = j.decor, j.decor
      local ok, err = pcall(j.fn)
      M.runningDecor, props.tagJob = nil, nil
      if not ok then log('W', TAG, 'dressing job: ' .. tostring(err)) end
      n = n + 1
    else
      i = i + 1
    end
  end
  return n
end
local function hwAt(t, along) return halfWidth(at(t, along, 0, 0)) end
M.hwAt = hwAt

-- un par de carteles enfrentados, a ambos lados
local function pair(kind, t, along, hw, fwd)
  place(kind, t, along, hw + M.SIDE_PAD_M, M.SIGN_YAW, fwd)
  place(kind, t, along, -(hw + M.SIDE_PAD_M), M.SIGN_YAW, fwd)
end

-- sensores de cronometraje a ambos lados con el láser cruzando la carretera
local function sensors(t, along, hw, fwd)
  place('sensor', t, along, hw + M.SENSOR_SIDE_M, 90, fwd)
  place('sensor', t, along, -(hw + M.SENSOR_SIDE_M), -90, fwd)
end

-- los carteles de una línea de los dos sentidos, a ambos lados: `mine` mira a quien llega en nuestro sentido (antes
-- de la línea), `other` a quien llega al revés (pasada la línea, girado 180 y un poco más afuera)
local function lineSigns(t, along, hw, fwd, mine, other)
  local f = fwd or 0
  for _, sg in ipairs({ 1, -1 }) do
    place(mine, t, along, sg * (hw + M.SIGN_SIDE_M), M.SIGN_YAW, f - M.PAIR_FWD_M)
    if other then place(other, t, along, sg * (hw + M.SIGN_SIDE_M + M.PAIR_OUT_M), M.SIGN_YAW + 180, f + M.PAIR_FWD_M) end
  end
end

-- una línea pintada con spray en el suelo, de borde a borde de la calzada
M.PAINT = { start = 'spraypaint_mark_green', finish = 'spraypaint_mark', stop = 'spraypaint_mark_orange',
  tc = 'spraypaint_mark_orange' }
local function paintLine(t, along, hw, fwd, what)
  if M.dry then M.counts['line_' .. what] = (M.counts['line_' .. what] or 0) + 1 return nil end
  local la1, lo1 = at(t, along, -(hw - 0.2), fwd)
  local la2, lo2 = at(t, along, hw - 0.2, fwd)
  return props.addLine(la1, lo1, la2, lo2, M.PAINT[what] or 'spraypaint_mark', 0.3)
end

-- Fila de vallas publicitarias a `side` m del eje, de f0 a f1 metros (respecto a `along`). Cada valla mide 2,5 m: van
-- una detrás de otra a FENCE_PITCH_M medidos SOBRE EL TERRENO, no sobre el eje de la carretera (19-nov: por el
-- interior de una curva, 2,6 m de eje son 1,7 m de arcén y se montaban unas sobre otras). Donde no cabe una (un
-- árbol, un muro, una calle que sale), queda el hueco, como en una fila de verdad.
M.FENCE_PITCH_M = 2.75
M.FENCE_KINDS = { 'fenceNgrc', 'fenceBlastr', 'fenceRotopad', 'fenceApm', 'fenceApmSpecial' }
local function fenceRow(t, along, side, f0, f1)
  local step = f1 >= f0 and 0.25 or -0.25
  local yaw = side < 0 and 180 or 0          -- la publicidad mira a la carretera: a la izquierda, girada
  local lx, ly, k, n = nil, nil, nil, 0
  for f = f0, f1, step do
    local la, lo = at(t, along, side, f)
    if la then
      k = k or math.cos(math.rad(la)) * 111195
      local x, y = lo * k, la * 111195
      if not lx or (x - lx) ^ 2 + (y - ly) ^ 2 >= M.FENCE_PITCH_M ^ 2 then
        lx, ly = x, y
        -- (7-dic, auditoría de Finlandia SS4: vallas cruzando la boca de una calle en la meta) una pieza que pisaría
        -- calzada se omite y queda el hueco, como en la fila por el borde real. MARK:fence-row-road-gap
        local onRoad = false
        local a = api()
        if a and a.toGame and M.onRoadG then
          local okG, gx, gy = pcall(a.toGame, la, lo, 0)
          if okG and gx then onRoad = M.onRoadG(gx, gy, 0.3) == true end
        end
        if not onRoad then
          place(M.FENCE_KINDS[n % #M.FENCE_KINDS + 1], t, along, side, yaw, f, { row = true, noPush = true, chord = true })
          n = n + 1
        end
      end
    end
  end
  return n
end

-- lonas de público (4 m, largas en -Y desde su origen) detrás de una fila de vallas
local function tarpLine(t, along, side, n, fwd)
  local kinds = { 'specTarp', 'specTarp2', 'specTarp3' }
  local from = side > 0 and side - 2.5 or side + 2.5
  for i = 0, n - 1 do place(kinds[i % 3 + 1], t, along, side, 0, (fwd or 0) - i * 4, { noCollision = true, from = from, noPush = true }) end
end

-- Conos en la calzada: solo en el eje y solo si es de doble sentido (dividen los dos carriles)
local function centreCones(t, along, fwd, from, to, step)
  local la, lo = at(t, along, 0, fwd)
  if not twoWay(la, lo) then return end
  for k = from, to, step do place('coneS', t, along, 0, 0, fwd + k) end
end

-- Puesto de control: carpa 3x3 fuera de la calzada (su borde a 1 m del asfalto); debajo, la mesa del lado de la
-- carretera, el comisario detrás mirando a la carretera y el reloj de fichar junto a la mesa. En doble sentido, otro
-- puesto enfrente para los que vienen al revés (FIA: cada control, en los dos sentidos si se recorre en los dos).
-- (Las sillas del juego miran hacia -Y con giro 0: las de antes quedaban de espaldas a la carretera.)
M.CHAIR_YAW = 180
local function controlPoint(t, along, hw, label, fwd, bothSides, gap)
  local f = fwd or 0
  local g = gap or 2.5
  for _, sg in ipairs(bothSides and { 1, -1 } or { 1 }) do
    local side = sg * (hw + g)
    -- adelante/atrás según el sentido de quien llega a ese lado
    local ff = sg > 0 and 1 or -1
    place('gazebo3x3', t, along, side, sg > 0 and 180 or 0, f)
    place('table', t, along, side - sg * 0.5, sg > 0 and 180 or 0, f)
    place('chair', t, along, side + sg * 0.5, (sg > 0 and 0 or 180) + M.CHAIR_YAW, f)
  end
  -- el generador de la carpa (sonido) detrás del puesto
  place('sndGenerator', t, along, hw + g + 2.5, 0, f + 1)
  centreCones(t, along, f, -8, 8, 4)
end
M.controlPoint = controlPoint

-- ---- partes ------------------------------------------------------------------------------------------------------------

-- ---- extremos del tramo: el mismo montaje para los dos sentidos ---------------------------------------------------------
-- Cada extremo (la salida o la meta) lleva lo mismo, se recorra el tramo como se recorra (norma del usuario, 16-nov: el
-- inverso usa los mismos objetos): la línea con los carteles de los dos sentidos, y a D m por fuera un puesto de control
-- que es el TC de quien sale y el STOP de quien llega. Solo cambia según el sentido: el semáforo de salida y el reloj de
-- meta, el color de la línea, en qué carpa está el reloj de fichar y por dónde se oyen los ánimos.
-- Marco del extremo: "fuera" = alejándose del tramo; "lado" > 0 = a la derecha mirando hacia fuera (la derecha de quien
-- llega), < 0 = la derecha de quien sale. out = -1 en la salida del trazado t, +1 en la meta.
local function endPlacer(t, endAlong, out)
  -- facing 'out': mira a quien va hacia fuera (llega a la meta); 'in': a quien va hacia dentro (sale)
  local function yawFor(facing, base)
    local toOut = (facing == 'out')
    return (base or M.SIGN_YAW) + ((toOut == (out > 0)) and 0 or 180)
  end
  return function(kind, lado, distOut, facing, yaw, opts)
    local y = yaw
    if facing then y = yawFor(facing, yaw) end
    return place(kind, t, endAlong, out * lado, y, out * distOut, opts)
  end, yawFor
end

-- El puesto de control horario (TC) a D m por fuera del punto endAlong, en el marco de endPlacer (out = -1: quien
-- ficha viaja en el sentido +fwd del trazado). clockLado: en qué lado va la carpa con el reloj (-1: derecha de quien
-- ficha). full: también el STOP y los carteles de cuenta atrás de quien llega (el extremo de un tramo); sin ello es un
-- TC de enlace (el TC0 a la salida del parque de asistencia).
-- ---- el sitio de la carpa de un control (21-nov, el usuario: "las casetas dentro de los edificios... siempre visibles desde
-- el sentido del tramo"): su planta (3x3) sin ningún edificio, muro ni árbol encima (rayos hacia abajo) y a la vista de
-- quien llega (rayo desde la calzada, 12 m antes, hasta el techo de la carpa). MARK:tent-v1
M.TENT_SEE_M = 12
local function solidAt(x, y, z)
  local ok, d = pcall(castRayStatic, vec3(x, y, z + 25), vec3(0, 0, -1), 40)
  return ok and d ~= nil and d < 24.3
end
-- true: libre; false: ocupado; nil: no hay terreno cargado por ahí (no se puede saber)
local function tentFree(t, along, side, f)
  if M.dry then return true end
  local sgn = side > 0 and 1 or -1
  for _, a0 in ipairs({ -1.7, 0, 1.7 }) do
    for _, l in ipairs({ -1.7, 0, 1.7 }) do
      local la, lo = at(t, along, side + sgn * l, f + a0)
      if not la then return nil end
      local x, y, z = props.ground(la, lo)
      if not x then return nil end
      if solidAt(x, y, z) then return false end
    end
  end
  return true
end
local function tentSeen(t, along, side, f, approachF)
  if M.dry then return true end
  local la0, lo0 = at(t, along, 0, approachF)
  local la1, lo1 = at(t, along, side, f)
  if not (la0 and la1) then return true end
  local x0, y0, z0 = props.ground(la0, lo0)
  local x1, y1, z1 = props.ground(la1, lo1)
  if not (x0 and x1) then return true end
  local dir = vec3(x1 - x0, y1 - y0, (z1 + 1.8) - (z0 + 1.6))
  local d = dir:length()
  if d < 1.5 then return true end
  local ok, h = pcall(castRayStatic, vec3(x0, y0, z0 + 1.6), dir / d, d)
  return not (ok and h and h < d - 1.3)
end

M.TC0_CONE_STEP_M, M.TC0_CONES, M.TC0_CONES_MIN = 4.6, 6, 4

-- ¿(x, y) cae dentro de una carretera de verdad (grafo, transitabilidad > 0,5: no las calles de un aparcamiento) que cruce
-- la dirección (dx, dy)? Las que van a lo largo de esa dirección no cuentan. MARK:tc0-cones-road
function M.crossRoadAt(x, y, dx, dy)
  local okR, hit = pcall(function()
    local m = map.getMap()
    for _, nd in pairs(m.nodes) do
      local A = nd.pos
      if (A.x - x) ^ 2 + (A.y - y) ^ 2 < 50 ^ 2 then
        for nb, ed in pairs(nd.links or {}) do
          local B = m.nodes[nb] and m.nodes[nb].pos
          local dr = type(ed) == 'table' and tonumber(ed.drivability) or 1
          if B and dr > 0.5 then
            local vx, vy = B.x - A.x, B.y - A.y
            local L2 = vx * vx + vy * vy
            if L2 > 0.25 and math.abs((vx * dx + vy * dy) / math.sqrt(L2)) < 0.7 then
              local u = math.max(0, math.min(1, ((x - A.x) * vx + (y - A.y) * vy) / L2))
              local r = ((nd.radius or 3) + (m.nodes[nb].radius or 3)) / 2
              if (A.x + vx * u - x) ^ 2 + (A.y + vy * u - y) ^ 2 < r ^ 2 then return true end   -- en el bordillo sí vale
            end
          end
        end
      end
    end
    return false
  end)
  return okR and hit == true
end
-- repaso de los conos del TC0 con el grafo ya cargado: el primero que cae en una carretera que cruza la salida y todos los
-- que le siguen se quitan
function M.recheckTc0Cones()
  local c = M.tc0Cones
  if not (c and c.dirx and #c > 0) then return 0 end
  -- solo hacia la salida (tc0F > 0): desde el primero que cae en la carretera, ese y los que van más allá
  local cutF
  for _, it in ipairs(c) do
    if not it.hidden and not it.dead and it.obj and (it.tc0F or 0) > 0 then
      local p = it.obj:getPosition()
      if M.crossRoadAt(p.x, p.y, c.dirx, c.diry) and (not cutF or it.tc0F < cutF) then cutF = it.tc0F end
    end
  end
  local n = 0
  if cutF then
    for _, it in ipairs(c) do
      if not it.dead and (it.tc0F or 0) >= cutF then
        it.dead = true
        pcall(props.hide, it)
        n = n + 1
      end
    end
    if c.fill then pcall(c.fill) end
  end
  return n
end
function M.tcPost(t, endAlong, out, hw, D, clockLado, full, forceBooth, twin)
  local put = endPlacer(t, endAlong, out)
  local S, P = hw + M.SIGN_SIDE_M, hw + M.SIDE_PAD_M
  paintLine(t, endAlong, hw, out * D, full and 'stop' or 'tc')
  put('tcEntry', -P, D + M.TC_ENTRY_M, 'in')
  M._boothTc = false
  if full then
    for i, b in ipairs({ 'board3', 'board2', 'board1' }) do
      local d = D * i / 4
      put(b, P, d, 'out')
      put(b, -P, d, 'out')
    end
    put('stop', S, D - M.PAIR_FWD_M, 'out')
  end
  local cla, clo = at(t, endAlong, 0, out * D)
  local both = twoWay(cla, clo)
  -- el reloj de fichar en la carpa de quien ficha en este sentido: el que sale aquí (TC) o el que llega (STOP)
  -- 18-nov (norma del usuario): UNA sola carpa por control, como en NGRC Rally Utah: dos mesas, la silla del comisario,
  -- el portátil en la mesa y dos extintores (docs/utah_vanilla_scan.json)
  local _ = both
  local g = (type(twin) == 'table' and twin.g) or 1.7   -- (28-nov) Utah: frente de la carpa al borde de la calzada
  -- SIEMPRE hay caseta de comisario en un control (19-nov, norma del usuario: el TC0 a la salida de un aparcamiento se
  -- quedaba sin carpa, mesa ni reloj porque no cabían "fuera de toda calzada" entre los pasillos del aparcamiento, y
  -- el control pasaba inadvertido). Se prueba en su lado, en el otro y unos metros antes o después; y si en ningún
  -- sitio cabe, se pone en su lado de todos modos, pegada al borde de la carretera del control. MARK:booth-v1
  local function booth(lado, shift, force)
    local side = out * lado * (hw + g)
    local sgn = side > 0 and 1 or -1
    local ty = sgn > 0 and 180 or 0
    local f = out * D + shift
    local function o(extra)
      if not force then return extra end
      local r = { force = true, userFixed = M._userBoothNow or nil }
      for k2, v2 in pairs(extra or {}) do r[k2] = v2 end
      return r
    end
    -- (28-nov, el usuario: «las casetas de los TC idénticas a las del juego») calcada de NGRC Rally Utah: las tres casetas
    -- de control de su mainPrefab tienen la misma disposición medida en el marco de la carpa (X a lo largo de la
    -- carretera, Y hacia la calzada; tools/reference/utah_ngrc26_montaje.txt). vb(x, y, giro): pieza en ese marco.
    -- El cartel de TC va en la esquina delantera de la carpa (hacia donde se sale), como allí. MARK:booth-utah
    -- (2-dic, auditoría Suecia SS16: mesa, portátil, silla y extintores 10 m al lado de su carpa, en la calzada) si la
    -- carpa se coloca apartada de su sitio (fuera de la calzada o de un obstáculo), todo lo del puesto se desplaza lo
    -- mismo, para quedar dentro de ella. MARK:booth-follow-tent
    local dLa, dLo, tent = 0, 0, nil
    local function vb(kind, x, y, yawg, extra)
      local it = place(kind, t, endAlong, side - sgn * y, -sgn * 90 + yawg, f + sgn * x, o(extra))
      if type(it) == 'table' and it.lat and (dLa ~= 0 or dLo ~= 0) then props.move(it, it.lat + dLa, it.lon + dLo) end
      -- atado a la carpa: se mueve y se esconde con ella, y el repaso no lo mueve por separado (MARK:prop-kids)
      if type(it) == 'table' and type(tent) == 'table' and M.TENT_KIT[kind] then props.attach(tent, it) end
      return it
    end
    local gz = vb('gazebo3x3', 0, 0, 0, { keepSide = true })
    if not gz then return false end
    do
      local gla, glo = at(t, endAlong, side, f)
      if type(gz) == 'table' and gz.lat and gla then dLa, dLo = gz.lat - gla, gz.lon - glo end
    end
    tent = gz
    -- (2-dic, auditoría: puestos sin extintor en TSN SS1/ruta-e) con la carpa ya puesta (fuera de toda calzada y sin
    -- edificios), lo de dentro va en su sitio de Utah sin comprobarlo pieza a pieza: los extintores junto a una pata se
    -- daban por chocados con la propia carpa y no se ponían. MARK:booth-kit-inside
    local function kv(kind, x, y, yawg, extra)
      local e = { force = true }
      for k2, v2 in pairs(extra or {}) do e[k2] = v2 end
      return vb(kind, x, y, yawg, e)
    end
    local tb = kv('table', 0.70, 0.96, -90)
    local tb2 = kv('table', -0.50, 0.97, -90)
    if type(tb) ~= 'table' then tb = tb2 end
    -- (2-dic) el portátil, sobre la mesa que de verdad se ha puesto (si la mesa se aparta, se esconde o no cabe, el
    -- portátil va con ella o no se pone: antes se quedaba flotando sobre la calzada). MARK:laptop-on-table
    if type(tb) == 'table' and tb.lat then
      local lp = kv('laptop', 0.72, 0.97, 40, { dz = 0.75 })
      if type(lp) == 'table' then
        props.move(lp, tb.lat, tb.lon)
        props.attach(tb, lp)
      end
    end
    kv('chair', 0.61, 0.52, -90)
    kv('chair', -0.50, 0.29, -60)
    kv('extinguisher', 1.45, 1.10, -100)
    kv('extinguisher', 1.46, 0.80, 48)
    -- (2-dic, el usuario movió con F11 los carteles TC de TSN ruta-E a la propia línea, junto a cada caseta) con la carpa a
    -- menos de 6 m de la línea, el cartel TC va en la línea; si está más lejos, en la esquina de la carpa. MARK:tc-sign-line
    place('tc', t, endAlong, side - sgn * 1.55, -sgn * 9, (math.abs(shift) <= 6) and (out * D) or (f + 1.5), o())
    M._boothTc = true
    -- de noche, una luz bajo la carpa (de día no se nota)
    place('lamp', t, endAlong, side, 0, f, o({ dz = 2.4 }))
    -- las vallas lisas de Utah: una a cada costado de la carpa y otra enfrente, al otro lado de la calzada
    local fo = { row = true, noPush = true }
    vb('fencePlain', -2.15, 0.10, 3, fo)
    vb('fencePlain', 2.30, 0.10, -6, fo)
    if not (type(twin) == 'table' and twin.noOpposite) and not (out < 0 and type(t.userBooths) == 'table' and t.userBooths[1]) then
      place('fencePlain', t, endAlong, -sgn * (hw + 1.0), -sgn * 90 + 104, f - sgn * 1.9, fo)
    end
    return true
  end
  local done, chosen = false, nil
  -- (2-dic, el usuario en TSN ruta-E: «aprovechando esa anchura para colocar las casetas») las casetas donde las marcó el
  -- usuario en el paquete (t.userBooths = { {lat,lon}, ... }): se busca a qué altura de la carretera y a qué distancia
  -- del eje cae cada punto y se pone ahí la carpa con su material, sin comprobaciones (lo eligió él). Solo en el TC.
  -- MARK:user-booths
  local userB = out < 0 and type(t.userBooths) == 'table' and t.userBooths[1] and t.userBooths or nil
  if userB then
    local g0 = g
    for _, ub in ipairs(userB) do
      local best, bf, br = math.huge, nil, nil
      local k = math.cos(math.rad(ub[1]))
      local function dm(la, lo) return math.sqrt(((la - ub[1]) * 111195) ^ 2 + ((lo - ub[2]) * 111195 * k) ^ 2) end
      for f = out * D - 40, out * D + 40, 0.5 do
        local la, lo = at(t, endAlong, 0, f)
        if la then local d = dm(la, lo) if d < best then best, bf = d, f end end
      end
      if bf then
        local lR, oR = at(t, endAlong, 1, bf)
        br = (lR and dm(lR, oR) < best) and best or -best          -- signo: a la derecha de la marcha, positivo
        local lado = (br > 0 and 1 or -1) * out
        g = math.max(1.0, math.abs(br) - hw)
        M._userBoothNow = true
        if booth(lado, bf - out * D, true) then done, chosen = true, chosen or lado end
        M._userBoothNow = nil
      end
    end
    g = g0
    if done then log('I', TAG, ('control post: %d tents where the user marked them'):format(#userB)) end
  end
  -- Los sitios posibles, del más cercano al punto al más lejano (su lado, el otro lado; hasta 23 m a cada lado)
  local cands = {}
  for _, sh in ipairs({ 0, -4, 4, -8, 8, -12, 12, -17, 17, -23, 23 }) do
    cands[#cands + 1] = { clockLado, sh }
    cands[#cands + 1] = { -clockLado, sh }
  end
  -- (22-nov, el usuario marcó las casetas del TC0 de box) escalonadas: la primera antes de la línea de stop a un lado y la
  -- segunda después, al otro (twin = { g, s1, s2 }: separación extra del carril y desplazamientos a lo largo)
  if type(twin) == 'table' and twin.s1 then
    table.insert(cands, 1, { clockLado, twin.s1 })
  end
  local function usable(c, seen)
    local side, f = out * c[1] * (hw + g), out * D + c[2]
    if tentFree(t, endAlong, side, f) == false then return false end
    return not seen or tentSeen(t, endAlong, side, f, out * D - M.TENT_SEE_M)
  end
  -- forceBooth (el TC0 en el pasillo de los boxes): se pone sin las comprobaciones de calzada (dentro de un aparcamiento
  -- los pasillos cuentan como calzada), pero en un sitio libre de edificios y a la vista
  if forceBooth then
    for _, seen in ipairs({ true, false }) do
      for _, c in ipairs(cands) do
        if usable(c, seen) then booth(c[1], c[2], true) done, chosen = true, c[1] break end
      end
      if done then break end
    end
  end
  if not done then
    for _, seen in ipairs({ true, false }) do
      for _, c in ipairs(cands) do
        if usable(c, seen) and booth(c[1], c[2], false) then done, chosen = true, c[1] break end
      end
      if done then break end
    end
  end
  if not done then
    -- (2-dic, auditoría: en un cruce junto al STOP de Sierra Morena SS1 la carpa iba forzada pegada a la calzada, con media
    -- carpa, la mesa, la silla y los extintores dentro; norma del usuario: nada en la calzada nunca) ya no se fuerza: se
    -- busca más hacia fuera (hasta 3 m más), a lo largo hasta 23 m como antes (2-dic: hasta 40 quedaba lejos del control), sin saltarse ninguna comprobación; si no
    -- hay sitio, sin carpa (el cartel suelto). MARK:booth-no-force
    local g0 = g
    for _, extra in ipairs({ 0, 1.5, 3.0 }) do
      g = g0 + extra
      for _, sh in ipairs({ 0, -4, 4, -8, 8, -12, 12, -17, 17, -23, 23 }) do
        for _, ld in ipairs({ clockLado, -clockLado }) do
          if usable({ ld, sh }, false) and booth(ld, sh, false) then done, chosen = true, ld break end
        end
        if done then break end
      end
      if done then break end
    end
    if not done then g = g0 log('W', TAG, 'control post: no free place for the tent within 23 m: sign only') end
  end
  -- (22-nov, el usuario: el TC0 de los boxes lleva dos casetas, como en NGRC Rally Utah): la segunda, enfrente, al otro lado
  -- de la salida, a la altura de la línea de stop
  if twin and chosen then
    local shs = (type(twin) == 'table' and twin.s2) and { twin.s2, 0, -3, 3, -6, 6 } or { 0, -3, 3, -6, 6 }
    for _, sh in ipairs(shs) do
      if usable({ -chosen, sh }, false) and booth(-chosen, sh, true) then break end
    end
  end
  if not M._boothTc then put('tc', -S, D + M.PAIR_FWD_M, 'in') end   -- sin carpa, el cartel suelto de antes
  put('sndGenerator', hw + g + 2.5, D + 1, nil, 0)
  -- (28-nov, decisión del usuario: «los mismos que Utah») el TC0 de Utah lleva 6 conos en fila cada 4,6 m sobre la carretera
  -- de salida (mainPrefab, TC0 en -588,299). Aquí: el mismo paso, como mucho uno por el lado del parque (a medio paso de la
  -- línea: el pasillo de los boxes queda libre para maniobrar, norma del 20-nov) y el resto hacia la salida, sin pasar del
  -- camino del TC0 (no se meten en la carretera a la que se sale). Hasta 6. MARK:tc0-cones-utah
  if twin then
    local s1 = (type(twin) == 'table' and twin.s1) or 0
    local s2 = (type(twin) == 'table' and twin.s2) or 0
    local base, st = out * D + (s1 + s2) / 2, M.TC0_CONE_STEP_M
    local la0, lo0 = at(t, endAlong, 0, base)
    if twoWay(la0, lo0) then
      -- la fila acaba donde acaba el camino del TC0: un cono que no cabe (noPush) o que cae a menos de 1,5 m del anterior
      -- (el camino se termina y la posición se queda fija en su extremo) se quita y no se ponen más
      -- (28-nov, TSN: la fila cruzaba la carretera de destino) se para en el primer cono que caería dentro de una carretera
      -- de verdad que CRUCE el camino del TC0 (M.crossRoadAt). El grafo de BeamNG.Earth puede llegar tarde: los conos se
      -- vuelven a repasar cada 4 s mientras exista el parque (M.recheckTc0Cones, desde main.lua)
      local a = api()
      local function gxy(f)
        local la, lo = at(t, endAlong, 0, f)
        if not (a and la) then return nil end
        local x, y = a.toGame(la, lo, 0)
        return x, y
      end
      local okD, dirx, diry = pcall(function()
        local x0, y0 = gxy(base) local x1, y1 = gxy(base + 2)
        local L = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
        return (x1 - x0) / L, (y1 - y0) / L
      end)
      M.tc0Cones = { dirx = okD and dirx or nil, diry = okD and diry or nil }
      local function crossRoad(f)
        if not M.tc0Cones.dirx then return false end
        local x, y = gxy(f)
        return x and M.crossRoadAt(x, y, M.tc0Cones.dirx, M.tc0Cones.diry) or false
      end
      -- un cono en f (metros desde la línea, positivo hacia la salida); nil si no cabe o se amontona con otro
      local function cone(f)
        if crossRoad(f) then return nil end
        local it = place('coneS', t, endAlong, 0, 0, f, { noPush = true })
        if type(it) ~= 'table' then return nil end
        for _, o in ipairs(M.tc0Cones) do
          if not o.dead and o.lat and it.lat then
            local k = math.cos(math.rad(it.lat)) * 111195
            if ((it.lon - o.lon) * k) ^ 2 + ((it.lat - o.lat) * 111195) ^ 2 < 1.5 ^ 2 then
              it.dead = true
              pcall(props.hide, it)
              return nil
            end
          end
        end
        it.tc0F = f
        M.tc0Cones[#M.tc0Cones + 1] = it
        return it
      end
      for i = 0, M.TC0_CONES - 1 do
        if not cone(base - st / 2 + i * st) then break end
      end
      -- (29-nov, el usuario: «lo intentamos dejar como el juego») si la salida es corta y caben menos de TC0_CONES_MIN
      -- hacia fuera, la fila sigue hacia el parque, con el mismo paso, hasta llegar a ese mínimo
      function M.tc0Cones.fill()
        local live, minF = 0, math.huge
        for _, o in ipairs(M.tc0Cones) do
          if not o.dead and not o.hidden then live = live + 1 minF = math.min(minF, o.tc0F or 0) end
        end
        local tries = 0
        while live < M.TC0_CONES_MIN and tries < M.TC0_CONES do
          tries = tries + 1
          minF = (minF == math.huge and base + st / 2 or minF) - st
          -- seguida y sin huecos: si un cono no cabe (una carpa, el pasillo de los boxes), la fila acaba ahí
          if cone(minF) then live = live + 1 else break end
        end
      end
      M.tc0Cones.fill()
    end
  else centreCones(t, endAlong, out * D, -10, 10, 5) end
end

M.END_FENCE_IN_M, M.END_FENCE_OUT_M, M.END_FENCE_SIDE_M = 30, 25, 2.2   -- (22-nov) 2,2: los carteles de la línea ya no se meten en las vallas

-- Vallas repetidas (21-nov: "algunas duplicadas"): de cada pareja a menos de minD m, se quita la segunda
function M.dedupeFences(minD)
  minD = minD or 1.6
  local list = {}
  for _, it in ipairs(props.all()) do
    if it.lat and not it.hidden and not it.dead and tostring(it.kind):find('^fence') then list[#list + 1] = it end
  end
  if #list < 2 then return 0 end
  local k = math.cos(math.rad(list[1].lat)) * 111195
  local removed = 0
  for i = 1, #list do
    local a0 = list[i]
    if not a0.hidden then
      for j = i + 1, #list do
        local b = list[j]
        if not b.hidden then
          local ex, ny = (a0.lon - b.lon) * k, (a0.lat - b.lat) * 111195
          if ex * ex + ny * ny < minD * minD then props.hide(b) removed = removed + 1 end
        end
      end
    end
  end
  return removed
end
-- role: 'start' (aquí sale el tramo que se corre) o 'finish' (aquí llega). Devuelve el semáforo / reloj de este extremo.
-- (11-dic, el usuario en la meta de Trans Sierra Nevada SS5: «la ambulancia mal aparcada, las barreras mal posicionadas
-- y los objetos mal colocados por el suelo irregular; busca la zona más plana para colocar todo naturalmente») el puesto
-- del STOP (carpa, mesas, ambulancia 16 m más allá) se corre hasta ±25 m al sitio más llano de la carretera de después
-- de la meta: se mide la altura del terreno en el eje y a los dos lados (hw + 6 m) desde 10 m antes del puesto hasta
-- 22 m después, y gana el menor desnivel (con un pequeño castigo por alejarse del sitio de siempre). MARK:flat-stop
M.FLAT_SHIFT_M, M.FLAT_STEP_M = 25, 5
function M.flattestD(t, endAlong, out, D, hw)
  if not (core_terrain and core_terrain.getTerrainHeight) then return D end
  local a = api()
  if not a then return D end
  local lo = math.max(30, D - M.FLAT_SHIFT_M)
  local hi = D + M.FLAT_SHIFT_M
  if out > 0 and t.after then hi = math.min(hi, t.after.total - 25) end
  if out < 0 and t.before then hi = math.min(hi, t.before.total - 30) end
  if hi < lo then return D end
  local best, bestS = D, nil
  for d = lo, hi, M.FLAT_STEP_M do
    local zmin, zmax, n = 1e9, -1e9, 0
    for f = d - 10, d + 22, 4 do
      for _, r in ipairs({ -(hw + 6), 0, hw + 6 }) do
        local la, lo2 = at(t, endAlong, r, out * f)
        local x, y
        if la then x, y = a.toGame(la, lo2, 0) end
        if x then
          local z = core_terrain.getTerrainHeight(vec3(x, y, 0))
          if z and z > -1000 then zmin, zmax, n = math.min(zmin, z), math.max(zmax, z), n + 1 end
        end
      end
    end
    if n >= 12 then
      local sc = (zmax - zmin) + 0.03 * math.abs(d - D)
      if not bestS or sc < bestS then best, bestS = d, sc end
    end
  end
  if best ~= D then log('I', TAG, ('flat stop: control moved %+.0f m to the flattest ground'):format(best - D)) end
  return best
end
M.FINISH_TARPS = 4
M.FINISH_APPROACH_M = 30
function M.endKit(t, endAlong, out, hw, D, role)
  if role == 'finish' then local okF, dF = pcall(M.flattestD, t, endAlong, out, D, hw) if okF and dF then D = dF end end
  local nEndKit0 = #props.all()
  local put = endPlacer(t, endAlong, out)
  local S, P = hw + M.SIGN_SIDE_M, hw + M.SIDE_PAD_M
  -- la línea: a cada lado, el cartel de quien llega (meta) por dentro y el de quien sale (salida) por fuera, a los
  -- dos lados de los sensores; el de dentro un poco más afuera, para que desde los dos sentidos se vean los dos
  -- (2-dic) con la línea marcada por el usuario (t.startHalfW) los carteles y sensores de la salida van fijos, sin que
  -- ninguna comprobación los quite (en TSN ruta-F faltaban un cartel y un sensor). MARK:user-start-line
  local lk = (role == 'start' and t.startHalfW) and { force = true, userFixed = true } or nil
  -- (2-dic, el usuario: «si es una salida, los carteles de salida; si es solo meta, solo los de meta; si es salida/meta,
  -- ambos, cada uno mirando a quien le toca y tapando el sensor») la línea lleva los dos juegos solo si la salida y la meta
  -- coinciden (< 20 m) o es un circuito. Cada cartel va antes de su línea mirando a quien llega: el sensor queda detrás.
  -- MARK:line-signs-by-role
  local both = M.circuit and true or false
  if not both then
    pcall(function()
      local la1, lo1 = at(t, 0, 0, 0)
      local la2, lo2 = at(t, t.total, 0, 0)
      local k = math.cos(math.rad(la1))
      both = math.sqrt(((la1 - la2) * 111195) ^ 2 + ((lo1 - lo2) * 111195 * k) ^ 2) < 20
    end)
  end
  local isStart, isFinish = both or role == 'start', both or role == 'finish'
  for _, sg in ipairs({ 1, -1 }) do
    if isFinish then put('finish', sg * (S + M.PAIR_OUT_M), -M.PAIR_FWD_M, 'out', nil, lk or { gate = true, keepSide = true }) end
    if isStart then put('start', sg * S, M.PAIR_FWD_M, 'in', nil, lk or { gate = true, keepSide = true }) end
    put('sensor', sg * (hw + M.SENSOR_SIDE_M), 0, nil, (out * sg) > 0 and 90 or -90, lk)
    -- fin de zona (beige) 25 m dentro para quien sale; aviso amarillo de meta lanzada 100 m antes para quien llega
    if isStart then put('endArea', sg * P, -M.END_ZONE_M, 'in') end
    if isFinish then put('finishEntry', sg * P, -M.FINISH_WARN_M, 'out') end
  end
  -- (29-nov, auditoría: «como el juego») la pizarra de Utah (s_cooldown_board_01) en cada salida: 1-1,7 m pasada la línea,
  -- 0,45 m por fuera de los carteles START y girada al revés que ellos (mainPrefab de Utah). MARK:start-board-utah
  if role == 'start' then
    for _, sg in ipairs({ 1, -1 }) do put('board1', sg * (S + 0.45), -(sg > 0 and 1.0 or 1.4), 'out') end
  end
  -- la línea llega hasta el final del asfalto (radio + 0,4 m): ahí, al final de la línea, van los carteles
  paintLine(t, endAlong, hw + 0.6, 0, role == 'start' and 'start' or 'finish')
  -- vallas publicitarias a los dos lados, de 30 m dentro a 25 m fuera, público detrás (y su murmullo)
  -- (21-nov, el usuario: "más pegadas a la calzada, protegiendo la acera de peatones": el borde de la calzada + 1,6 m, no
  -- 3,5 m, que las dejaba contra las fachadas)
  for _, sg in ipairs({ 1, -1 }) do
    local side = out * sg * (hw + M.END_FENCE_SIDE_M)
    -- (26-nov, el usuario: «vallas alineadas, un extremo junto al otro, siguiendo la curva de cruces y aceras, sin cortar
    -- el paso ni cruzarse con objetos o edificios»): por el BORDE REAL de la calzada, como las barreras de las curvas; en
    -- la boca de una calle, hueco. Sin grafo cargado, la fila de antes a partir del eje.
    local a1, a2 = endAlong + math.min(out * -M.END_FENCE_IN_M, out * M.END_FENCE_OUT_M), endAlong + math.max(out * -M.END_FENCE_IN_M, out * M.END_FENCE_OUT_M)
    local okE, done = pcall(M.edgeAdFences, t, a1, a2, side > 0 and 1 or -1, M.END_FENCE_SIDE_M)
    if not (okE and done) then fenceRow(t, endAlong, side, out * -M.END_FENCE_IN_M, out * M.END_FENCE_OUT_M) end
    local tside = out * sg * (hw + M.END_FENCE_SIDE_M + 2.5)
    local from = tside > 0 and tside - 2.5 or tside + 2.5
    -- (11-dic, la meta del SS5 de TSN que el usuario dejó a mano: «limpieza y simpleza, he borrado lo innecesario»; dejó
    -- 4 lonas por lado, pegadas detrás de las vallas) MARK:finish-clean
    for i = 0, M.FINISH_TARPS - 1 do
      local tk = ({ 'specTarp', 'specTarp2', 'specTarp3' })[i % 3 + 1]
      -- las lonas son largas en -Y desde su origen: el origen en su extremo "hacia fuera"
      place(tk, t, endAlong, tside, out > 0 and 0 or 180, out * (-22 + i * 4),
        { noCollision = true, from = from, row = true })
    end
    put('sndCrowd', sg * (hw + 7), -6, nil, 0)
  end
  -- (11-dic, NORMA para todos los rallies de tierra, nieve y mixtos, sacada de la meta del SS5 de TSN que el usuario montó
  -- a mano) la llegada a meta, antes de las vallas publicitarias, va delimitada por los dos lados con filas rectas de
  -- barreras rojas y blancas alternas, unidas por sus extremos, sin malla detrás ni piezas sueltas. El cruce que haya en
  -- esa llegada lo cierra closures() con pacas y flechas grandes (FINISH_JUNCTION_LAT_M). MARK:finish-approach-barriers
  if role == 'finish' and not M.dry and (M.surface == 'gravel' or M.surface == 'snow' or M.surface == 'mixed') then
    local b1 = endAlong + out * -(M.END_FENCE_IN_M + M.FINISH_APPROACH_M)
    local b2 = endAlong + out * -(M.END_FENCE_IN_M + 1)
    local f0, f1 = math.max(0, math.min(b1, b2)), math.min(t.total, math.max(b1, b2))
    for _, sg in ipairs({ 1, -1 }) do
      local tries = 0
      local function approach()
        if not M.edgeFences(t, f0, f1, sg, { force = true, noMesh = true }) then
          tries = tries + 1
          if tries < 30 then M.later(f1, approach, t, 2.0) end
        end
      end
      M.later(f1, approach, t, 1.0)
    end
  end

  -- el puesto de control a D m por fuera: TC de quien sale, STOP de quien llega
  -- (2-dic, TSN ruta-I en lazo) el STOP que cae en el mismo sitio que el TC de la salida (< 20 m) no lleva puesto propio:
  -- el del TC ya tiene su STOP. MARK:stop-on-tc
  local samePost = false
  if role == 'finish' then
    pcall(function()
      local la1, lo1 = at(t, endAlong, 0, out * D)
      local la2, lo2 = at(t, 0, 0, -M.tcAt(t))
      if la1 and la2 then
        local k = math.cos(math.rad(la1))
        samePost = math.sqrt(((la1 - la2) * 111195) ^ 2 + ((lo1 - lo2) * 111195 * k) ^ 2) < 20
      end
    end)
  end
  if not M.circuit and not samePost then M.tcPost(t, endAlong, out, hw, D, role == 'start' and -1 or 1, true) end
  -- el médico, con su ambulancia
  -- (2-dic, el usuario movió con F11 el cartel de médico de TSN ruta-E junto a su ambulancia) el cartel va con la
  -- ambulancia, unos 3 m más allá de ella en la marcha y en el borde de su lado; sin ambulancia, como antes. MARK:medic-sign
  local nBefore = #props.all()
  M.medicPost(t, endAlong, -out, out * (D + 16))
  local amb
  for i = #props.all(), nBefore + 1, -1 do
    local it = props.all()[i]
    if it.kind == 'ambulance' and it.lat then amb = it break end
  end
  local signed = false
  if amb and not M.dry then
    pcall(function()
      local k = math.cos(math.rad(amb.lat))
      local function dm(la, lo) return math.sqrt(((la - amb.lat) * 111195) ^ 2 + ((lo - amb.lon) * 111195 * k) ^ 2) end
      local best, bf = math.huge, nil
      for f = -(D + 80), D + 80, 1 do
        local la, lo = at(t, endAlong, 0, f)
        if la then local d = dm(la, lo) if d < best then best, bf = d, f end end
      end
      if not bf or best > 60 then return end
      local lR, oR = at(t, endAlong, 1, bf)
      local right = (lR and dm(lR, oR) < best) and 1 or -1
      local fs = bf + 3
      local hws = hwAt(t, endAlong + fs) or hw
      signed = place('medical', t, endAlong, right * (hws + M.SIDE_PAD_M), M.SIGN_YAW + (right > 0 and 0 or 180), fs) ~= nil
    end)
  end
  if not signed then put('medical', -P, D + 8, 'out') end

  -- según el sentido: el semáforo de salida (5,5 m dentro, a la derecha de quien sale, mirándole) o el reloj de meta
  -- (5,5 m fuera, a la derecha de quien llega); y los ánimos al llegar
  local clock
  if role == 'start' then
    -- (28-nov) como en Utah: el reloj mira al coche parado en la línea (sus 4 salidas: 6,3 m delante, en la fila de los
    -- carteles, girado hacia el coche)
    -- (29-nov, el usuario: «apaña los semáforos y estandariza esto») si el sitio de Utah cae en una calle que cruza
    -- delante de la salida, offRoad lo empujaba varios metros (Suecia SS8 y Canarias SS10: 9,5-10 m por delante). Se
    -- prueban antes los sitios que da Utah en sus 4 salidas (avance 5,8-7,4 m; lateral hasta 3,2 m por fuera del borde)
    -- y se usa el primero libre de toda calzada; si no hay ninguno, el de siempre. MARK:tree-utah-spot
    local side, fwdT = M.TREE_SIDE_M, M.TREE_FWD_M
    -- (2-dic, el usuario en TSN ruta-E: «aprovechando el hueco para colocar el semáforo») el semáforo donde lo marcó el
    -- usuario en el paquete (t.clockPoint = {lat,lon}): a la derecha de la salida, en ese hueco. MARK:user-clock
    local userClock = nil
    if not M.dry and type(t.clockPoint) == 'table' and t.clockPoint[1] then
      pcall(function()
        local cp = t.clockPoint
        local k = math.cos(math.rad(cp[1]))
        local function dm(la, lo) return math.sqrt(((la - cp[1]) * 111195) ^ 2 + ((lo - cp[2]) * 111195 * k) ^ 2) end
        local best, bf = math.huge, nil
        for f = 0, 20, 0.25 do
          local la, lo = at(t, endAlong, 0, -out * f)
          if la then local d = dm(la, lo) if d < best then best, bf = d, f end end
        end
        -- (2-dic, ruta-F) con la línea del usuario más ancha que la calzada el hueco puede quedar dentro de hw
        if bf and best > 1 then side, fwdT, userClock = best - hw, math.max(1, bf), true end
      end)
    end
    if not M.dry and not userClock then
      local found = false
      for _, ex in ipairs(M.TREE_SIDE_TRY) do
        for _, f in ipairs(M.TREE_FWD_TRY) do
          local la, lo = at(t, endAlong, out * -(hw + ex), -out * f)
          if la then
            local la2, lo2 = offRoad('tree', la, lo)
            if la2 and math.abs(la2 - la) * 111195 + math.abs(lo2 - lo) * 111195 * math.cos(math.rad(la)) < 0.3 then
              side, fwdT, found = ex, f, true
              break
            end
          end
        end
        if found then break end
      end
    end
    local aim = math.deg(math.atan((hw + side) / fwdT))
    clock = place('tree', t, endAlong, out * -(hw + side), aim + ((out > 0) and 180 or 0), -out * fwdT, userClock and { force = true } or nil)
  else
    -- (sin reloj en la meta ni en los controles: como NGRC Rally Utah, solo las salidas llevan el reloj LED)
    M.crowdZones[#M.crowdZones + 1] = { at = endAlong - 40, mid = endAlong - 6 }
  end
  pcall(M.dedupeFences, 1.6)
  -- (11-dic, el usuario en la meta de TSN SS5: «las vallas están muy mal colocadas y organizadas»; tapaban el giro a la
  -- meta) las vallas publicitarias y lonas de público de este extremo que pisen cualquier calle se quitan, ahora y
  -- cuando llegue el grafo. MARK:end-road-sweep
  local first = nEndKit0 + 1
  pcall(function() if M.endRoadSweep then M.endRoadSweep(first) end end)
  pcall(function() M.later(endAlong, function() if M.endRoadSweep then M.endRoadSweep(first) end end, t, 4.0) end)
  return clock and clock.obj
end

function M.startLine(t, hw)
  -- la línea marcada por el usuario: mide lo mismo (paintLine pinta hw + 0,6 a cada lado) (MARK:user-start-line)
  if t.startHalfW then hw = math.max(1.5, t.startHalfW - 0.6) end
  return M.endKit(t, 0, -1, hw, M.tcAt(t), 'start')
end

function M.finishLine(t, hw)
  return M.endKit(t, t.total, 1, hw, M.stopAt(t), 'finish')
end

-- radio cada RADIO_EVERY_M y en el parcial; médico a mitad
-- (los puntos se cuentan desde la salida del tramo en su sentido normal: el tramo al revés los tiene en el mismo sitio)
function M.safety(t, hw, splitAt)
  local function canon(d) if M.reversed then return t.total - d end return d end
  local marks = {}
  if splitAt then marks[#marks + 1] = canon(math.floor(t.total / 2 / 100 + 0.5) * 100) end
  for c = M.RADIO_EVERY_M, t.total - 500, M.RADIO_EVERY_M do marks[#marks + 1] = canon(c) end
  for _, d in ipairs(marks) do
    M.later(d - 100, function()
      local hwd = hwAt(t, d)
      place('radioWarn', t, math.max(0, d - 100), hwAt(t, d - 100) + M.SIDE_PAD_M, M.SIGN_YAW)
      place('radio', t, d, hwd + M.SIDE_PAD_M, M.SIGN_YAW)
      -- y para el otro sentido, enfrente
      place('radio', t, d, -(hwd + M.SIDE_PAD_M), M.SIGN_YAW + 180)
      place('radioWarn', t, math.min(t.total, d + 100), -(hwAt(t, d + 100) + M.SIDE_PAD_M), M.SIGN_YAW + 180)
    end)
  end
  if t.total > 3000 then
    local d = canon(t.total * 0.5 + 400)
    M.later(d - 100, function()
      -- (22-nov: como los de radio, con lógica en los dos sentidos) cada sentido tiene su preaviso 100 m antes y su
      -- cartel en el punto, a SU derecha y mirándole
      place('medicalWarn', t, math.max(0, d - 100), hwAt(t, d - 100) + M.SIDE_PAD_M, M.SIGN_YAW)
      place('medical', t, d, hwAt(t, d) + M.SIDE_PAD_M, M.SIGN_YAW)
      place('medical', t, d, -(hwAt(t, d) + M.SIDE_PAD_M), M.SIGN_YAW + 180)
      place('medicalWarn', t, math.min(t.total, d + 100), -(hwAt(t, d + 100) + M.SIDE_PAD_M), M.SIGN_YAW + 180)
      -- norma: ambulancia en cada punto médico, aparcada fuera de la calzada pasado el cartel
      M.medicPost(t, d + 15, -1, 0)
    end)
  end
end

-- Perímetro de público con las piezas del juego, puestas una tras otra (18-nov): la central de 4 m (centrada) en medio
-- y a cada lado piezas de 2 m (a y b alternas), hasta cubrir [from, to] metros del tramo; en los extremos, la pieza de
-- esquina (specTarpAngle: 2 m a lo largo y 2 m hacia fuera). kind: 'grid' (malla de 1,15 m) o 'tape' (cinta de 0,7 m).
-- Cada pieza es larga en -Y desde su origen: con giro 0 va hacia atrás, así que se coloca por su extremo delantero.
M.PERIM = {
  grid = { center = 'specGrid', a = 'specGridA', b = 'specGridB' },
  tape = { center = 'specTapeBigCenter', a = 'specTapeBigA', b = 'specTapeBigB' },
}
function M.perimeter(t, from, to, side, kind)
  local P = M.PERIM[kind] or M.PERIM.grid
  from, to = math.max(0, from), math.min(t.total, to)
  if to - from < 2 then return end
  local mid = (from + to) / 2
  local opts = { noCollision = true, noPush = true }
  local n = 0
  if to - from >= 4 then
    place(P.center, t, mid, side, 0, 0, opts) n = n + 1
  end
  local half = (to - from >= 4) and 2 or 0
  -- hacia delante: cada pieza con su extremo trasero en la anterior (origen = extremo delantero, largo en -Y)
  local i = 0
  local a2 = mid + half + 2
  while a2 <= to + 0.01 do
    place(i % 2 == 0 and P.a or P.b, t, a2, side, 0, 0, opts)
    a2, i, n = a2 + 2, i + 1, n + 1
  end
  -- hacia atrás: el origen (extremo delantero) en el extremo trasero de la anterior
  i = 1
  a2 = mid - half
  while a2 - 2 >= from - 0.01 do
    place(i % 2 == 0 and P.a or P.b, t, a2, side, 0, 0, opts)
    a2, i, n = a2 - 2, i + 1, n + 1
  end
  -- esquinas: en los extremos, 2 m hacia fuera (la pieza va 2 m en +X desde el origen: a la derecha con giro 0)
  local out = side > 0 and 1 or -1
  local endF = mid + half + 2 * math.floor((to - mid - half) / 2)
  local endB = mid - half - 2 * math.floor((mid - half - from) / 2)
  place('specTarpAngle', t, endF + 2, side, out > 0 and 0 or 180, 0, opts)
  place('specTarpAngle', t, endB, side, out > 0 and 180 or 0, 0, opts)
  return n
end

-- Salidas peligrosas (18-nov, como NGRC Rally Utah): por el exterior de las curvas lentas tras una recta, de las
-- horquillas y de las que dan a un barranco, una cadena de barreras de plástico rojas (hr_plasticbarrier_red) cada
-- 1,45 m siguiendo el borde; nunca en la calzada (place/offRoad). Las vallas publicitarias quedan solo en salida y meta
-- (pesaban demasiado por el tramo).
M.TAPE_EDGE_M = 1.0           -- la cinta de un corte, a esto por fuera del borde de la carretera del tramo (11-dic, el usuario: «0,5-1 m dentro de la carretera cortada»; antes 0,2)
M.ROW_TRACK_M = 5.5          -- (27-nov) las barreras de detrás de la cinta, a más de esto del eje del trazado
M.TAPE_TRACK_M = 2.0          -- y nunca a menos de esto del eje del trazado (el KML va desplazado 1-2 m de la calzada)
M.BARRIER_MIN_STRAIGHT_M = 120
M.BARRIER_STEP_M = 1.45
M.CLIFF_DROP_M = 3.5          -- el terreno a 6 m por fuera, esto por debajo de la carretera: barranco
local function dropOutside(t, along, side)
  local ok, d = pcall(function()
    local la0, lo0 = at(t, along, 0)
    local la1, lo1 = at(t, along, side)
    local _, _, z0 = props.ground(la0, lo0)
    local _, _, z1 = props.ground(la1, lo1)
    if z0 and z1 then return z0 - z1 end
  end)
  return ok and d or 0
end
M.BARRIER_LEN_M = 1.5          -- hr_plasticbarrier: 1,5 m de largo (eje X) y 0,6 de ancho
M.BARRIER_MAX = 40
M.EDGE_MARCH_M = 20          -- hasta aquí se busca el borde real de la calzada desde el eje del tramo
M.BARRIER_PAD_M = 0.5        -- las barreras, a esto del borde real (9-dic: sobre la línea exterior; antes 1,0)
M.BRINK, M.APEX_TAPE = false, false
M.MESH_PAD_M = 3.0           -- la malla naranja, detrás, a esto del borde real
M.MESH_LEN_M = 10
M.FENCE_NEAR_M = 280        -- las vallas de curva se montan con el jugador a menos de esto (grafo de la zona completo)
-- NORMA (22-nov, el usuario: "las vallas no están rectas ni alineadas, la naranja se cruza con la roja y blanca y no empieza
-- donde termina la anterior; hay vallas bajo la señal del interior de la curva"). El eje del tramo (KML suavizado) corta
-- los cruces en arco y no coincide con la calzada del juego, así que las vallas NO se colocan a partir del eje sino del
-- BORDE REAL de la calzada (grafo de carreteras):
--  1. desde cada punto del eje se avanza hacia el exterior de la curva hasta salir de la calzada: ese es el borde;
--  2. donde no se sale (la boca de una calle que sigue recto: zona de escape o corte) no hay valla: hueco;
--  3. las piezas se encadenan extremo con extremo sobre ese borde desplazado (cuerdas de la longitud de la pieza);
--  4. una pieza que no cabe se omite, nunca se desplaza; y ya colocada no se vuelve a mover (roadOk).
local onRoadG
M.SWEEP_KINDS = { specTarp = true, specTarp2 = true, specTarp3 = true }
function M.endRoadSweep(first)
  local a = api()
  if not a then return 0 end
  local n = 0
  local all = props.all()
  for i = first or 1, #all do
    local it = all[i]
    if it and it.lat and not it.hidden and not it.dead and (M.SWEEP_KINDS[it.kind] or tostring(it.kind):find('^fence')) then
      local x, y = a.toGame(it.lat, it.lon, 0)
      if x and onRoadG(x, y, 0.6) then props.hide(it) n = n + 1 end
    end
  end
  if n > 0 then log('I', TAG, ('end zone: %d fences/tarps on a street removed'):format(n)) end
  return n
end
onRoadG = function(x, y, c)
  local segs = props.roadsAt(x, y)
  if not segs then return nil end
  for _, sg in ipairs(segs) do
    local sx, sy = sg.bx - sg.ax, sg.by - sg.ay
    local L2 = sx * sx + sy * sy
    local u = L2 > 0.01 and math.max(0, math.min(1, ((x - sg.ax) * sx + (y - sg.ay) * sy) / L2)) or 0
    local cx, cy = sg.ax + sx * u, sg.ay + sy * u
    local r = math.max(sg.ra + (sg.rb - sg.ra) * u, u < 0.5 and sg.ra or sg.rb)
    if (x - cx) ^ 2 + (y - cy) ^ 2 < (r + c) ^ 2 then return true end
  end
  return false
end
M.onRoadG = onRoadG
-- tramos continuos del borde real exterior (coordenadas del juego): { {x, y}, ... } por tramo; nil si el grafo de carreteras
-- de la zona aún no está cargado
local function realEdge(t, from, to, sideSign)
  local a = api()
  if not a then return nil end
  local function gp(al)
    local x, y = geo.at(t, al)
    local la, lo = geo.toGeo(t, x, y)
    return a.toGame(la, lo, 0)
  end
  local runs, run, n, seenN = {}, nil, 0, 0
  local a0, a1 = math.max(0, from), math.min(t.total, to)
  local al = a0
  while al <= a1 do
    local x, y = gp(al)
    local x2, y2 = gp(math.min(t.total, al + 1))
    local x1, y1 = gp(math.max(0, al - 1))
    if not (x and x2 and x1) then return nil end
    local dx, dy = x2 - x1, y2 - y1
    local l = math.sqrt(dx * dx + dy * dy)
    n = n + 1
    local e
    if l > 0.1 then
      local nx, ny = sideSign * dy / l, -sideSign * dx / l
      local inside = onRoadG(x, y, 0)
      if inside == nil then return nil end
      local seen = inside
      local s = 0.5
      while s <= M.EDGE_MARCH_M do
        local r = onRoadG(x + nx * s, y + ny * s, 0)
        if r then
          -- con el eje fuera de la calzada (interior de un cruce), la calzada debe empezar cerca
          if not seen and s > 10 then break end
          seen = true
        elseif seen then
          local lo2, hi = s - 0.5, s
          for _ = 1, 6 do
            local mid = (lo2 + hi) / 2
            if onRoadG(x + nx * mid, y + ny * mid, 0) then lo2 = mid else hi = mid end
          end
          e = hi
          break
        end
        s = s + 0.5
      end
      if seen then seenN = seenN + 1 end
      if e then
        local px, py = x + nx * e, y + ny * e
        -- salto entre dos puntos seguidos del borde: el mismo borde si lo que hay entre ellos no es calzada (los rayos se
        -- abren en el ápice); si es calzada (la boca de una calle), el tramo de borde se corta ahí
        if run then
          local lx, ly = run[#run][1], run[#run][2]
          local d2 = (px - lx) ^ 2 + (py - ly) ^ 2
          if d2 > 64 then run = nil
          elseif d2 > 2.25 then
            local mx, my = (px + lx) / 2 + (nx + run[#run][3]) * 0.25, (py + ly) / 2 + (ny + run[#run][4]) * 0.25
            if onRoadG(mx, my, 0) or onRoadG((px + lx) / 2, (py + ly) / 2, -0.3) then run = nil end
          end
        end
        if not run then run = {} runs[#runs + 1] = run end
        -- (puntos casi repetidos fuera: los rayos de un arco convergen)
        if #run == 0 or (px - run[#run][1]) ^ 2 + (py - run[#run][2]) ^ 2 > 0.04 then run[#run + 1] = { px, py, nx, ny } end
      else
        run = nil
      end
    end
    al = al + 1
  end
  if n == 0 or seenN < n * 0.5 then return nil end
  -- los extremos de cada tramo que hacen un quiebro (el rayo rozó una esquina) se recortan
  for _, r in ipairs(runs) do
    for _ = 1, 3 do
      if #r >= 4 then
        local function turn(p, q, s2) local ux, uy, vx, vy = q[1] - p[1], q[2] - p[2], s2[1] - q[1], s2[2] - q[2]
          return (ux * vx + uy * vy) / math.max(0.001, math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))) end
        if turn(r[1], r[2], r[3]) < 0.87 then table.remove(r, 1) end
        if #r >= 4 and turn(r[#r - 2], r[#r - 1], r[#r]) < 0.87 then table.remove(r) end
      end
    end
  end
  return runs
end
-- el tramo de borde desplazado `pad` m hacia fuera, perpendicular a él (no en la dirección del rayo)
local function offsetRun(run, pad)
  local P = {}
  for i, p in ipairs(run) do
    local p0, p1 = run[i - 1] or p, run[i + 1] or p
    local tx, ty = p1[1] - p0[1], p1[2] - p0[2]
    local l = math.sqrt(tx * tx + ty * ty)
    if l > 0.01 then
      local nx, ny = ty / l, -tx / l
      if nx * p[3] + ny * p[4] < 0 then nx, ny = -nx, -ny end
      P[#P + 1] = { p[1] + nx * pad, p[2] + ny * pad }
    end
  end
  return P
end
-- piezas de longitud L encadenadas extremo con extremo a lo largo de la polilínea P: cb(cx, cy, dx, dy) por pieza; si cb
-- devuelve false se acaba
local function chordChain(P, L, cb)
  if #P < 2 then return end
  local ax, ay = P[1][1], P[1][2]
  local px, py = ax, ay
  local i = 2
  -- el punto de la polilínea a `len` m (en línea recta) de (ax, ay), avanzando desde el estado (i, px, py)
  local function reach(len, i0, px0, py0)
    local j, ux, uy = i0, px0, py0
    while j <= #P do
      local qx, qy = P[j][1], P[j][2]
      if (qx - ax) ^ 2 + (qy - ay) ^ 2 < len * len then
        ux, uy = qx, qy
        j = j + 1
      else
        local lo2, hi = 0, 1
        for _ = 1, 14 do
          local mid = (lo2 + hi) / 2
          local mx, my = ux + (qx - ux) * mid, uy + (qy - uy) * mid
          if (mx - ax) ^ 2 + (my - ay) ^ 2 < len * len then lo2 = mid else hi = mid end
        end
        return ux + (qx - ux) * hi, uy + (qy - uy) * hi, j
      end
    end
    return nil
  end
  while true do
    local bx, by, j = reach(L, i, px, py)
    if not bx then return end
    local r = cb((ax + bx) / 2, (ay + by) / 2, (bx - ax) / L, (by - ay) / L)
    if r == false then return end
    if r == 'skip' then
      -- no cabe: la cadena vuelve a empezar 1 m más allá (no un largo entero: el hueco, lo justo)
      bx, by, j = reach(1.0, i, px, py)
      if not bx then return end
    end
    ax, ay, px, py, i = bx, by, bx, by, j
  end
end
-- (7-dic, el usuario: «cuando existan quitamiedos o muros en los laterales de la calzada, evita colocar objetos para no
-- saturar innecesariamente el juego») entre el sitio de la pieza y la calzada se lanza un rayo a 0,3 m y a 0,7 m de
-- altura hacia el eje de la carretera más cercana: si choca con algo antes del borde (quitamiedos, muro, talud de roca),
-- la pieza no se pone. MARK:guardrail-skip
M.GUARD_RAY_PAD_M = 0.4
local function guardedEdge(cx, cy, z)
  local ok, hit = pcall(function()
    local p = vec3(cx, cy, z)
    local n1, n2, d = map.findClosestRoad(p)
    local m = map.getMap()
    if not (n1 and n2 and d and d < 15 and m.nodes[n1] and m.nodes[n2]) then return false end
    local A, B = m.nodes[n1].pos, m.nodes[n2].pos
    local sx, sy = B.x - A.x, B.y - A.y
    local L2 = sx * sx + sy * sy
    if L2 < 0.01 then return false end
    local u = math.max(0, math.min(1, ((cx - A.x) * sx + (cy - A.y) * sy) / L2))
    local qx, qy = A.x + sx * u, A.y + sy * u
    local r = (m.nodes[n1].radius or 3) * (1 - u) + (m.nodes[n2].radius or 3) * u
    local dx, dy = qx - cx, qy - cy
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 0.5 then return false end
    local len = dist - r + M.GUARD_RAY_PAD_M
    if len <= 0.2 or len > 8 then return false end
    local dir = vec3(dx / dist, dy / dist, 0)
    -- (9-dic, Montecarlo SS15 km 17,0: 139 de las 191 piezas de la horquilla descartadas aquí, con 8-15 m de caída y
    -- sin quitamiedos) el rayo salía de la altura del terreno en la valla, que en un terraplén queda por debajo de la
    -- calzada, y chocaba con el propio talud de la carretera. Ahora sale a la altura de la calzada y solo cuenta un
    -- obstáculo vertical: los rayos de 0,3 y 0,6 m chocan los dos a la misma distancia. MARK:guardrail-skip-vertical
    local zr = math.max(z, A.z + (B.z - A.z) * u)
    local h1 = castRayStatic(vec3(cx, cy, zr + 0.3), dir, len)
    if not (h1 and h1 < len - 0.05) then return false end
    local h2 = castRayStatic(vec3(cx, cy, zr + 0.6), dir, len)
    return h2 ~= nil and h2 < len - 0.05 and math.abs(h1 - h2) <= M.FENCE_WALL_TOL_M
  end)
  return ok and hit == true
end
M.guardedEdge = guardedEdge
-- (8-dic, tarde, el usuario: «se montan objetos cerca de los quitamiedos y muros; solo ponemos barreras cuando no hay
-- nada y existe peligro de caerse por un terraplén») medido en SS15: el quitamiedos de Earth queda POR FUERA de donde va
-- la barrera, y el rayo de guardedEdge (de la barrera hacia la calzada) no lo veía. Ahora se mira desde la calzada hacia
-- fuera: si hay quitamiedos, muro o talud que sube (rayo a 0,35 y 0,7 m que choca), o el terreno de fuera no cae más de
-- FENCE_DROP_M, no hace falta barrera. Devuelve el motivo para no ponerla, o nil. MARK:fence-only-danger
M.FENCE_DROP_M, M.FENCE_LOOK_M = 1.5, 5
M.FENCE_WALL_TOL_M, M.FENCE_DROP_FAR_M = 0.4, 4
local function noFenceNeeded(cx, cy, z)
  local ok, why = pcall(function()
    local n1, n2, d = map.findClosestRoad(vec3(cx, cy, z))
    local m = map.getMap()
    if not (n1 and n2 and d and d < 20 and m.nodes[n1] and m.nodes[n2]) then return nil end
    local A, B = m.nodes[n1].pos, m.nodes[n2].pos
    local sx, sy = B.x - A.x, B.y - A.y
    local L2 = sx * sx + sy * sy
    if L2 < 0.01 then return nil end
    local u = math.max(0, math.min(1, ((cx - A.x) * sx + (cy - A.y) * sy) / L2))
    local qx, qy = A.x + sx * u, A.y + sy * u
    local r = (m.nodes[n1].radius or 3) * (1 - u) + (m.nodes[n2].radius or 3) * u
    local ox, oy = cx - qx, cy - qy
    local dist = math.sqrt(ox * ox + oy * oy)
    if dist < 0.5 then return nil end
    ox, oy = ox / dist, oy / dist
    local zr = A.z + (B.z - A.z) * u
    local ex, ey = qx + ox * r * 0.6, qy + oy * r * 0.6
    local hs = Engine.castRay(vec3(ex, ey, zr + 3), vec3(ex, ey, zr - 6), true, false)
    local zs = hs and hs.pt and hs.pt.z or zr
    local len = r * 0.4 + M.FENCE_LOOK_M
    -- (9-dic, Montecarlo SS15 km 17,0, el usuario parado en una horquilla con 8-15 m de caída y sin nada: «curva MUY
    -- peligrosa sin muro, quitamiedos ni vallas»; medido: 2.485 piezas descartadas por «protegidas» en el tramo, casi
    -- todas porque el rayo bajo rozaba un bordillo o un bulto de la malla de BeamNG.Earth) solo cuenta como
    -- protección lo que es vertical y llega al menos a 0,6 m: el rayo de 0,3 m y el de 0,6 m chocan los dos y a la
    -- misma distancia (± FENCE_WALL_TOL_M). Un bordillo (solo el bajo) o un talud tendido (distancias distintas) no.
    -- MARK:fence-guard-vertical
    local function hitAt(hgt)
      local o = vec3(ex, ey, zs + hgt)
      local left, gone = len, 0
      for _ = 1, 4 do
        local h = Engine.castRay(o, o + vec3(ox, oy, 0) * left, true, false)
        if not (h and h.dist and h.dist < left - 0.05) then return nil end
        local nm = tostring(h.obj and h.obj.getName and h.obj:getName() or '')
        if nm:find('^earthRaid') or nm:find('Forest') then
          -- lo nuestro y los árboles no cuentan: se sigue mirando detrás
          o = o + vec3(ox, oy, 0) * (h.dist + 0.3)
          gone = gone + h.dist + 0.3
          left = left - h.dist - 0.3
          if left <= 0.3 then return nil end
        else
          return gone + h.dist
        end
      end
      return nil
    end
    local d1 = hitAt(0.3)
    local d2 = d1 and hitAt(0.6)
    if d1 and d2 and math.abs(d1 - d2) <= M.FENCE_WALL_TOL_M then return 'guarded' end
    -- y la caída se mira también más afuera: en esa horquilla el terraplén empieza a 8 m del borde (a 6 m solo caía
    -- 0,9 m; a 10-15 m, 8,5 m)
    local th = core_terrain.getTerrainHeight(vec3(qx + ox * (r + 6), qy + oy * (r + 6), 0))
    local thFar = core_terrain.getTerrainHeight(vec3(qx + ox * (r + 12), qy + oy * (r + 12), 0))
    if th and zs - th < M.FENCE_DROP_M and not (thFar and zs - thFar >= M.FENCE_DROP_FAR_M) then return 'flat' end
    return nil
  end)
  return ok and why or nil
end
-- (9-dic, medido con el usuario conduciendo en SS15: estos rayos eran lo más caro del mod en marcha, ~140 de 400
-- muestras en los fotogramas lentos) el resultado se guarda por casillas de 5 m: las piezas vecinas del mismo borde
-- (2,5 m cada una) comparten quitamiedos, muro o terraplén, así que solo se lanza una tanda de rayos por casilla. La
-- memoria se vacía en cada montaje y si BeamNG.Earth mueve el origen del mapa. MARK:fence-memo
local fenceMemo, fenceRef = {}, nil
local noFenceRays = noFenceNeeded
noFenceNeeded = function(cx, cy, z)
  local a = api()
  if a and a.toGeo and a.toGame then
    if fenceRef then
      local rx, ry = a.toGame(fenceRef[1], fenceRef[2])
      if not rx or math.abs(rx - fenceRef[3]) > 1 or math.abs(ry - fenceRef[4]) > 1 then fenceMemo, fenceRef = {}, nil end
    end
    if not fenceRef then
      local la, lo = a.toGeo(cx, cy)
      if la then fenceRef = { la, lo, cx, cy } end
    end
  end
  local k = math.floor(cx / 5) .. ':' .. math.floor(cy / 5)
  local v = fenceMemo[k]
  if v == nil then
    v = noFenceRays(cx, cy, z) or false
    fenceMemo[k] = v
  end
  return v or nil
end
M.noFenceNeeded = noFenceNeeded
function M.fenceMemoReset() fenceMemo, fenceRef = {}, nil end
-- ¿hay un quitamiedos de BeamNG.Earth (elemento de su bosque) a menos de RAIL_NEAR_M? Los rayos no los ven: Earth los
-- pone como elementos del bosque, igual que los árboles. MARK:rail-forest
M.RAIL_NEAR_M = 2.5
local railForests, railAt = nil, -1e9
local function railNear(cx, cy, z, r)
  local now = os.clock()
  railForests = props.forestsNear()   -- MARK:forests-near
  local hit = false
  for _, name in ipairs(railForests) do
    pcall(function()
      local f = scenetree.findObject(name)
      for _, it in ipairs(f:getData():getItemsCircle(vec3(cx, cy, z or 0), r or M.RAIL_NEAR_M) or {}) do
        if tostring(it:getData():getName()):lower():find('guardrail', 1, true) then hit = true return end
      end
    end)
    if hit then break end
  end
  return hit
end
M.railNear = railNear
-- (9-dic, Montecarlo SS15 km 17,0, dibujo del usuario: «la línea roja han de ser las vallas rojas y blancas», por el
-- borde de la explanada de la horquilla, donde empieza la caída, no a 1 m de la calzada del grafo) NORMA: en las curvas
-- con caída las barreras van por el BORDE DE LA CAÍDA. Desde cada punto del borde de la calzada se sale hacia fuera
-- metro a metro mirando la altura del terreno: el borde está donde el terreno empieza a caer (más de BRINK_START_M) si
-- la caída se confirma (más de BRINK_DROP_M antes de BRINK_MAX_M). Sin caída, sin barrera. MARK:fence-brink
M.BRINK_MAX_M, M.BRINK_START_M, M.BRINK_DROP_M, M.BRINK_BACK_M, M.BRINK_BARRIER_MAX = 30, 0.6, 2.5, 0.8, 70
M.BRINK_RAIL_M = 3
local function brinkRuns(run)
  local function th(x, y)
    local z = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
    return type(z) == 'number' and z > -1e5 and z or nil
  end
  local offs = {}
  for i, p in ipairs(run) do
    local z0 = th(p[1], p[2])
    if z0 then
      local start
      for s = 1, M.BRINK_MAX_M do
        local x, y = p[1] + p[3] * s, p[2] + p[4] * s
        local z = th(x, y)
        if not z or z - z0 > 1.5 then break end                 -- sube (talud o muro): por aquí no hay caída
        if s > 2 and onRoadG(x, y, 0) then break end            -- otra calzada: no es un borde
        if not start and z0 - z > M.BRINK_START_M then start = s end
        if start and z0 - z < M.BRINK_START_M * 0.5 then start = nil end   -- era un badén
        if z0 - z > M.BRINK_DROP_M then offs[i] = math.max(M.BARRIER_PAD_M, (start or s) - 1 - M.BRINK_BACK_M) break end
      end
    end
  end
  -- huecos cortos (hasta 4 m) se rellenan con los vecinos; mediana de 5 para quitar dientes
  local n = #run
  for i = 1, n do
    if not offs[i] then
      local a, b
      for k = 1, 4 do if offs[i - k] then a = offs[i - k] break end end
      for k = 1, 4 do if offs[i + k] then b = offs[i + k] break end end
      if a and b then offs[i] = (a + b) / 2 end
    end
  end
  local sm = {}
  for i = 1, n do
    if offs[i] then
      local w = {}
      for k = -2, 2 do if offs[i + k] then w[#w + 1] = offs[i + k] end end
      table.sort(w)
      sm[i] = w[math.ceil(#w / 2)]
    end
  end
  local out, cur = {}, nil
  for i = 1, n do
    if sm[i] then
      if not cur then cur = {} out[#out + 1] = cur end
      local p = run[i]
      cur[#cur + 1] = { p[1] + p[3] * sm[i], p[2] + p[4] * sm[i], off = sm[i], ex = p[1], ey = p[2] }
    else
      cur = nil
    end
  end
  return out
end
-- barreras rojas y blancas + malla naranja por el borde real exterior. Devuelve false si el grafo aún no está (reintentar).
M.GRAVEL_TAPE_MAX = 12
M.GRAVEL_TAPE_PAD_M = 1.25
M.fenceGrid = {}
M.escapeSpots = {}
local function edgeFences(t, from, to, sideSign, eopts)
  if M.dry then
    M.counts.plasticBarrier = (M.counts.plasticBarrier or 0) + math.min(M.BARRIER_MAX, math.floor((to - from) / 1.52))
    M.counts.meshBarricade = (M.counts.meshBarricade or 0) + math.floor((to - from) / M.MESH_LEN_M)
    return true
  end
  local runs = realEdge(t, from, to, sideSign)
  if not runs then return false end
  local a = api()
  local nB = 0
  local function put(kind, cx, cy, dx, dy, yaw, opts, clear)
    -- (11-dic, el usuario en TSN SS5 min 2:25: «barreras una encima de la otra sin respetar el orden ni el encastre»;
    -- medido: dos filas de barreras en el mismo sitio, de dos curvas solapadas) una pieza por sitio: si ya hay una del
    -- mismo tipo a menos de media pieza, no se pone otra. MARK:fence-dedupe
    do
      local cls = (kind == 'plasticBarrier' or kind == 'plasticBarrierW') and 'b' or kind
      local cell = (cls == 'b') and 0.9 or 3
      local key = cls .. ':' .. math.floor(cx / cell) .. ':' .. math.floor(cy / cell)
      if M.fenceGrid[key] then M.skipped = M.skipped + 1 return 'skip' end
      local okP = true
      for ddx = -1, 1 do
        for ddy = -1, 1 do
          local g = M.fenceGrid[cls .. ':' .. (math.floor(cx / cell) + ddx) .. ':' .. (math.floor(cy / cell) + ddy)]
          if g and (g[1] - cx) ^ 2 + (g[2] - cy) ^ 2 < (cell * 0.8) ^ 2 then okP = false end
        end
      end
      if not okP then M.skipped = M.skipped + 1 return 'skip' end
    end
    -- (11-dic 17:23, el usuario: «vallas en mitad de la calzada», «vallas cruzando la calzada por donde pasa el coche, no se
    -- puede permitir») además del grafo, el trazado del tramo: ni el centro ni los extremos a menos de medio ancho + 1 m
    -- del eje del KMZ (las pistas de tierra a veces no están en el grafo). MARK:never-on-track
    do
      local a2 = api()
      local hwT = hwAt(t, math.max(0, math.min(t.total, (from + to) / 2)))
      if a2 then
        local hh = (kind == 'meshBarricade' and M.MESH_LEN_M or kind == 'tape10' and 10 or M.BARRIER_LEN_M) / 2
        for _, f in ipairs({ 0, 1, -1 }) do
          local la3, lo3 = a2.toGeo(cx + dx * hh * f, cy + dy * hh * f, 0)
          if la3 then
            local lx, ly = geo.toLocal(t, la3, lo3)
            local _, lat3 = M.fastProject(t, lx, ly)
            -- (el ancho del KMZ puede ser mayor que la pista real: se usa como mucho 2,2 m, el carril por donde pasa el coche)
            if lat3 and math.abs(lat3) < math.min(hwT, 2.2) + 0.3 then M.skipped = M.skipped + 1 return 'skip' end
          end
        end
      end
    end
    -- la pieza entera fuera de toda calzada: el centro y los dos extremos
    local h = (kind == 'meshBarricade' and M.MESH_LEN_M or kind == 'tape10' and 10 or M.BARRIER_LEN_M) / 2
    if onRoadG(cx, cy, clear) or onRoadG(cx + dx * h, cy + dy * h, clear * 0.5) or onRoadG(cx - dx * h, cy - dy * h, clear * 0.5) then
      M.skipped = M.skipped + 1
      return 'skip'
    end
    local z = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(cx, cy, 0)) or 0
    -- (9-dic: la malla naranja salía a 3 m, sola, donde las barreras se habían saltado por un quitamiedos; la malla
    -- mira el quitamiedos en todo su ancho) MARK:mesh-rail
    if railNear(cx, cy, z, kind == 'meshBarricade' and (M.MESH_PAD_M + 1.5) or nil) then
      M.noNeed = M.noNeed or {}
      M.noNeed.rail = (M.noNeed.rail or 0) + 1
      return 'skip'
    end
    if not (eopts and eopts.brink) and guardedEdge(cx, cy, z) then
      M.guardSkips = (M.guardSkips or 0) + 1
      return 'skip'
    end
    local why = not (eopts and eopts.brink) and noFenceNeeded(cx, cy, z) or nil
    -- (10-dic, el usuario en el Shakedown de Umeå: «había que perimetrar la calzada en zonas de peligro con vallas de red
    -- naranjas, para ayudar a identificar la dirección del tramo»; medido: 200 piezas quitadas por terreno llano y solo 9
    -- mallas en todo el tramo) la malla naranja marca la dirección de la curva peligrosa: va aunque fuera no haya caída.
    -- Las barreras rojas y blancas siguen solo donde hay caída; junto a quitamiedos o muro, nada. MARK:mesh-marks-direction
    if why == 'flat' and (kind == 'meshBarricade' or kind == 'tape10' or (eopts and eopts.force)) then why = nil end
    -- (11-dic, el usuario en el cruce del 2:52: «las alpacas han de estar visibles al igual que las flechas; ahora hay
    -- vallas tapándolas») ninguna valla a menos de 6 m de una zona de escape. MARK:escape-clear
    for _, e in ipairs(M.escapeSpots) do
      if (e[1] - cx) ^ 2 + (e[2] - cy) ^ 2 < 36 then M.skipped = M.skipped + 1 return 'skip' end
    end
    if why then
      M.noNeed = M.noNeed or {}
      M.noNeed[why] = (M.noNeed[why] or 0) + 1
      return 'skip'
    end
    local la, lo = a.toGeo(cx, cy, z)
    if not la then return nil end
    -- (3-dic, Sierra Morena SS1: el piloto se atascaba en la horquilla del bulevar) ni cerca del trazado en ninguna otra
    -- parte del tramo: la barrera de una curva caía donde el tramo vuelve a pasar (cruce de la mediana). MARK:fence-off-trace
    do
      local lx, ly = geo.toLocal(t, la, lo)
      local alT, dT = geo.project(t, lx, ly, 1, 0, #t.pts)
      -- (8-dic) solo si es OTRA parte del tramo: donde el trazado va desplazado de la carretera (Montecarlo) caía
      -- encima del borde de esta misma y se quitaban las barreras de la propia curva o cruce. MARK:fence-off-trace-v2
      if dT and dT < M.TRACE_CLEAR_M and alT and (alT < from - 60 or alT > to + 60) then M.skipped = M.skipped + 1 return 'skip' end
    end
    local it = props.add(kind, la, lo, dx, dy, yaw, opts)
    if it then
      it.roadOk = true
      local cls = (kind == 'plasticBarrier' or kind == 'plasticBarrierW') and 'b' or kind
      local cell = (cls == 'b') and 0.9 or 3
      M.fenceGrid[cls .. ':' .. math.floor(cx / cell) .. ':' .. math.floor(cy / cell)] = { cx, cy }
    end
    return it
  end
  if eopts and eopts.brink then
    local pg = package.loaded['earthRaid/pathgen']
    for _, run in ipairs(runs) do
      if #run >= 2 then
        for _, P in ipairs(brinkRuns(run)) do
          if #P >= 2 then
            -- los quitamiedos de Earth que quedan DENTRO de la explanada (entre la calzada y nuestro borde) se quitan:
            -- uno cruzaba la entrada de la horquilla. Se devuelven al limpiar el tramo.
            if pg and pg.removeNamed then
              -- (donde la caída empieza a BRINK_RAIL_M o más del borde de la calzada, el quitamiedos que Earth pone en
              -- ese borde no protege de nada: fuera, y la barrera va en la caída; más cerca, el quitamiedos vale)
              for i = 1, #P do
                local q = P[i]
                if q.off >= M.BRINK_RAIL_M then
                  local mx, my = (q[1] + q.ex) / 2, (q[2] + q.ey) / 2
                  local okR, nR = pcall(pg.removeNamed, mx, my, core_terrain.getTerrainHeight(vec3(mx, my, 0)) or 0, q.off / 2 + 1, 'guardrail')
                  if okR then M.railsRemoved = (M.railsRemoved or 0) + (nR or 0) end
                end
              end
            end
            chordChain(P, M.BARRIER_LEN_M + 0.02, function(cx, cy, dx, dy)
              if nB >= M.BRINK_BARRIER_MAX then return false end
              if put((nB + 1) % 2 == 1 and 'plasticBarrier' or 'plasticBarrierW', cx, cy, dx, dy, 90, nil, 0.35) == 'skip' then return 'skip' end
              nB = nB + 1
            end)
          end
        end
      end
    end
    M.brinkPlaced = (M.brinkPlaced or 0) + nB
    return true
  end
  -- (11-dic, el usuario en Trans Sierra Nevada SS5, tierra: «en tierra es necesario delimitar la pista si es campo
  -- abierto, con vallas de cinta simples, lo más largas posibles para cubrir la máxima distancia») en tierra, el borde de
  -- las curvas se marca con cinta de 10 m encadenada, también en terreno llano; nada de barreras ni malla.
  -- MARK:gravel-tape-edge
  if eopts and eopts.meshOnly then
    local nM = 0
    for _, run in ipairs(runs) do
      if #run >= 2 then
        chordChain(offsetRun(run, M.MESH_PAD_M), M.MESH_LEN_M, function(cx, cy, dx, dy)
          if nM >= 10 then return false end
          if put('meshBarricade', cx, cy, dx, dy, 0, { noCollision = true }, 0.3) == 'skip' then return 'skip' end
          nM = nM + 1
        end)
      end
    end
    return true
  end
  if eopts and eopts.tape then
    local nT = 0
    for _, run in ipairs(runs) do
      if #run >= 2 then
        -- (11-dic, el usuario: «un poco más separadas del camino de tierra, entre 1 y 1,5 m») MARK:gravel-tape-edge
        -- (11-dic 17:23, el usuario: «lo que te había pedido era las que has puesto en los laterales sustituirlas por vallas de
        -- red naranja; la cinta roja y blanca, para los cortes, como en Utah») el lateral de tierra es malla naranja.
        chordChain(offsetRun(run, M.GRAVEL_TAPE_PAD_M), M.MESH_LEN_M, function(cx, cy, dx, dy)
          if nT >= M.GRAVEL_TAPE_MAX then return false end
          local r = put('meshBarricade', cx, cy, dx, dy, 0, { noCollision = true }, 0.6)
          if r == 'skip' then return 'skip' end
          if r then r.closure = true end
          nT = nT + 1
        end)
      end
    end
    M.gravelTapes = (M.gravelTapes or 0) + nT
    return true
  end
  for _, run in ipairs(runs) do
    if #run >= 2 then
      chordChain(offsetRun(run, M.BARRIER_PAD_M + ((eopts and eopts.extraPad) or 0)), M.BARRIER_LEN_M + 0.02, function(cx, cy, dx, dy)
        if nB >= M.BARRIER_MAX then return false end
        if put((nB + 1) % 2 == 1 and 'plasticBarrier' or 'plasticBarrierW', cx, cy, dx, dy, 90, nil, 0.35) == 'skip' then return 'skip' end
        nB = nB + 1
      end)
      -- (12-dic, norma: nunca dos vallas paralelas) la malla detrás de las barreras, apagada en todas las superficies
      if M.MESH_BEHIND_BARRIERS and not (eopts and eopts.noMesh) then
        chordChain(offsetRun(run, M.MESH_PAD_M), M.MESH_LEN_M, function(cx, cy, dx, dy)
          if put('meshBarricade', cx, cy, dx, dy, 0, { noCollision = true }, 0.3) == 'skip' then return 'skip' end
        end)
      end
    end
  end
  return true
end
M.edgeFences = edgeFences

-- Vallas publicitarias de salida/meta por el borde real (26-nov, MARK:ad-fences-edge-v1): piezas de FENCE_PITCH_M
-- encadenadas extremo con extremo a `pad` m del borde; una pieza que pisaría calzada, un edificio u otro objeto se omite
-- (nunca se desplaza) y la cadena sigue 1 m más allá. Devuelve false si el grafo no está (se usa la fila de siempre).
M.AD_FENCE_CLEAR_M = 1.1
function M.edgeAdFences(t, from, to, sideSign, pad)
  if M.dry then return false end
  local runs = realEdge(t, from, to, sideSign)
  if not runs or #runs == 0 then return false end
  local a = api()
  local others = {}
  for _, it in ipairs(props.all()) do
    if it.lat and not tostring(it.kind):find('^fence') and not tostring(it.kind):find('^snd') and it.kind ~= 'line' then
      local x, y = a.toGame(it.lat, it.lon, 0)
      if x then others[#others + 1] = { x, y } end
    end
  end
  local function blocked(x, y)
    if onRoadG(x, y, 0.3) then return true end
    for _, o in ipairs(others) do
      if (o[1] - x) ^ 2 + (o[2] - y) ^ 2 < M.AD_FENCE_CLEAR_M ^ 2 then return true end
    end
    -- un edificio o un muro: algo sólido por encima del suelo
    local g = props.trueGround and props.trueGround(x, y) or nil
    if g then
      local okR, d = pcall(castRayStatic, vec3(x, y, g + 25), vec3(0, 0, -1), 30)
      if okR and type(d) == 'number' and d < 24.2 then return true end
    end
    return false
  end
  local n, yaw = 0, sideSign > 0 and 0 or 180
  local half = M.FENCE_PITCH_M / 2
  for _, run in ipairs(runs) do
    if #run >= 2 then
      chordChain(offsetRun(run, pad), M.FENCE_PITCH_M, function(cx, cy, dx, dy)
        if blocked(cx, cy) or blocked(cx + dx * half, cy + dy * half) or blocked(cx - dx * half, cy - dy * half) then
          M.skipped = M.skipped + 1
          return 'skip'
        end
        local la, lo = a.toGeo(cx, cy, 0)
        if not la then return 'skip' end
        local it = props.add(M.FENCE_KINDS[n % #M.FENCE_KINDS + 1], la, lo, dx, dy, yaw, { row = true, noPush = true })
        if it then it.roadOk = true n = n + 1 end
      end)
    end
  end
  return n > 0
end
-- (9-dic, mismo dibujo: «la línea amarilla, las cintas amarillas de peligro») en las horquillas, cinta de 6 m del juego
-- por el borde interior en el vértice, para que nadie recorte por la punta. MARK:apex-tape
M.APEX_TAPE_HALF_M, M.APEX_TAPE_PAD_M = 9, 0.5
function M.apexTape(t, nt, sideSign)
  local hx, hy = geo.dirAt(t, nt.at)
  local apex
  for al = nt.at, (nt.endAt or nt.at), 2 do
    local dx, dy = geo.dirAt(t, al)
    if dx * hx + dy * hy <= 0 then apex = al break end
  end
  if not apex then return 0 end
  -- tres puntos por dentro de la curva (antes del vértice, en el vértice y después), cada uno fuera de la calzada del
  -- juego; la cinta va de uno a otro, en V alrededor de la punta
  local a = api()
  local P = {}
  for _, al in ipairs({ apex - M.APEX_TAPE_HALF_M, apex, apex + M.APEX_TAPE_HALF_M }) do
    local L = hwAt(t, al) + M.APEX_TAPE_PAD_M
    for _ = 1, 10 do
      local la, lo = at(t, al, -sideSign * L, 0)
      local gx, gy = a.toGame(la, lo, 0)
      if not gx then return 0 end
      if not onRoadG(gx, gy, 0.3) then P[#P + 1] = { gx, gy } break end
      L = L + 0.75
    end
  end
  if #P < 3 then return 0 end
  local n = 0
  chordChain(P, 6.0, function(cx, cy, dx, dy)
    local la, lo = a.toGeo(cx, cy, 0)
    if not la then return false end
    local it = props.add('tape6', la, lo, dx, dy, 0)
    if it then it.roadOk, it.closure = true, true n = n + 1 end
  end)
  M.apexTapes = (M.apexTapes or 0) + n
  return n
end
function M.barriers(t, notes)
  local prevEnd = 0
  for _, nt in ipairs(notes) do
    if nt.kind == 'corner' then
      local slow = nt.grade == 'hairpin' or nt.grade == 'square' or (type(nt.grade) == 'number' and nt.grade <= 2)
      local fast = type(nt.grade) == 'number' and nt.grade >= 3
      local straight = nt.at - prevEnd
      -- (11-dic, el usuario en TSN SS5, tierra: se pasó en dos curvas 1-2 a las que se llega rápido y se cayó por un
      -- terraplén en otra) NORMA de tierra: en tierra, las barreras rojas y blancas con la malla naranja se reservan para lo
      -- especial: curvas muy cerradas (grado 2 o menos, horquillas, escuadras), escapes y caídas; toda curva así las lleva,
      -- haya recta antes o no (venir de una curva rápida también es llegar rápido). Y llegan hasta la meta: la última curva
      -- antes de la meta también se perimetra. Las demás curvas lentas de tierra, cinta de 10 m (campo abierto).
      -- MARK:gravel-rules
      -- (11-dic 17:33, el usuario: «en tierra hay que delimitar bien el terreno, al igual que en nieve, para no salirse de la
      -- calzada a altas velocidades e indicar peligros»: las reglas de tierra valen también en nieve) MARK:gravel-snow-rules
      local gravel = M.surface == 'gravel' or M.surface == 'snow'
      local lastOk = gravel and (nt.endAt < t.total - 8) or (nt.endAt < t.total - 150)
      if nt.at > 150 and lastOk then
        local mid = (nt.at + nt.endAt) / 2
        local sideSign = nt.side == 'right' and -1 or 1
        local byStraight = slow and (straight >= M.BARRIER_MIN_STRAIGHT_M or nt.grade == 'hairpin' or gravel)
        -- (11-dic, el usuario en el 3:39: «deberían haber carteles de peligro o de curva peligrosa antes de llegar, como
        -- las anteriores») en tierra, toda curva muy cerrada lleva zona de frenada (malla a 100, 70 y 40 m) y cartel de
        -- peligro a 120 m y de curva a 80 m. MARK:gravel-warn
        if gravel and slow then
          M.later(math.max(0, nt.at - 260), function()
            -- (12-dic, «demasiadas mallas»: la zona de frenada con malla solo en los cruces peligrosos; en las curvas, carteles)
            local d1, d2 = math.max(0, nt.at - 120), math.max(0, nt.at - 80)
            pcall(place, 'danger', t, d1, hwAt(t, d1) + M.SIDE_PAD_M, 180)
            pcall(place, nt.side == 'right' and 'bendR' or 'bendL', t, d2, sideSign * (hwAt(t, d2) + M.SIDE_PAD_M), 180)
          end)
        end
        M.later(nt.at, function()
          local hw = hwAt(t, mid)
          local cliff = dropOutside(t, mid, sideSign * (hw + 6)) > M.CLIFF_DROP_M
          if byStraight or (cliff and (slow or fast)) or (gravel and fast and nt.grade <= 3) then
            -- por el borde REAL de la calzada; si el grafo de la zona aún no está cargado, se reintenta (hasta 90 s)
            -- NORMA (22-nov): el grafo llega por partes; a 400 m aún está incompleto y el borde salía mal (vallas en el
            -- interior del cruce). Las vallas se montan con el jugador a menos de FENCE_NEAR_M y con el grafo estable
            -- (misma versión que 2 s antes); mientras tanto se reintenta.
            local tries, lastV, succGap = 0, nil, nil
            local function fences()
              local ready = M.dry
              if not ready then
                local a = api()
                local pl, po = a.position()
                local la, lo = at(t, nt.at, 0, 0)
                local ix = props.roadIndex()
                local near = pl and la and ((po - lo) * 111195 * math.cos(math.rad(la))) ^ 2 + ((pl - la) * 111195) ^ 2 < M.FENCE_NEAR_M ^ 2
                local v = ix and ix.version
                ready = near and v ~= nil and v == lastV
                lastV = near and v or nil
              end
              if not ready then M.later(nt.at, fences, t, 2.0) return end
              -- donde el usuario ya ha puesto su cordón a mano, ni barreras ni cinta automáticas. MARK:user-props
              do
                local ul = package.loaded['earthRaid/userlayout']
                if ul and ul.near then
                  for al = nt.at, (nt.endAt or nt.at), 10 do
                    local ula, ulo = at(t, al, 0, 0)
                    if ula and ul.near(ula, ulo, 45, true) then return end
                  end
                end
              end
              -- (9-dic 13:14, el usuario tras probar: las barreras del borde de la caída quedaban «demasiado alejadas» y
              -- «fuera de la calzada», la cinta del vértice cortaba el paso y veía desaparecer quitamiedos) NORMA: las
              -- barreras van SOBRE LA LÍNEA EXTERIOR DE LA CALZADA, continuando el muro o quitamiedos que haya, hasta
              -- zona segura. El borde de la caída (M.BRINK) y la cinta del vértice (M.APEX_TAPE) quedan apagados; con
              -- ellos, tampoco se quita ningún quitamiedos de Earth. MARK:fence-on-road-line
              -- tierra: barreras + malla en lo especial (muy cerrada o caída); cinta de 10 m en las demás. MARK:gravel-rules
              local eo = M.BRINK and { brink = true } or nil
              if gravel and not (slow or cliff) then eo = { tape = true } end
              -- (11-dic, el usuario: «donde me caí no estaban puestas»: en llano se quitaban) en tierra, lo especial lleva
              -- sus barreras aunque el terreno de fuera sea llano, y llegan hasta 20 m pasada la curva («un poco más arriba
              -- en la curva»). MARK:gravel-rules
              -- (12-dic, norma: no dos vallas paralelas) en tierra y nieve, sin malla detrás de las barreras
              if gravel and (slow or cliff) then eo = { force = true, noMesh = true } end
              -- (11-dic 17:23, el usuario: «en zonas que se estrechan, chicanes o sucesiones de curvas, no pongas tantas
              -- vallas, o déjalas más abiertas, para mantener distancias de maniobra») si la curva anterior con vallas
              -- acabó a menos de 40 m, esta no lleva (salvo caída), y si hay que poner, a 1 m más de la calzada.
              -- MARK:succession-open
              -- (se decide una vez por curva, antes del primer intento: los reintentos no cuentan como curva anterior)
              if succGap == nil then
                succGap = nt.at - (M.lastFencedEnd or -1e9)
                if not (gravel and succGap < 40 and not cliff) then M.lastFencedEnd = (nt.endAt or nt.at) end
              end
              if gravel and succGap < 40 and not cliff then return end
              if gravel and succGap < 80 then eo = eo or {} eo.extraPad = 1.0 end
              if not edgeFences(t, nt.at - 4, (nt.endAt or nt.at) + (gravel and 20 or 8), sideSign, eo) then
                tries = tries + 1
                if tries < 45 then M.later(nt.at, fences, t, 2.0) end
              elseif nt.grade == 'hairpin' and M.APEX_TAPE then
                pcall(M.apexTape, t, nt, sideSign)
              end
            end
            fences()
            -- y por el lado interior (la idea del usuario, 22-nov: vallas a ambos lados de la curva de cruce)
            -- señal de curva peligrosa antes de la curva, en el exterior del lado de llegada
            if slow then
              -- (22-nov, el usuario: la señal debe estar ANTES de la curva y de las vallas, con antelación para frenar desde
              -- una recta larga): 60-110 m antes del inicio de la curva según la recta, en su propio trabajo
              local lead = math.min(110, math.max(60, straight - 15))
              local sa = math.max(0, nt.at - 4 - lead)
              M.later(sa, function()
                place(nt.side == 'right' and 'bendR' or 'bendL', t, sa, sideSign * (hwAt(t, sa) + M.SIDE_PAD_M), 180)
              end)
            end
            -- y detrás, el perímetro blando: la malla naranja de 10 m del juego siguiendo el borde (una pieza cada
            -- 10 m, centrada; si no cabe sin moverla, no se pone)
          end
        end)
      end
      prevEnd = nt.endAt or nt.at
    end
  end
end

-- flechas antes de las curvas cerradas, en el exterior de la curva
function M.arrows(t, notes, hw)
  local n = 0
  for _, nt in ipairs(notes) do
    local sharp = nt.grade == 'hairpin' or nt.grade == 'square' or (type(nt.grade) == 'number' and nt.grade <= 3)
    if nt.kind == 'corner' and nt.deg >= M.ARROW_MIN_DEG and sharp then
      local right = nt.side == 'right'
      local kind
      if nt.grade == 'hairpin' or nt.deg > 120 then kind = right and 'hairpinR' or 'hairpinL'
      elseif nt.deg < 60 then kind = right and 'corner45R' or 'corner45L'
      else kind = right and 'cornerR' or 'cornerL' end
      -- en el exterior: una curva a la derecha lleva la flecha a la izquierda, y viceversa
      local sideSign = right and -1 or 1
      local along = math.max(0, nt.at + 6)
      M.later(along, function()
        local side = sideSign * (hwAt(t, along) + 1.5)
        -- (22-nov, el usuario: un poste/señal en el ápice de la curva de cruce): ni flecha ni colchones donde hay un cruce
        if not M.dry then
          local la0, lo0 = at(t, along, side, 0)
          local a0 = api()
          local okJ, junc = pcall(function()
            local gx, gy = a0.toGame(la0, lo0, 0)
            local m = map.getMap()
            for name, node in pairs(m.nodes) do
              if (node.pos.x - gx) ^ 2 + (node.pos.y - gy) ^ 2 < 22 * 22 then
                local d = 0
                for _ in pairs(props.neighbors(name)) do d = d + 1 end
                if d >= 3 then return true end
              end
            end
            return false
          end)
          if okJ and junc then return end
        end
        -- cara del modelo en -X: hacia el coche que llega y un poco hacia la carretera
        local yaw = side > 0 and -60 or -120
        place(kind, t, along, side, yaw, 0)
        -- una segunda flecha más adelante en las horquillas
        if nt.grade == 'hairpin' or nt.deg > 120 then
          place(kind, t, math.min(t.total, along + 12), side, yaw, 0)
        end
        -- en las curvas más peligrosas (horquillas, escuadras, 1 y 2), protección donde se saldría el coche: colchones
        -- a la salida, por fuera, como en los rallies del juego; nunca en la calzada (offRoad las aparta)
        local danger = nt.grade == 'hairpin' or nt.grade == 'square' or (type(nt.grade) == 'number' and nt.grade <= 2)
        -- (9-dic, el usuario: «los cubos amarillos los veo muy desordenados y sin sentido») apagados: en explanadas
        -- anchas quedaban sueltos en medio; la protección la dan las barreras del borde de la caída. MARK:cushions-off
        if danger and M.protection ~= false and M.CUSHIONS then
          for k = 0, M.BALES - 1 do
            local a2 = math.min(t.total, along + 4 + k * 2.6)
            local s2 = sideSign * (hwAt(t, a2) + 2.2)
            -- colchones de seguridad del rally del juego (las pacas de paja salían sin textura: 18-nov)
            place('cushion', t, a2, s2, 90, 0)
          end
        end
      end)
      n = n + 1
    end
  end
  return n
end

-- (8-dic, el usuario en Montecarlo SS15: «en este cruce hay un cambio de rasante en una curva a la derecha y no hay
-- carteles, ni avisos de peligro, ni barrera roja y blanca para evitar el escape recto; piensa como si fuésemos la FIA»)
-- NORMA DE SEGURIDAD: una curva de 4 o más cerrada justo tras un cambio de rasante (ciega: no se ve hasta estar encima)
-- lleva, como mínimo: cartel de peligro a ~150 m, cartel de curva a ~90 m (lado de llegada) y paneles de flecha en el
-- exterior de la curva. Si además otra calle sigue recto, closures() pone la zona de escape (pacas o neumáticos y
-- barreras rojas y blancas). Solo si los carteles quedan a más de VIEW_M del coche (no aparecen a la vista); si no,
-- el aviso lo da el copiloto. MARK:fia-blind-crest
M.VIEW_M = 130
function M.crestCorner(t, nt, along)
  if not (t and nt and nt.kind == 'corner') or nt.crestDressed then return 0 end
  local g = nt.grade
  local tight = g == 'hairpin' or g == 'square' or (type(g) == 'number' and g <= 4)
  if not tight then return 0 end
  nt.crestDressed = true
  local n = 0
  local sideSign = nt.side == 'right' and -1 or 1
  local da, sa = math.max(0, nt.at - 150), math.max(0, nt.at - 90)
  if da - (along or 0) >= M.VIEW_M then
    if place('danger', t, da, hwAt(t, da) + M.SIDE_PAD_M, 180) then n = n + 1 end
  end
  if sa - (along or 0) >= M.VIEW_M then
    if place(nt.side == 'right' and 'bendR' or 'bendL', t, sa, sideSign * (hwAt(t, sa) + M.SIDE_PAD_M), 180) then n = n + 1 end
  end
  -- paneles de flecha en el exterior: en la entrada y en el centro de la curva
  local mid = (nt.at + (nt.endAt or nt.at)) / 2
  for _, d in ipairs({ nt.at, mid }) do
    if d - (along or 0) >= M.VIEW_M then
      if place(nt.side == 'right' and 'cornerR' or 'cornerL', t, d, sideSign * (hwAt(t, d) + 1.5), 180) then n = n + 1 end
    end
  end
  log('I', TAG, ('blind crest into a %s %s at %.0f m: %d signs'):format(tostring(g), tostring(nt.side), nt.at, n))
  return n
end

-- NORMA (10-dic, el usuario tras volcar en el Shakedown de Umeå, km 1,43, a 124 km/h: «no hay valla naranja a los lados
-- del montículo y desde dentro del coche no se aprecia la caída; hay que delimitarla con vallas de red naranja»). En cada
-- cresta, salto o badén que encuentra el relieve (stage.scanRelief), a cada lado donde el terreno de fuera cae más de
-- CREST_DROP_M (en un salto, a los dos lados siempre): la malla naranja por el borde real, de CREST_BEFORE_M antes a
-- CREST_AFTER_M después (y las barreras rojas y blancas solo donde la caída es de verdad, como en las curvas).
-- MARK:crest-nets
M.CREST_DROP_M, M.CREST_BEFORE_M, M.CREST_AFTER_M = 1.0, 25, 30
M.CREST_MODS = { crest = true, bigCrest = true, jump = true, bigJump = true, dip = true }
local crestDone = {}
function M.crestNets(t, at, mod)
  if not (t and at and M.CREST_MODS[mod]) then return 0 end
  local key = tostring(t) .. ':' .. math.floor(at / 30)
  if crestDone[key] then return 0 end
  crestDone[key] = true
  -- (10-dic, el usuario se chocó con vallas en mitad de la calzada a la salida del camino generado: cresta del km 1,89
  -- justo donde acaba el camino del km 1,84-1,89) en el camino generado y sus 40 m de alrededor no hay carretera del
  -- juego y el borde «real» sale de otra calle: ahí delimita el propio camino (pathgen-nets). MARK:crest-not-on-generated
  local function nearGenerated()
    local pg = package.loaded['earthRaid/pathgen']
    if not (pg and pg.centerAt) then return false end
    for _, ds in ipairs({ -40, -20, 0, 20, 40 }) do
      local a2 = math.max(0, math.min(t.total, at + ds))
      local okC, c = pcall(pg.centerAt, t, a2)
      local okG, g = pcall(function() return pg.gapAt and pg.gapAt(t, a2) end)
      if (okC and c) or (okG and g) then return true end
    end
    return false
  end
  if nearGenerated() then log('I', TAG, ('%s at %.0f m: on/near a generated road, no crest nets'):format(tostring(mod), at)) return 0 end
  local both = mod == 'jump' or mod == 'bigJump'
  local n = 0
  for _, sg in ipairs({ 1, -1 }) do
    local hw = hwAt(t, at)
    local drop = math.max(dropOutside(t, at, sg * (hw + 6)), dropOutside(t, at + 15, sg * (hw + 6)))
    if both or drop >= M.CREST_DROP_M then
      n = n + 1
      local tries = 0
      local function go()
        if nearGenerated() then return end   -- (se mira otra vez al montar: el camino se encuentra más tarde)
        if not edgeFences(t, math.max(0, at - M.CREST_BEFORE_M), math.min(t.total, at + M.CREST_AFTER_M), sg, nil) then
          tries = tries + 1
          if tries < 20 then M.later(at, go, t, 2.0) end
        end
      end
      M.later(at, go, t, 0.5)
    end
  end
  if n > 0 then log('I', TAG, ('%s at %.0f m: orange nets on %d side(s)'):format(tostring(mod), at, n)) end
  return n
end
function M.resetCrests() crestDone = {} end

-- avisos de peligro: 1 cartel (precaución), 2 (doble), 3 (dos pares) antes del peligro
function M.cautions(t, hazards, hw)
  for _, h in ipairs(hazards) do
    local lvl = h.level or 1
    local d = math.max(0, h.at - 120)
    M.later(math.max(0, h.at - 220), function()
      local hw1 = hwAt(t, d)
      place('danger', t, d, hw1 + M.SIDE_PAD_M, 180)
      if lvl >= 2 then place('danger', t, d, -(hw1 + M.SIDE_PAD_M), 180) end
      if lvl >= 3 then
        local d2 = math.max(0, h.at - 220)
        local hw2 = hwAt(t, d2)
        place('danger', t, d2, hw2 + M.SIDE_PAD_M, 180)
        place('danger', t, d2, -(hw2 + M.SIDE_PAD_M), 180)
      end
      -- el peligro en sí (carretera abrupta, mal generada): conos grandes amarillos a rayas y cinta amarilla en las dos
      -- cunetas (el amarillo es de peligros y obras; el naranja, del trazado). Nunca sobre la calzada
      for _, sd in ipairs({ 1, -1 }) do
        local hwh = hwAt(t, h.at) + 1.0
        for _, off in ipairs({ -12, -6, 0 }) do place('coneY', t, math.max(0, h.at + off), sd * hwh, 0) end
        place('markY', t, math.max(0, h.at - 10), sd * (hwh + 0.8), 90)
      end
    end)
  end
end

-- público en las curvas más lentas: cinta y rejillas en el exterior, a 10 m
-- zonas de público: al pasar el coche, ánimos (stage.lua llama a M.cheer)
M.crowdZones = {}
function M.cheer(t, along)
  for _, z in ipairs(M.crowdZones) do
    if not z.done and along >= z.at and along < z.at + 60 then
      z.done = true
      local hw = hwAt(t, z.mid or (z.at + 40))
      place('sndCheer', t, z.mid or (z.at + 40), (z.side or 1) * (hw + 9), 0, 0)
    end
  end
end

M.SPECTATOR_FENCES = false
function M.spectators(t, notes)
  local slow = {}
  for _, nt in ipairs(notes) do
    if nt.kind == 'corner' and (nt.grade == 'hairpin' or (type(nt.grade) == 'number' and nt.grade <= 2)) and nt.at > 300 and nt.at < t.total - 300 then
      slow[#slow + 1] = nt
    end
  end
  table.sort(slow, function(a, b) return a.deg > b.deg end)
  local used = 0
  for _, nt in ipairs(slow) do
    if used >= M.SPECTATOR_MAX then break end
    local mid = (nt.at + nt.endAt) / 2
    local sideSign = nt.side == 'right' and -1 or 1
    M.crowdZones[#M.crowdZones + 1] = { at = mid - 30, side = sideSign, mid = mid }
    M.later(nt.at, function()
      -- NORMA (22-nov, el usuario: "vallas mal colocadas en la calzada y confundiendo; todos los objetos alineados y con un
      -- mismo patrón, no formatos diferentes"): el perímetro de público (cinta, mallas, lonas y esquinas, otro formato y
      -- medido desde el eje) queda fuera; en las curvas solo va el patrón único de M.barriers (barreras + malla naranja
      -- sobre el borde real). Se conserva el sonido de público.
      if not M.SPECTATOR_FENCES then place('sndCrowd', t, mid, sideSign * (hwAt(t, mid) + 11), 0, 0) return end
      local hw = hwAt(t, mid)
      -- pegadas al borde para que se vean (18-nov): la cinta a 2,5 m, el perímetro de mallas a 3,5 m y las lonas detrás
      for k = -1, 1 do
        place('specTape', t, mid, sideSign * (hw + 2.5), 0, k * 5 + 2.5, { noCollision = true })
      end
      M.perimeter(t, mid - 7, mid + 7, sideSign * (hw + 3.5), 'grid')
      M.perimeter(t, mid - 15, mid - 7, sideSign * (hw + 3.5), 'tape')
      M.perimeter(t, mid + 7, mid + 15, sideSign * (hw + 3.5), 'tape')
      tarpLine(t, mid, sideSign * (hw + 5.5), 3, 6)
      place('sndCrowd', t, mid, sideSign * (hw + 11), 0, 0)
    end)
    used = used + 1
  end
end

-- Cintas de corte: por cada nodo del grafo de carreteras del juego pegado al trazado, las carreteras que se alejan de
-- él reciben una cinta cruzada a lo ancho, a unos metros del cruce
-- (BeamNG.Earth carga el grafo de carreteras por zonas: stage.lua lo vuelve a llamar en marcha con la ventana por
-- delante del coche; lo ya cortado se recuerda en `doneKeys` hasta el siguiente tramo)
local doneKeys, tapeCount = {}, 0
function M.resetClosures() doneKeys, tapeCount = {}, 0 M.transDone = {} M.transZones = {} M.perimDone = {} M.perimZones = {} M.perimPending = {} M.gapClosed = {} M.gapPending = {} M.lastFencedEnd = nil M.medicQueue = nil M.corridorDone = {} M.brakeDone = {} M.fenceGrid = {} M.escapeSpots = {} props.warmIdx = 1 if M.fenceMemoReset then M.fenceMemoReset() end end
-- Calles que salen de un nodo contando como uno solo los nodos a menos de 3 m (cruces partidos): { nombre = true }, y el
-- nombre canónico del grupo (el menor)
local function farNb(name)
  local ok, mp = pcall(map.getMap)
  local nodes = ok and mp and mp.nodes or {}
  local group, queue, canon = { [name] = true }, { name }, name
  local out = {}
  local qi = 1
  while qi <= #queue and qi < 12 do
    local cur = queue[qi]
    qi = qi + 1
    local cn = nodes[cur]
    for o in pairs(props.neighbors(cur)) do
      local on = nodes[o]
      if on and cn then
        local d = math.sqrt((on.pos.x - cn.pos.x) ^ 2 + (on.pos.y - cn.pos.y) ^ 2)
        if d < 3 then
          if not group[o] then group[o] = true queue[#queue + 1] = o if o < canon then canon = o end end
        else out[o] = true end
      end
    end
  end
  for g in pairs(group) do out[g] = nil end
  return out, canon
end
-- (28-nov, Umeå Sprint: pacas de una zona de escape en mitad del tramo, metro 1.698; el coche se quedó clavado) en un
-- tramo que pasa dos veces por el mismo cruce (bucles, circuitos, superespeciales) la calle «que sigue recto» en una
-- pasada es la del propio tramo en otra. Antes de cerrar una calle (zona de escape o cinta) se mira el trazado ENTERO:
-- si pasa por ella, no se cierra. MARK:closure-on-track
local function onTrackAny(t, x, y, r)
  if not t._samp then
    t._samp = {}
    for d = 0, t.total, 3 do local sx, sy = geo.at(t, d) t._samp[#t._samp + 1] = { sx, sy } end
  end
  local r2 = r * r
  for _, p in ipairs(t._samp) do
    if (p[1] - x) ^ 2 + (p[2] - y) ^ 2 < r2 then return true end
  end
  return false
end
M.onTrackAny = onTrackAny
-- (8-dic, el usuario lo dibujó sobre el cruce de Montecarlo SS15: «las líneas rojas, barreras rojas y blancas; en las
-- flechas, muro de ruedas con flechas») en un cruce donde el tramo gira y otra calle sigue recto, además de cerrar esa
-- calle, el tramo va VALLADO por los dos lados con barreras rojas y blancas por el borde real de la calzada, desde
-- CORRIDOR_BEFORE m antes del cruce hasta CORRIDOR_AFTER m después (sin malla naranja; las bocas de otras calles las
-- cierran sus cortes). Se monta con el grafo de la zona completo, como las vallas de curva. MARK:junction-corridor
M.CORRIDOR_BEFORE, M.CORRIDOR_AFTER = 40, 60
M.AUTO_CORRIDOR = false
M.corridorDone = {}
M.BRAKE_MARKS_M = { 100, 70, 40 }
M.brakeDone = {}
function M.brakeZone(t, along)
  local key = math.floor(along / 20)
  if M.brakeDone[key] then return end
  M.brakeDone[key] = true
  local n = 0
  for _, back in ipairs(M.BRAKE_MARKS_M) do
    local d = along - back
    if d > 20 then
      local hw = hwAt(t, d)
      local dx, dy = geo.dirAt(t, d)
      for _, sg in ipairs({ 1, -1 }) do
        -- (11-dic, el usuario: «una valla naranja en mitad de la carretera; impermisible» y «vallas en mitad del campo sin
        -- sentido») la malla, fuera de toda calzada y pegada a la del tramo: se aparta hasta que sus extremos no la pisan,
        -- y si no hay carretera a menos de 3 m, no se pone. MARK:brake-zone-edge
        local a = api()
        for off = hw + 1.4, hw + 5.0, 0.6 do
          local la, lo = at(t, d, sg * off, 0)
          local gx, gy
          if la and a then gx, gy = a.toGame(la, lo, 0) end
          if gx then
            local clear = not (M.onRoadG(gx, gy, 0.5) or M.onRoadG(gx + dx * 5, gy + dy * 5, 0.3) or M.onRoadG(gx - dx * 5, gy - dy * 5, 0.3))
            if clear then
              if M.onRoadG(gx, gy, 3.0) then
                local it = props.add('meshBarricade', la, lo, dx, dy, 0, { noCollision = true })
                if it then it.closure = true it.roadOk = true n = n + 1 end
              end
              break
            end
          end
        end
      end
    end
  end
  M.brakeMarks = (M.brakeMarks or 0) + n
  return n
end
-- (11-dic 17:23, TSN SS5, el usuario: en el 5:58 «me he vuelto a pasar la salida, porque no hay ningún corte en la
-- carretera: debería haber alpacas cortando la calzada de asfalto y vallas de red naranjas a lo largo del camino de tierra
-- para indicar el camino»; en el 4:25 «me he vuelto a chocar porque no hay señalización de peligro antes de la
-- incorporación a la carretera de asfalto»). Medido en el km 5,0: el tramo deja la carretera del grafo (radio 2,8) y el
-- camino de tierra del grafo va 8-13 m al lado del trazado del KMZ, así que closures() no ve el cruce. Aquí se mira el
-- trazado contra el grafo: donde lo DEJA, pacas cruzadas en la carretera que sigue, malla por el camino y cartel antes;
-- donde ENTRA, cartel de peligro y zona de frenada antes, y cinta en la dirección que no se toma. MARK:road-transitions
M.TRANS_STEP_M, M.TRANS_CHUNK_M = 4, 100
M.TRANS_BALES_AHEAD_M = 10
M.TRANS_MESH_M = 30
M.transDone = {}
-- (13-dic, el usuario, shakedown de Umeå: «al salir del camino que generamos y enlazar con la carretera hay vallas en
-- mitad del cruce y deben estar en las escapatorias de las curvas») en el cruce de una transición (de TRANS_BACK_M antes
-- a TRANS_FWD_M después) ninguna malla, barrera, paca ni bidón a menos de TRANS_CLEAR_M del eje; lo ya puesto ahí se
-- quita, y al entrar en una carretera se pone una malla de frente, al otro lado de ella. MARK:trans-clear
M.TRANS_CLEAR_M, M.TRANS_BACK_M, M.TRANS_FWD_M = 3.8, 25, 20
-- (13-dic, dibujo del usuario sobre la vista cenital: «el cruce, perimetrado por vallas naranjas, y el corte en la
-- carretera de la izquierda») al entrar en una carretera, una línea de mallas a cada lado del trazado desde
-- TRANS_PERIM_BACK_M antes hasta TRANS_PERIM_FWD_M después, a TRANS_PERIM_SIDE_M del borde: siguen la curva y la del
-- lado de la carretera que no se toma la deja cortada. MARK:trans-perimeter
M.TRANS_PERIM_BACK_M, M.TRANS_PERIM_FWD_M, M.TRANS_PERIM_SIDE_M = 70, 90, 2.0
-- (14-dic, el usuario, con dos capturas marcadas: «la entrada al puente perimetrada de esta manera», «una valla en mitad
-- del camino y tres apiladas», «no puede haber vallas en paralelo, siempre en línea perimetrando la calzada e indicando
-- los límites del tramo») UN solo constructor de perímetro para entrar y para salir de una carretera:
--  · sobre una rejilla fija de posiciones (dos transiciones seguidas ya no ponen dos mallas en el mismo sitio);
--  · centrado en el camino generado de verdad (pathgen.centerAt), no en el eje del KMZ;
--  · ninguna malla con el centro o una punta a menos de la calzada + 1 m del trazado (la de dentro de un giro cerrado caía
--    en mitad del camino): esa no se pone;
--  · dentro del perímetro no queda ni entra ninguna otra malla naranja (las de curva, salto o cierre): PERIM_OWN_M;
--  · se detiene donde empieza el pasillo de un puente, que sigue la línea hasta el tablero. MARK:trans-perimeter
M.PERIM_OWN_M = 14
M.perimDone, M.perimZones = {}, {}
function M.inPerim(al)
  for _, z in ipairs(M.perimZones) do if al >= z[1] and al <= z[2] then return true end end
  return false
end
-- (14-dic, SS4 de Suecia, el usuario con captura: «muchas mallas naranjas en mitad de la calzada mal posicionadas…
-- alinéalas bien a la calzada, en línea una tras otra, con sentido y bien ordenadas. No quiero ver nada en mitad de la
-- calzada. Esto es para TODOS los rallies. Las mallas son para perimetrar la calzada, no para estar en mitad de ella»)
-- Dos fallos: 1) esta función se llamaba M.perimeter, como la del perímetro de PÚBLICO de más arriba, y la pisaba: en
-- cada zona de público salían dos filas de malla naranja y ninguna valla de público; ahora es M.transPerimeter.
-- 2) se centraba en el eje del KMZ, que va hasta 5 m al lado de la carretera de verdad: una fila caía en la calzada.
-- Ahora, donde hay carretera del juego, se centra en SU eje, con SU dirección y a su radio + PERIM_ROAD_SIDE_M; donde
-- no la hay, en el camino generado. Y ninguna malla con el centro o una punta sobre una calzada. MARK:trans-perimeter
M.PERIM_ROAD_SIDE_M = 2.2
M.HAIRPIN_DEG, M.HAIRPIN_PERIM_M, M.HAIRPIN_CLOSE_M = 60, 60, 12
M.ARM_USED_M = 300   -- (15-dic) ver MARK:hairpin-arm-used
M.ARM_PATH_M = 160   -- (16-dic) ver MARK:hairpin-arm-path
local function roadGeo(gx, gy)
  local z = core_terrain.getTerrainHeight(vec3(gx, gy, 0)) or 0
  local okR, n1, n2, d = pcall(map.findClosestRoad, vec3(gx, gy, z))
  if not (okR and n1 and n2 and d) then return nil end
  local m = map.getMap()
  local A, B = m and m.nodes[n1], m and m.nodes[n2]
  if not (A and B) then return nil end
  local sx, sy = B.pos.x - A.pos.x, B.pos.y - A.pos.y
  local L2 = sx * sx + sy * sy
  local u = L2 > 0.01 and math.max(0, math.min(1, ((gx - A.pos.x) * sx + (gy - A.pos.y) * sy) / L2)) or 0
  local Ln = math.sqrt(L2)
  return { d = d, r = (A.radius or 2) + ((B.radius or 2) - (A.radius or 2)) * u, x = A.pos.x + sx * u, y = A.pos.y + sy * u,
    dx = Ln > 0.5 and sx / Ln or nil, dy = Ln > 0.5 and sy / Ln or nil }
end
-- (14-dic, segunda captura del SS4: «una está encima de la calzada y la otra demasiado alejada») quedaban así las mallas
-- puestas con el mapa de carreteras de esa zona AÚN SIN CARGAR (se montan por delante del coche): sin carretera a la
-- vista se centraban en el eje del KMZ. Ahora, sin mapa de carreteras no se pone nada: la posición queda pendiente y
-- se reintenta (perimRetry) cada vez que el montaje avanza. Y las centradas en la carretera no pasan por la regla de
-- «sobre el trazado» (el eje del KMZ puede ir por fuera de la calzada, justo donde toca la malla): ya van medidas
-- contra la calzada de verdad.
M.perimPending = {}
M.PERIM_MS = 3
local perimTurn = 0
function M.perimRetry(t)
  local list = {}
  local nowP = os.clock()
  for key, z in pairs(M.perimPending) do if (z[3] or 0) <= nowP then list[#list + 1] = { key, z[1], z[2] } end end
  -- (uno por llamada, en rueda: MARK:perim-ms)
  if #list > 0 then
    table.sort(list, function(x, y) return x[2] < y[2] end)
    perimTurn = (perimTurn or 0) % #list + 1
    local e = list[perimTurn]
    pcall(M.transPerimeter, t, e[2], e[3], true)
  end
  local gl = {}
  for _, g in pairs(M.gapPending or {}) do gl[#gl + 1] = g end
  for _, g in ipairs(gl) do if M.gapClosure then pcall(M.gapClosure, t, g[1], g[2]) end end
end
function M.transPerimeter(t, from, to, retry)
  local a = api()
  if not (a and a.toGame) then return 0 end
  local step = M.MESH_LEN_M + 0.5
  from, to = math.max(8, from), math.min(t.total - 8, to)
  local okB, spans = pcall(function() return require('earthRaid/bridges').alongs(t) end)
  if okB and spans then
    for _, sp in ipairs(spans) do
      if sp.entry > from and sp.entry - sp.corridor < to then to = math.min(to, sp.entry - sp.corridor - 1) end
      if sp.exit > from and sp.exit < to then from = sp.exit + 4 end
    end
  end
  if to - from < step then return 0 end
  local pendKey, pend = math.floor(from) .. ':' .. math.floor(to), false
  if not retry then M.perimZones[#M.perimZones + 1] = { from, to } end
  for _, it in ipairs(retry and {} or props.all()) do
    if it.kind == 'meshBarricade' and it.lat and not it.dead and not it.hidden and not it.escape and not it.userFixed and not it.userLayout then
      local lx, ly = geo.toLocal(t, it.lat, it.lon)
      local okP, al2, lat2 = pcall(geo.projectNear, t, lx, ly, (from + to) / 2, (to - from) / 2 + 80)
      if okP and al2 and al2 >= from - 5 and al2 <= to + 5 and math.abs(lat2 or 99) < M.PERIM_OWN_M then pcall(props.hide, it) end
    end
  end
  local pg = package.loaded['earthRaid/pathgen']
  local n = 0
  -- MARK:perim-ms (14-dic, vigilante: 59 perímetros por encima de 12 ms, hasta 353 ms: 30 mallas de una vez) como mucho
  -- PERIM_MS por llamada; lo que falte queda pendiente y lo sigue perimRetry (un perímetro pendiente por llamada)
  local tmP = hptimer()
  M._perimT = t
  for k = math.ceil(from / step), math.floor(to / step) do
    if M.perimDone[k .. ':1'] and M.perimDone[k .. ':-1'] then goto nextK end
    if tmP:stop() > M.PERIM_MS then pend = true break end
    do
    local al = k * step
    local tdx, tdy = geo.dirAt(t, al)
    local la0, lo0 = at(t, al, 0, 0)
    local kx, ky
    if la0 then kx, ky = a.toGame(la0, lo0, 0) end
    if kx and tdx then
      -- el centro, la dirección y la media anchura: la carretera del juego si el trazado va por ella; si no, el camino
      local cx, cy, dx, dy, half, onRoad = kx, ky, tdx, tdy, nil, false
      local rd = roadGeo(kx, ky)
      local wait = false
      local inGap = pg and pg.gapAt and pg.gapAt(t, al) or false
      if not rd then
        -- sin ninguna carretera a la vista: en mitad de un camino generado es lo normal (va por él); fuera de uno, el
        -- mapa de carreteras de aquí no está cargado: pendiente
        if not inGap then cx, pend, wait = nil, true, true end
      elseif rd.dx and rd.d <= math.max(7, rd.r + 4) then
        local c = rd.dx * tdx + rd.dy * tdy
        if math.abs(c) >= 0.8 then
          cx, cy, onRoad = rd.x, rd.y, true
          dx, dy = rd.dx * (c < 0 and -1 or 1), rd.dy * (c < 0 and -1 or 1)
          half = rd.r + M.PERIM_ROAD_SIDE_M
        else
          cx = nil   -- una carretera que cruza: aquí no va malla
        end
      end
      -- ni carretera ni camino generado aquí: o el mapa de carreteras aún no ha llegado (da una carretera lejana) o no
      -- sabemos por dónde va la calzada. No se pone nada a ciegas: pendiente.
      if cx and not onRoad and not inGap then cx, pend, wait = nil, true, true end
      if cx and not onRoad and pg and pg.bridgeAt and pg.bridgeAt(t, al) then cx = nil end   -- puente, rampa, agua o hielo
      if cx and not onRoad then
        local okC, c = pcall(function() return pg and pg.centerAt and pg.centerAt(t, al) end)
        if okC and c and (c.x - kx) ^ 2 + (c.y - ky) ^ 2 < 36 then cx, cy = c.x, c.y end
        half = math.max(2.5, math.min(hwAt(t, al), 3.5)) + M.TRANS_PERIM_SIDE_M
      end
      for _, sg in ipairs({ 1, -1 }) do
        local key = k .. ':' .. sg
        if tmP:stop() > M.PERIM_MS then pend = true break end
        if wait then
          -- pendiente
        elseif cx and not M.perimDone[key] then
          M.perimDone[key] = true
          local px, py = cx - dy * half * sg, cy + dx * half * sg
          local clear = true
          for _, f in ipairs({ 0, 4.7, -4.7 }) do
            local qx, qy = px + dx * f, py + dy * f
            -- ni sobre una calzada del juego…
            local r2 = roadGeo(qx, qy)
            if (r2 and r2.d < r2.r + 0.6) or (not r2 and not inGap) then clear = false break end
            -- …ni sobre el camino del tramo
            local la3, lo3 = a.toGeo(qx, qy, 0)
            local lx, ly = geo.toLocal(t, la3, lo3)
            local okP, al3, lat3 = pcall(geo.projectNear, t, lx, ly, al, 150)
            if not onRoad and okP and lat3 and math.abs(lat3) < 2.6 then clear = false break end
          end
          if clear then
            local la4, lo4 = a.toGeo(px, py, 0)
            local it = la4 and props.add('meshBarricade', la4, lo4, dx, dy, 0, { noCollision = true, escape = true, pathgen = true, roadChecked = onRoad })
            if it then it.closure, it.roadOk, it.escape = true, true, true n = n + 1 end
          end
        end
      end
    end
    end
    ::nextK::
  end
  -- (sin avance —la carretera aún no ha cargado— se vuelve a mirar a los 2 s, no a cada momento)
  M.perimPending[pendKey] = pend and { from, to, os.clock() + (n > 0 and 0 or 2) } or nil
  if n > 0 or not retry then log('I', TAG, ('perimeter %.0f-%.0f m: %d orange nets%s'):format(from, to, n, pend and ' (part pending: roads not loaded yet)' or '')) end
  return n
end
M.BALE_STEP_M, M.BALE_TOP_DZ, M.BALE_SIDE_GAP_M = 1.35, 1.10, 1.2   -- MARK:bales-touching
M.TRANS_WIDE = { meshBarricade = true, plasticBarrier = true, plasticBarrierW = true, hayBale = true, hayBale2 = true, barrel = true }
M.transZones = {}
function M.inTransZone(al)
  for _, z in ipairs(M.transZones) do if al >= z[1] and al <= z[2] then return true end end
  return false
end
function M.addTransZone(t, al)
  M.transZones[#M.transZones + 1] = { al - M.TRANS_BACK_M, al + M.TRANS_FWD_M }
  local n = 0
  for _, it in ipairs(props.all()) do
    if M.TRANS_WIDE[it.kind] and it.lat and not it.dead and not it.hidden and not it.userFixed and not it.userLayout and not it.escape then
      local lx, ly = geo.toLocal(t, it.lat, it.lon)
      local okP, al2, lat2 = pcall(geo.projectNear, t, lx, ly, al, 150)
      if okP and al2 and lat2 and al2 >= al - M.TRANS_BACK_M and al2 <= al + M.TRANS_FWD_M and math.abs(lat2) < M.TRANS_CLEAR_M + 1.5 then
        pcall(props.hide, it)
        n = n + 1
      end
    end
  end
  if n > 0 then log('I', TAG, ('road transition at %.0f m: %d objects taken out of the junction'):format(al, n)) end
end
local function nearRoad(gx, gy)
  local z = core_terrain.getTerrainHeight(vec3(gx, gy, 0)) or 0
  local n1, n2, d = map.findClosestRoad(vec3(gx, gy, z))
  if not (n1 and n2 and d) then return nil end
  local m = map.getMap()
  local A, B = m.nodes[n1], m.nodes[n2]
  if not (A and B) then return nil end
  return d, math.max(A.radius or 2, B.radius or 2), A, B
end
local function gpt(t, al)
  local a = api()
  local x, y = geo.at(t, al)
  local la, lo = geo.toGeo(t, x, y)
  local gx, gy = a.toGame(la, lo, 0)
  return gx, gy
end
-- la dirección de la carretera A-B en el sentido más parecido a (dx, dy)
local function roadDir(A, B, dx, dy)
  local sx, sy = B.pos.x - A.pos.x, B.pos.y - A.pos.y
  local L = math.sqrt(sx * sx + sy * sy)
  if L < 0.5 then return nil end
  sx, sy = sx / L, sy / L
  if sx * dx + sy * dy < 0 then sx, sy = -sx, -sy end
  return sx, sy
end
-- (14-dic, el usuario, SS4 de Suecia: «sigo sin ver la curva señalizada ni el corte en la vía») el camino generado sale
-- de un camino del mapa de radio 1,8 m, y las transiciones solo miraban carreteras de 2,2 m o más: ni perímetro ni
-- corte. Donde un camino generado deja una carretera (o entra en otra), sea del ancho que sea, la carretera que sigue
-- se corta con cinta roja y blanca a GAP_CLOSE_M, si de verdad sigue y no es la del tramo. MARK:gap-closure
M.GAP_CLOSE_M = 14
M.gapClosed, M.gapPending = {}, {}
function M.gapClosure(t, al, isJoin)
  local key = (isJoin and 'J' or 'L') .. math.floor(al / 20)
  if M.gapClosed[key] then return 0 end
  local m = map and map.getMap and map.getMap()
  if not (m and m.nodes) then return 0 end
  local sgn = isJoin and 1 or -1            -- la carretera queda detrás (salida) o delante (entrada) del punto
  -- el último punto del tramo que va sobre la carretera
  local base, sawRoad
  for k = 2, 44, 3 do
    local x, y = gpt(t, al + sgn * k)
    if x then
      local z = core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0
      local okR, n1, n2, d = pcall(map.findClosestRoad, vec3(x, y, z))
      if okR and n1 and n2 and d and m.nodes[n1] and m.nodes[n2] then
        sawRoad = true
        if d <= math.max(m.nodes[n1].radius or 2, m.nodes[n2].radius or 2) + 1.5 then base = { n1 = n1, n2 = n2, al = al + sgn * k } break end
      end
    end
  end
  -- el mapa de carreteras aún no está: queda pendiente y se reintenta según avanza el montaje (perimRetry)
  if not sawRoad then M.gapPending[key] = { al, isJoin } return 0 end
  M.gapClosed[key] = true
  M.gapPending[key] = nil
  local n = 0
  if base then
    local dx, dy = geo.dirAt(t, base.al)
    -- hacia dónde sigue la carretera que no se toma: en el sentido de marcha al salir, en el contrario al entrar.
    -- Se recorre el grafo nodo a nodo (la carretera hace curva: en línea recta se perdía a los 8 m)
    local dirx, diry = -sgn * dx, -sgn * dy
    local A, B = m.nodes[base.n1], m.nodes[base.n2]
    local cur, prev = base.n1, base.n2
    if (B.pos.x - A.pos.x) * dirx + (B.pos.y - A.pos.y) * diry > 0 then cur, prev = base.n2, base.n1 end
    local dist = 0
    for _ = 1, 120 do
      local c = m.nodes[cur]
      if not c then break end
      if dist >= M.GAP_CLOSE_M then
        local la3, lo3 = api().toGeo(c.pos.x, c.pos.y, 0)
        local lx, ly = geo.toLocal(t, la3, lo3)
        local okJ, _, latT = pcall(geo.projectNear, t, lx, ly, al, 400)
        local r2 = c.radius or 2
        if okJ and latT and math.abs(latT) > r2 + 3 then
          local half = r2 + 0.5
          local kind = half * 2 <= 6 and 'tape6' or half * 2 <= 8 and 'tape' or 'tape10'
          local px, py = -diry, dirx
          local la4, lo4 = api().toGeo(c.pos.x + px * half, c.pos.y + py * half, 0)
          local it = la4 and props.add(kind, la4, lo4, px, py, 0, { noCollision = false })
          if it then it.closure, it.roadOk = true, true n = n + 1 end
          break
        end
      end
      local best, bc, bl, bvx, bvy
      for nid in pairs(c.links or {}) do
        local q = nid ~= prev and m.nodes[nid]
        if q then
          local vx, vy = q.pos.x - c.pos.x, q.pos.y - c.pos.y
          local L = math.sqrt(vx * vx + vy * vy)
          if L > 0.01 then
            local cs = (vx * dirx + vy * diry) / L
            if not bc or cs > bc then best, bc, bl, bvx, bvy = nid, cs, L, vx / L, vy / L end
          end
        end
      end
      if not best or bc < -0.2 then break end
      dist, dirx, diry, prev, cur = dist + bl, bvx, bvy, cur, best
      if dist > 80 then break end
    end
  end
  log('I', TAG, ('generated path %s the road at %.0f m: %d road(s) closed'):format(isJoin and 'joins' or 'leaves', al, n))
  return n
end
-- una fila de pacas cruzando la carretera en (cx, cy), perpendicular a (rx, ry), de borde a borde
local function balesAcross(cx, cy, rx, ry, r)
  local a = api()
  local px, py = -ry, rx
  local n, w = 0, (r or 3) + 0.4
  local k = math.max(3, math.ceil(2 * w / 1.25))
  for i = 0, k - 1 do
    local off = -w + (i + 0.5) * (2 * w / k)
    local la, lo = a.toGeo(cx + px * off, cy + py * off, 0)
    if la then
      local it = props.add(i % 2 == 0 and 'hayBale2' or 'hayBale', la, lo, px, py, 0)
      if it then it.closure, it.roadOk, it.edgeOk = true, true, true n = n + 1 end
    end
  end
  return n
end
-- malla naranja a los dos lados del camino del tramo, fuera de toda calzada del grafo
local function meshAlong(t, from, to)
  local n = 0
  for al = from + 5, to, M.MESH_LEN_M do
    local hw = math.min(hwAt(t, al), 2.5)
    local dx, dy = geo.dirAt(t, al)
    for _, sg in ipairs({ 1, -1 }) do
      local la, lo = at(t, al, sg * (hw + 1.5), 0)
      local a = api()
      local gx, gy
      if la and a then gx, gy = a.toGame(la, lo, 0) end
      if gx and not (M.onRoadG(gx, gy, 0.5) or M.onRoadG(gx + dx * 5, gy + dy * 5, 0.3) or M.onRoadG(gx - dx * 5, gy - dy * 5, 0.3)) then
        local it = props.add('meshBarricade', la, lo, dx, dy, 0, { noCollision = true })
        if it then it.closure, it.roadOk = true, true n = n + 1 end
      end
    end
  end
  return n
end
function M.roadTransitions(t, from, to)
  if not (api() and map and map.findClosestRoad) then return 0 end
  pcall(M.perimRetry, t)   -- MARK:trans-perimeter
  local S = {}
  for al = math.max(0, from), math.min(t.total, to), M.TRANS_STEP_M do
    local gx, gy = gpt(t, al)
    if gx then
      local d, r, A, B = nearRoad(gx, gy)
      S[#S + 1] = { al = al, x = gx, y = gy, d = d or 99, r = r or 2, A = A, B = B }
    end
  end
  -- (14-dic, el usuario, horquilla del final del SS4 de Suecia, con captura marcada: «no hay cortes en los caminos ni
  -- mallas naranjas avisando de la curva cerrada») un giro cerrado por carretera (HAIRPIN_DEG o más en ~25 m: una
  -- horquilla o un cruce donde se cambia de carretera) lleva el mismo perímetro de mallas que una transición, de
  -- HAIRPIN_PERIM_M antes a HAIRPIN_PERIM_M después. MARK:hairpin-perimeter
  for i = 4, #S - 3 do
    local p, q, c = S[i - 3], S[i + 3], S[i]
    local ax, ay, bx, by = c.x - p.x, c.y - p.y, q.x - c.x, q.y - c.y
    local la, lb = math.sqrt(ax * ax + ay * ay), math.sqrt(bx * bx + by * by)
    if la > 2 and lb > 2 and c.d <= c.r + 1.5 then
      local ang = math.deg(math.acos(math.max(-1, math.min(1, (ax * bx + ay * by) / (la * lb)))))
      local key = 'H' .. math.floor(c.al / 80)
      if ang >= M.HAIRPIN_DEG and not M.transDone[key] then
        M.transDone[key] = true
        local okP, nP = pcall(M.transPerimeter, t, c.al - M.HAIRPIN_PERIM_M, c.al + M.HAIRPIN_PERIM_M)
        -- (14-dic, el usuario: «el giro cerrado hay que señalizarlo y cortar las vías para no confundir al piloto») las
        -- carreteras que no se toman: la que sigue de frente según se llega y la que viene de cara a la salida. Cinta
        -- roja y blanca cruzándolas, a HAIRPIN_CLOSE_M del giro, si de verdad hay carretera y no es la del tramo.
        local nC = 0
        -- (15-dic, el usuario en Montecarlo SS15: «cintas de corte de carril en mitad de la carretera», dos, km 10-11)
        -- la rama «que no se toma» era la del propio tramo (el KML va apartado de la calzada y la medida lateral no lo
        -- ve). Ahora no se corta ninguna carretera cuyo tramo del grafo use el trazado a ±ARM_USED_M. MARK:hairpin-arm-used
        local used = {}
        local function ek(A, B)
          local a = math.floor(A.pos.x) .. ',' .. math.floor(A.pos.y)
          local b = math.floor(B.pos.x) .. ',' .. math.floor(B.pos.y)
          return a < b and (a .. '|' .. b) or (b .. '|' .. a)
        end
        for al2 = math.max(0, c.al - M.ARM_USED_M), math.min(t.total, c.al + M.ARM_USED_M), 6 do
          local x2, y2 = gpt(t, al2)
          if x2 then
            local d3, r3, A3, B3 = nearRoad(x2, y2)
            if d3 and A3 and B3 and d3 <= r3 + 4 then used[ek(A3, B3)] = true end
          end
        end
        -- (16-dic, el usuario, SS15 km 10,5 y 10,6, otra vez con capturas: «sigue habiendo cintas de cortes en las
        -- curvas») el KML va hasta 12 m por dentro de la horquilla y la medida desde el KML no veía la carretera del
        -- tramo. Ahora también se marca como usada toda carretera del camino del grafo (map.getPath) entre el trazado
        -- ARM_PATH_M antes y ARM_PATH_M después del giro: es la que el coche recorre de verdad. MARK:hairpin-arm-path
        pcall(function()
          local function nodeAt(al3)
            local x3, y3 = gpt(t, al3)
            if not x3 then return nil end
            local z3 = core_terrain.getTerrainHeight(vec3(x3, y3, 0)) or 0
            return (map.findClosestRoad(vec3(x3, y3, z3)))
          end
          local na = nodeAt(math.max(0, c.al - M.ARM_PATH_M))
          local nb = nodeAt(math.min(t.total, c.al + M.ARM_PATH_M))
          local path = na and nb and na ~= nb and map.getPath(na, nb)
          if path then
            local m = map.getMap()
            for k = 1, #path - 1 do
              local A4, B4 = m.nodes[path[k] ], m.nodes[path[k + 1] ]
              if A4 and B4 then used[ek(A4, B4)] = true end
            end
          end
        end)
        local function closeArm(hx, hy)
          local cx, cy = c.x + hx * M.HAIRPIN_CLOSE_M, c.y + hy * M.HAIRPIN_CLOSE_M
          local d2, r2, A2, B2 = nearRoad(cx, cy)
          if not (d2 and A2 and B2 and d2 < r2 + 1) then return end
          if used[ek(A2, B2)] then return end   -- MARK:hairpin-arm-used
          local rx, ry = roadDir(A2, B2, hx, hy)
          if not rx or rx * hx + ry * hy < 0.6 then return end   -- esa carretera no va en esa dirección
          local la3, lo3 = api().toGeo(cx, cy, 0)
          local lx, ly = geo.toLocal(t, la3, lo3)
          local okJ, _, latT = pcall(geo.project, t, lx, ly, 1, 0, #t.pts)
          if not (okJ and latT and math.abs(latT) > (r2 or 3) + 2.5) then return end   -- es la del tramo
          local half = (r2 or 3) + 0.5
          local kind = half * 2 <= 6 and 'tape6' or half * 2 <= 8 and 'tape' or 'tape10'
          local px, py = -ry, rx
          local la4, lo4 = api().toGeo(cx + px * half, cy + py * half, 0)
          local it = la4 and props.add(kind, la4, lo4, px, py, 0, { noCollision = false })
          if it then it.closure, it.roadOk = true, true nC = nC + 1 end
        end
        pcall(closeArm, ax / la, ay / la)
        pcall(closeArm, -bx / lb, -by / lb)
        log('I', TAG, ('sharp turn at %.0f m (%.0f deg): perimeter, %s nets, %d roads closed'):format(c.al, ang, tostring(okP and nP), nC))
      end
    end
  end
  local made = 0
  -- (15-dic, el usuario en Montecarlo SS15, km 1,1: «¿qué hacen estas pacas en mitad de la curva?») en un tramo sin camino
  -- generado (no marcado en pathgen) el coche va siempre por carretera: si el trazado se aparta de toda carretera es un
  -- desajuste del KML con el grafo de Earth, no una salida a un camino. Ni pacas, ni perímetro de mallas, ni cartel.
  -- MARK:trans-only-pathgen
  local genPath = true
  pcall(function()
    local stg, pg = package.loaded['earthRaid/stage'], package.loaded['earthRaid/pathgen']
    local st = stg and ((stg.state and stg.state()) or stg.last)
    if st and st.eventId and pg and pg.marked then genPath = pg.FORCE == true or pg.marked(st.eventId, st.stageId) == true end
  end)
  for i = 3, #S - 7 do
    -- (medido en el km 5,0: en el punto de salida la carretera más cercana ya es el camino de tierra, radio 1,8; la de
    -- referencia es la de los dos puntos anteriores, y "fuera" es a más de 6 m de toda carretera)
    local p0, p1, q = S[i - 2], S[i - 1], S[i]
    local onPrev = p0.d <= p0.r + 1.5 and p1.d <= p1.r + 1.5 and math.min(p0.r, p1.r) >= 2.2
    local offNext = S[i + 5].d > 6 and S[i + 7].d > 6   -- el trazado se aparta poco a poco: 20-28 m después
    local offPrev = (S[i - 6] or S[1]).d > 6 and (S[i - 4] or S[1]).d > 6
    local onNext = S[i + 1].d <= S[i + 1].r + 1.5 and S[i + 2].d <= S[i + 2].r + 1.5 and math.min(S[i + 1].r, S[i + 2].r) >= 2.2
    local key = math.floor(p1.al / 30)
    if not genPath then M.transDone['L' .. key], M.transDone['J' .. key] = true, true end   -- MARK:trans-only-pathgen
    -- (12-dic, río del SS5: el KMZ se sale de la carretera y cruza el río en línea recta mientras la carretera da la
    -- vuelta por el puente a 30 m; se cortaba con pacas la carretera buena) si el trazado vuelve a una carretera de
    -- asfalto en los 200 m siguientes, no es una salida a un camino: es un atajo del KMZ, y no se toca. MARK:trans-shortcut
    local function rejoins(al0)
      for al2 = al0 + 40, math.min(t.total, al0 + 200), 8 do
        local x2, y2 = gpt(t, al2)
        if x2 then
          local d2, r2, A2, B2 = nearRoad(x2, y2)
          if d2 and d2 <= r2 + 1.5 and math.min(A2.radius or 0, B2.radius or 0) >= 2.2 then return true end
        end
      end
      return false
    end
    if onPrev and offNext and not M.transDone['L' .. key] and rejoins(p1.al) then M.transDone['L' .. key] = true end
    if onPrev and offNext and not M.transDone['L' .. key] then
      -- el tramo DEJA la carretera (la de radio 2,2 o más: asfalto; un camino del grafo no se corta)
      M.transDone['L' .. key] = true
      pcall(M.addTransZone, t, p1.al)   -- MARK:trans-clear
      local tdx, tdy = p1.x - p0.x, p1.y - p0.y
      local rx, ry = roadDir(p1.A, p1.B, tdx, tdy)
      if rx then
        -- la carretera sigue: pacas 10 m más allá, en su eje
        local cx, cy = p1.x + rx * M.TRANS_BALES_AHEAD_M, p1.y + ry * M.TRANS_BALES_AHEAD_M
        local d2, r2, A2, B2 = nearRoad(cx, cy)
        if d2 and d2 < r2 + 1 then
          local sx, sy = B2.pos.x - A2.pos.x, B2.pos.y - A2.pos.y
          local L2 = sx * sx + sy * sy
          local u = L2 > 0.01 and ((cx - A2.pos.x) * sx + (cy - A2.pos.y) * sy) / L2 or 0
          cx, cy = A2.pos.x + sx * u, A2.pos.y + sy * u
          -- y nunca sobre el propio tramo (si el camino sale muy cerrado)
          local la3, lo3 = api().toGeo(cx, cy, 0)
          local lx, ly = geo.toLocal(t, la3, lo3)
          local _, latT = geo.project(t, lx, ly, 1, 0, #t.pts)
          -- (12-dic, el puente del SS5: «una alpaca en mitad del camino cortando el paso») las pacas solo en la carretera
          -- que NO se toma: la que sigue tiene que apartarse más de 30° del camino del tramo, y las pacas no pueden caer
          -- sobre el camino de tierra que sí se toma (el del grafo más cercano al trazado 20-40 m después).
          local fx, fy = S[i + 5].x - p1.x, S[i + 5].y - p1.y
          local fl = math.sqrt(fx * fx + fy * fy)
          local apart = fl > 1 and (fx * rx + fy * ry) / fl < math.cos(math.rad(30))
          local onTaken = false
          for _, j in ipairs({ i + 5, i + 7, i + 9 }) do
            local sj = S[j]
            if sj and sj.A and sj.B and sj.d < 15 then
              local ax, ay = sj.A.pos.x, sj.A.pos.y
              local bx, by = sj.B.pos.x - ax, sj.B.pos.y - ay
              local L3 = bx * bx + by * by
              local u3 = L3 > 0.01 and math.max(0, math.min(1, ((cx - ax) * bx + (cy - ay) * by) / L3)) or 0
              local ddx, ddy = cx - (ax + bx * u3), cy - (ay + by * u3)
              if math.min(sj.A.radius or 3, sj.B.radius or 3) < 2.2 and ddx * ddx + ddy * ddy < 4.0 ^ 2 then onTaken = true end
            end
          end
          if latT and math.abs(latT) > 6 and apart and not onTaken then
            made = made + balesAcross(cx, cy, rx, ry, r2)
          end
        end
      end
      do local okP, nP = pcall(M.transPerimeter, t, p1.al - M.TRANS_PERIM_BACK_M, p1.al + M.TRANS_PERIM_FWD_M) if okP and nP then made = made + nP else log('W', TAG, 'perimeter: ' .. tostring(nP)) end end   -- MARK:trans-perimeter (antes: meshAlong, 30 m)
      local da = math.max(0, p1.al - 100)
      if place('danger', t, da, hwAt(t, da) + M.SIDE_PAD_M, 180) then made = made + 1 end
      log('I', TAG, ('road transition: leaves the road at %.0f m'):format(p1.al))
    elseif offPrev and onNext and not M.transDone['J' .. key] and (function()
        -- el mismo atajo visto desde el otro lado: venía por asfalto hace menos de 200 m (MARK:trans-shortcut)
        local al0 = S[i + 1].al
        for al2 = math.max(0, al0 - 200), al0 - 40, 8 do
          local x2, y2 = gpt(t, al2)
          if x2 then
            local d2, r2, A2, B2 = nearRoad(x2, y2)
            if d2 and d2 <= r2 + 1.5 and math.min(A2.radius or 0, B2.radius or 0) >= 2.2 then M.transDone['J' .. key] = true return false end
          end
        end
        return true
      end)() then
      -- el tramo ENTRA en la carretera
      M.transDone['J' .. key] = true
      q = S[i + 1]
      pcall(M.addTransZone, t, q.al)   -- MARK:trans-clear
      -- el perímetro del cruce (MARK:trans-perimeter)
      do local okP, nP = pcall(M.transPerimeter, t, q.al - M.TRANS_PERIM_BACK_M, q.al + M.TRANS_PERIM_FWD_M) if okP and nP then made = made + nP else log('W', TAG, 'perimeter: ' .. tostring(nP)) end end
      local da = math.max(0, q.al - 100)
      if place('danger', t, da, hwAt(t, da) + M.SIDE_PAD_M, 180) then made = made + 1 end
      pcall(M.brakeZone, t, q.al)
      -- la dirección que no se toma: cinta roja y blanca a 8 m, cruzando la carretera
      local tdx, tdy = S[i + 3].x - q.x, S[i + 3].y - q.y
      local rx, ry = roadDir(q.A, q.B, tdx, tdy)
      if rx then
        local cx, cy = q.x - rx * 8, q.y - ry * 8
        local d2, r2 = nearRoad(cx, cy)
        local la3, lo3 = api().toGeo(cx, cy, 0)
        local lx, ly = geo.toLocal(t, la3, lo3)
        local _, latT = geo.project(t, lx, ly, 1, 0, #t.pts)
        if d2 and d2 < r2 + 1 and latT and math.abs(latT) > 4 then
          local half = (r2 or 3) + 0.5
          local kind = half * 2 <= 6 and 'tape6' or half * 2 <= 8 and 'tape' or 'tape10'
          local px, py = -ry, rx
          local la4, lo4 = api().toGeo(cx + px * half, cy + py * half, 0)
          local it = la4 and props.add(kind, la4, lo4, px, py, 0, { noCollision = false })
          if it then it.closure, it.roadOk = true, true made = made + 1 end
        end
      end
      log('I', TAG, ('road transition: joins a road at %.0f m'):format(q.al))
    end
  end
  return made
end
function M.scheduleTransitions(t)
  if M.dry then return end
  if not (M.surface == 'gravel' or M.surface == 'snow' or M.surface == 'mixed') then return end
  for c = 0, t.total, M.TRANS_CHUNK_M / 2 do
    M.later(c, function() pcall(M.roadTransitions, t, c - M.TRANS_CHUNK_M / 2, c + M.TRANS_CHUNK_M / 2 + 24) end, t, 2.0)
  end
end
-- (12-dic, TSN SS5, el usuario: «hay sitios con demasiadas redes de malla naranja, pero demasiadas; algunas en mitad de la
-- pista y desplazadas sin seguir un orden de distancias ni separación; no se cumple la norma de no poner dos vallas
-- paralelas: han de estar alineadas y no poner de más»). NORMA para todos los tramos, en un solo sitio por el que pasa
-- todo lo automático (props.add):
--  1) ninguna valla, barrera, malla, cinta, paca o bidón con el centro o un extremo sobre el trazado del tramo (menos de
--     min(semiancho, 2,2) + 0,3 m del eje);
--  2) una malla no se pone si ya hay otra a menos de 2,5 m, ni si hay otra casi paralela (|cos| > 0,8) a menos de 6 m que
--     no esté en su misma línea (desfase lateral > 0,8 m): eso son dos vallas paralelas, una de sobra;
--  3) una malla no se pone pegada detrás de una fila de barreras (a menos de 3 m de una barrera y casi paralela).
-- MARK:track-guard
-- (12-dic, rendimiento) proyección rápida sobre el trazado: primero cada 10 puntos y luego afinando alrededor (la guardia
-- y las piezas de borde proyectaban sobre TODO el trazado, 3 veces por pieza). MARK:fast-project
function M.fastProject(t, x, y)
  local P = t.pts
  local n = #P
  if n < 30 then return geo.project(t, x, y, 1, 0, n) end
  local best, bi = 1e18, 1
  for i = 1, n, 10 do
    local d2 = (P[i][1] - x) ^ 2 + (P[i][2] - y) ^ 2
    if d2 < best then best, bi = d2, i end
  end
  return geo.project(t, x, y, bi, 15, 15)
end
M.GRAVEL_GATE, M.MESH_BEHIND_BARRIERS = false, false
M.GUARD_FAR_M = 12
M.GUARD_KINDS = { plasticBarrier = 0.8, plasticBarrierW = 0.8, meshBarricade = 5, tape = 4, tape6 = 3, tape10 = 5,
  hayBale = 0.6, hayBale2 = 0.6, barrel = 0.3 }
M.MESH_NEAR_M, M.MESH_PAR_M, M.MESH_PAR_COS, M.MESH_LINE_M, M.MESH_BEHIND_M = 2.5, 6.0, 0.8, 0.8, 3.0
local guardGrid
local function gkey(x, y) return math.floor(x / 6) .. ',' .. math.floor(y / 6) end
local function gnear(x, y, fn)
  local cx, cy = math.floor(x / 6), math.floor(y / 6)
  for i = -1, 1 do for j = -1, 1 do
    local c = guardGrid[(cx + i) .. ',' .. (cy + j)]
    if c then for _, e in ipairs(c) do if fn(e) then return true end end end
  end end
  return false
end
function M.installGuard(t)
  guardGrid = {}
  props.trackGuard = function(kind, lat, lon, dx, dy, yaw, opts)
    local half = M.GUARD_KINDS[kind]
    if not half or not t or not t.pts then return false end
    local a = api()
    if not a then return false end
    local gx, gy = a.toGame(lat, lon, 0)
    if not gx then return false end
    -- el eje largo de la pieza es la dirección con la que se pone (barreras a yaw 90: su largo X queda sobre esa dirección)
    local ux, uy = dx or 1, dy or 0
    local L = math.sqrt(ux * ux + uy * uy)
    if L < 1e-6 then ux, uy = 1, 0 else ux, uy = ux / L, uy / L end
    -- 1) sobre el trazado
    for _, f in ipairs({ 0, 0.85, -0.85 }) do
      local la3, lo3 = a.toGeo(gx + ux * half * f, gy + uy * half * f, 0)
      if la3 then
        local lx, ly = geo.toLocal(t, la3, lo3)
        local al, lat3 = M.fastProject(t, lx, ly)
        if f == 0 and al and kind == 'meshBarricade' and not (opts and opts.escape) and M.inPerim(al) and math.abs(lat3 or 99) < M.PERIM_OWN_M then return true end   -- MARK:trans-perimeter
        local lim = math.min(hwAt(t, al or 0), 2.2) + 0.3
        if al and M.TRANS_WIDE[kind] and not (opts and opts.escape) and M.inTransZone(al) then lim = M.TRANS_CLEAR_M end   -- MARK:trans-clear
        if al and lat3 and al > 5 and al < t.total - 5 and math.abs(lat3) < lim and not (opts and opts.roadChecked) then
          M.guardOnTrack = (M.guardOnTrack or 0) + 1
          return true
        end
      end
    end
    local isMesh = kind == 'meshBarricade'
    -- (14-dic, norma para TODOS los rallies: «las mallas son para perimetrar la calzada, no para estar en mitad de
    -- ella») ninguna malla naranja automática con el centro o una punta sobre una calzada del juego. MARK:mesh-off-road
    if isMesh and not (opts and (opts.user or opts.userFixed)) then
      for _, f in ipairs({ 0, 0.9, -0.9 }) do
        local r2 = roadGeo(gx + ux * half * f, gy + uy * half * f)
        if r2 and r2.d < r2.r + 0.3 then M.guardOnRoad = (M.guardOnRoad or 0) + 1 return true end
      end
    end
    -- 5) (12-dic, río del SS5: «se están generando objetos fuera de la calzada», barreras y mallas en mitad del campo
    --    porque el KMZ cruza el río y la carretera va por el puente a 30 m) nada que delimite a más de 12 m de toda
    --    carretera del juego, salvo en los caminos que genera el mod (pathgen). MARK:guard-far-from-road
    if not (opts and opts.pathgen) then
      local okR, n1, _, dd = pcall(props.nearestRoad, gx, gy, core_terrain.getTerrainHeight(vec3(gx, gy, 0)) or 0, 30)
      if okR and (not n1 or (dd and dd > M.GUARD_FAR_M)) then M.guardFar = (M.guardFar or 0) + 1 return true end
    end
    -- 4) (12-dic, «algunas aparecen junto a quitamiedos o muros, donde no se deberían colocar») malla o barrera con un
    --    quitamiedos del juego a menos de 4 m, o con algo sólido entre el borde de la calzada y ella: sobra
    if isMesh or kind:find('^plasticBarrier') then
      if M.railNear and M.railNear(gx, gy, nil, 4) then M.guardSolid = (M.guardSolid or 0) + 1 return true end
      local la3, lo3 = a.toGeo(gx, gy, 0)
      local lx, ly = geo.toLocal(t, la3, lo3)
      local al, lat3 = M.fastProject(t, lx, ly)
      if al and lat3 and lat3 > 0.5 and castRayStatic then
        -- el punto del borde de la calzada del lado de la pieza (project da la distancia sin signo)
        local hw = math.min(hwAt(t, al), 3)
        local cxl, cyl = geo.at(t, al)
        local vx, vy = lx - cxl, ly - cyl
        local vl = math.sqrt(vx * vx + vy * vy)
        local ex, ey
        if vl > 0.3 then
          local ela, elo = geo.toGeo(t, cxl + vx / vl * hw, cyl + vy / vl * hw)
          ex, ey = a.toGame(ela, elo, 0)
        end
        if ex then
          local ez = core_terrain.getTerrainHeight(vec3(ex, ey, 0)) or 0
          local rx, ry = gx - ex, gy - ey
          local rl = math.sqrt(rx * rx + ry * ry)
          if rl > 0.3 then
            local okR, dist = pcall(castRayStatic, vec3(ex, ey, ez + 0.7), vec3(rx / rl, ry / rl, 0), rl + 0.5)
            if okR and dist and dist < rl - 0.3 then M.guardSolid = (M.guardSolid or 0) + 1 return true end
          end
        end
      end
    end
    if isMesh then
      local bad = gnear(gx, gy, function(e)
        local ex, ey = gx - e.x, gy - e.y
        local d2 = ex * ex + ey * ey
        local cosA = math.abs(ux * e.ux + uy * e.uy)
        if e.mesh then
          if d2 < M.MESH_NEAR_M ^ 2 then return true end
          if d2 < M.MESH_PAR_M ^ 2 and cosA > M.MESH_PAR_COS then
            local off = math.abs(ex * -e.uy + ey * e.ux)   -- desfase perpendicular a la otra malla
            if off > M.MESH_LINE_M then return true end
          end
        elseif e.barrier and d2 < M.MESH_BEHIND_M ^ 2 and cosA > M.MESH_PAR_COS then
          return true
        end
        return false
      end)
      if bad then M.guardMesh = (M.guardMesh or 0) + 1 return true end
    end
    local k = gkey(gx, gy)
    guardGrid[k] = guardGrid[k] or {}
    table.insert(guardGrid[k], { x = gx, y = gy, ux = ux, uy = uy, mesh = isMesh, barrier = kind:find('^plasticBarrier') ~= nil })
    return false
  end
end
function M.removeGuard() props.trackGuard = nil guardGrid = nil end
function M.junctionCorridor(t, along, copts)
  local key = math.floor(along / 20)
  if M.corridorDone[key] then return end
  M.corridorDone[key] = true
  local from, to = math.max(0, along - M.CORRIDOR_BEFORE), math.min(t.total, along + M.CORRIDOR_AFTER)
  for _, sideSign in ipairs({ 1, -1 }) do
    local tries, lastV = 0, nil
    local function fences()
      local ready = M.dry
      if not ready then
        local a = api()
        local pl, po = a.position()
        local la, lo = at(t, along, 0, 0)
        local ix = props.roadIndex()
        local near = pl and la and ((po - lo) * 111195 * math.cos(math.rad(la))) ^ 2 + ((pl - la) * 111195) ^ 2 < M.FENCE_NEAR_M ^ 2
        local v = ix and ix.version
        ready = near and v ~= nil and v == lastV
        lastV = near and v or nil
      end
      if not ready then M.later(along, fences, t, 2.0) return end
      if not edgeFences(t, from, to, sideSign, (copts and copts.mesh) and { meshOnly = true } or { noMesh = true }) then
        tries = tries + 1
        if tries < 45 then M.later(along, fences, t, 2.0) end
      end
    end
    M.later(along, fences, t, 0.5)
  end
end

M.USER_CLOSED_M = 20
-- (10-dic, Córdoba SS4, pueblo de Espiel: 6 de 22 cruces sin cortar y el usuario no sabía por dónde tirar) MARK:town-closures
-- 1) el nodo del cruce vale hasta a 10 m del trazado (en el pueblo el KMZ va hasta 9 m desplazado; antes 8);
-- 2) si una calle va «hacia fuera» se mide 30 m calle adentro siguiendo el grafo, no en el nodo vecino: en el pueblo los
--    nodos están a 5-15 m y el vecino aún quedaba a menos de 12 m del trazado (se daba por la propia carretera del tramo);
-- 3) una calle que no se pudo cortar se vuelve a probar en los repasos siguientes (antes quedaba como hecha para siempre);
-- 4) en un cruce donde el tramo gira y no hay calle que siga recto, flecha de dirección igualmente (antes solo con calle recta).
M.JUNCTION_LAT_M = 10
M.FINISH_JUNCTION_LAT_M = 30
M.SIDE_PROBE_M = 30
M.TAPE_TRIES = 6
M.tapeTries = {}
local function sideProbe(m, a, t, nodeName, firstName)
  -- sigue la calle desde firstName alejándose de nodeName; devuelve el punto (local) a ~SIDE_PROBE_M y el largo recorrido
  local prev, cur, len = nodeName, firstName, 0
  local nodes = m.nodes
  local p0 = nodes[nodeName] and nodes[nodeName].pos
  for _ = 1, 12 do
    local cn, pn = nodes[cur], nodes[prev]
    if not (cn and pn) then break end
    len = len + math.sqrt((cn.pos.x - pn.pos.x) ^ 2 + (cn.pos.y - pn.pos.y) ^ 2)
    if len >= M.SIDE_PROBE_M then break end
    local dx, dy = cn.pos.x - pn.pos.x, cn.pos.y - pn.pos.y
    local best, bd = nil, 0.3
    for o in pairs(props.neighbors(cur)) do
      local on = nodes[o]
      if on and o ~= prev and o ~= nodeName then
        local ex, ey = on.pos.x - cn.pos.x, on.pos.y - cn.pos.y
        local el, dl = math.sqrt(ex * ex + ey * ey), math.sqrt(dx * dx + dy * dy)
        if el > 0.1 and dl > 0.1 then
          local dot = (ex * dx + ey * dy) / (el * dl)
          if dot > bd then best, bd = o, dot end
        end
      end
    end
    if not best then break end
    prev, cur = cur, best
  end
  local cn = nodes[cur]
  if not cn then return nil end
  local la, lo = a.toGeo(cn.pos.x, cn.pos.y, cn.pos.z)
  if not la then return nil end
  local x, y = geo.toLocal(t, la, lo)
  return x, y, len
end
local function userClosedNear(a, x, y)
  for _, it in ipairs(props.all()) do
    if it.userLayout and it.closure and it.lat then
      local ux, uy = a.toGame(it.lat, it.lon)
      if ux and (ux - x) ^ 2 + (uy - y) ^ 2 < M.USER_CLOSED_M ^ 2 then return true end
    end
  end
  return false
end
function M.closures(t, from, to)
  local a = api()
  if not (a and map and map.getMap) then return 0 end
  local ok, m = pcall(map.getMap)
  if not ok or not (m and m.nodes) then return 0 end
  from, to = from or 0, to or t.total
  local done, n = doneKeys, 0
  -- (9-dic, medido con el usuario conduciendo: el repaso de cada 8 s proyectaba TODOS los nodos del mapa sobre el tramo
  -- entero, ~65 de 400 muestras en los fotogramas lentos) si solo se repasa un trozo, los nodos fuera del rectángulo de
  -- ese trozo (más 60 m) se descartan antes de hacer ninguna cuenta. El resultado es el mismo. MARK:closures-bbox
  local bx0, by0, bx1, by1
  if from > 0 or to < t.total then
    for i = 1, #t.pts do
      local c = t.cum[i]
      if c >= from - 60 and c <= to + 60 then
        local la, lo = geo.toGeo(t, t.pts[i][1], t.pts[i][2])
        local gx, gy = a.toGame(la, lo)
        if gx then
          bx0, by0 = math.min(bx0 or gx, gx), math.min(by0 or gy, gy)
          bx1, by1 = math.max(bx1 or gx, gx), math.max(by1 or gy, gy)
        end
      end
    end
    if bx0 then bx0, by0, bx1, by1 = bx0 - 60, by0 - 60, bx1 + 60, by1 + 60 end
  end
  for name, node in pairs(m.nodes) do
    local nlat, nlon
    local np = node.pos
    if not bx0 or (np.x >= bx0 and np.x <= bx1 and np.y >= by0 and np.y <= by1) then nlat, nlon = a.toGeo(np.x, np.y, np.z) end
    if nlat then
      local nx, ny = geo.toLocal(t, nlat, nlon)
      local along, lateral, i = geo.project(t, nx, ny, 1, 0, #t.pts)
      -- (2-dic, ruta-F) con la salida marcada por el usuario el cruce de nada más salir también se corta y lleva su flecha
      -- (8-dic, Montecarlo SS15: el trazado de rally-maps iba a más de 8 m del cruce y no se cortó ni se puso la zona de
      -- escape) también los nodos a menos de 25 m del trazado si están a menos de 8 m de la línea de guía, que va por el
      -- eje de la carretera. MARK:closures-snapped
      local nearLine = lateral < M.JUNCTION_LAT_M
      -- (11-dic, Trans Sierra Nevada SS5: la meta 29 m después de una horquilla en un cruce; el KMZ corta la esquina y el
      -- cruce quedaba a más de 10 m: no se cortó la calle que sigue recto y el piloto se pasó de largo) en los últimos
      -- 80 m antes de la meta, un cruce a menos de 30 m del trazado también cuenta. MARK:finish-junction
      if not nearLine and lateral < M.FINISH_JUNCTION_LAT_M and along > t.total - 80 then nearLine = true end
      if not nearLine and lateral < 25 then
        pcall(function()
          local g = package.loaded['earthRaid/guide']
          local q = g and g.linePoint and g.linePoint(a, t, along)
          if q and (q.x - node.pos.x) ^ 2 + (q.y - node.pos.y) ^ 2 < 64 then nearLine = true end
        end)
      end
      if nearLine and along > (t.startDir and 8 or 40) and along <= t.total and along >= from and along <= to then
        -- la propia carretera del tramo sale del nodo hacia delante y hacia atrás: esas dos no se cortan nunca (el KMZ va
        -- desplazado de la carretera y en las curvas parecía una calle lateral: cintas en medio del tramo)
        -- la dirección del tramo justo antes y justo después del nodo (en una horquilla la de "en el nodo" ya apunta a la
        -- salida y la calle de atrás se confundía con la que sigue recto: Salas, 18-nov)
        local tdx, tdy = geo.dirAt(t, math.min(t.total, along + 12))
        local bdx, bdy = geo.dirAt(t, math.max(0, along - 12))
        -- 18-nov (Pravia: cortes en mitad del tramo): solo los cruces de verdad (3 o más calles) llevan corte, y la
        -- carretera del tramo es siempre la mejor alineada hacia delante y hacia atrás, por cerrada que sea la curva
        -- un cruce suele venir partido en varios nodos a ~1 m (Umeå, 22-nov): se agrupan y se miran solo las calles que
        -- salen del grupo (a más de 3 m), con un único nombre para todo el grupo (canon)
        local NB, canon = farNb(name)
        local degree = 0
        for _ in pairs(NB) do degree = degree + 1 end
        if degree < 3 then goto nextNode end
        -- (9-dic, Montecarlo SS15 km 11,7: junto a la cinta que puso el usuario salía además el corte automático, con su
        -- cinta, cinco barreras y un bidón a 5 m) un cruce que el usuario ya ha cortado a mano no lleva corte automático.
        -- MARK:closures-skip-user
        if userClosedNear(a, node.pos.x, node.pos.y) then goto nextNode end
        local fwdBest, fwdDot, backBest, backDot = nil, -2, nil, -2
        local fwdXY, backXY = nil, nil
        for other in pairs(NB) do
          local on = m.nodes[other]
          if on then
            local olat, olon = a.toGeo(on.pos.x, on.pos.y, on.pos.z)
            local ox, oy = geo.toLocal(t, olat, olon)
            local ex, ey = ox - nx, oy - ny
            local l = math.sqrt(ex * ex + ey * ey)
            if l > 0.1 then
              local dt = (ex * tdx + ey * tdy) / l
              local db = -(ex * bdx + ey * bdy) / l
              if dt > fwdDot then fwdBest, fwdDot, fwdXY = other, dt, { ox, oy } end
              if db > backDot then backBest, backDot, backXY = other, db, { ox, oy } end
            end
          end
        end
        -- cruce donde el tramo gira y otra calle sigue recto (zona que confunde, 18-nov): flecha de dirección en la boca
        -- de la que sigue recto, mirando a quien llega
        if fwdXY and backXY and not doneKeys['arrow|' .. canon] then
          local ix, iy = nx - backXY[1], ny - backXY[2]
          local il = math.sqrt(ix * ix + iy * iy)
          local fx, fy = fwdXY[1] - nx, fwdXY[2] - ny
          local fl = math.sqrt(fx * fx + fy * fy)
          if il > 0.5 and fl > 0.5 then
            ix, iy, fx, fy = ix / il, iy / il, fx / fl, fy / fl
            local turn = ix * fx + iy * fy                 -- < 0.8: el tramo gira más de ~37 grados en el cruce
            if turn < 0.8 then
              for other in pairs(NB) do
                local on = m.nodes[other]
                if on and other ~= fwdBest and other ~= backBest then
                  local olat, olon = a.toGeo(on.pos.x, on.pos.y, on.pos.z)
                  local ox, oy = geo.toLocal(t, olat, olon)
                  local sx, sy = ox - nx, oy - ny
                  local sl = math.sqrt(sx * sx + sy * sy)
                  if sl > 0.5 and (sx * ix + sy * iy) / sl > 0.85 then
                    doneKeys['arrow|' .. canon] = true
                    local right = (ix * fy - iy * fx) < 0
                    -- en la esquina entre la calle que sigue recto y la salida del tramo (fuera de las dos calzadas)
                    local bx2, by2 = sx / sl + fx, sy / sl + fy
                    local bl2 = math.sqrt(bx2 * bx2 + by2 * by2)
                    if bl2 < 0.1 then break end
                    local rw2 = ((node.radius or 3) + 2.5) * 1.5
                    local ax, ay = nx + bx2 / bl2 * rw2, ny + by2 / bl2 * rw2
                    -- (3-dic, el usuario: «no uses más objetos de los necesarios») en asfalto la pared de neumáticos ya lleva
                    -- las flechas: sin el cartel de la esquina. MARK:escape-min
                    local tiresHere = M.surface ~= 'gravel' and M.surface ~= 'snow' and M.surface ~= 'mixed'
                    local al, ao
                    -- (11-dic, el usuario en TSN SS5: «los palos de madera con flechas, cada uno es de un tamaño») con zona de
                    -- escape (giro de más de ~37°) las dos flechas de delante de las pacas bastan: sin este tercer cartel.
                    -- MARK:escape-one-sign
                    if not tiresHere and turn >= 0.8 then al, ao = offRoad('cornerR', geo.toGeo(t, ax, ay)) end
                    if al then props.add(right and 'cornerR' or 'cornerL', al, ao, ix, iy, -90) end
                    -- zona de escape (18-nov, Salas: curva muy cerrada tras un salto y el coche acababa por la calle
                    -- que sigue recto): pacas redondas y cuadradas cruzando la boca de esa calle y detrás una fila
                    -- de barreras de plástico rojas y blancas
                    if turn < 0.8 then
                      -- esta calle ya queda cerrada por la zona de escape: sin cinta de corte encima
                      doneKeys[canon < other and (canon .. '|' .. other) or (other .. '|' .. canon)] = true
                      local ux, uy = sx / sl, sy / sl
                      local qx, qy = -uy, ux
                      local w = (on.radius or 3)
                      -- (11-dic, el usuario: «dejar espacio para entrar rápido por el cruce») en tierra y nieve las pacas
                      -- 9 m calle adentro (antes 5): el cruce entero queda libre para trazar. MARK:escape-room
                      local d0 = (node.radius or 3) + ((M.surface == 'gravel' or M.surface == 'snow') and 9 or 5)
                      -- el tramo pasa por esta calle en otra pasada: ni pacas ni barreras (la flecha sí)
                      if onTrackAny(t, nx + ux * d0, ny + uy * d0, 4) or onTrackAny(t, nx + ux * (d0 + 8), ny + uy * (d0 + 8), 4) then
                        M.skipped = (M.skipped or 0) + 1
                        break
                      end
                      -- pacas cuadradas (1,8 x 2,5 m) cruzadas: el lado largo a lo ancho de la calle (20-nov, el usuario:
                      -- estaban a lo largo, giradas 90°), y una segunda fila encima a tresbolillo. MARK:bales-across-v1
                      local kinds = {}
                      -- 0,8 m más a cada lado que el radio de la calle: sin hueco por el que quepa un coche junto al bordillo
                      local wb = w + 0.8
                      -- (3-dic, el usuario) en asfalto, paredes de neumáticos con flechas hacia donde gira el tramo, en vez
                      -- de pacas (en tierra y nieve, pacas, como en los rallies de verdad). MARK:tirewall-escape
                      local tires = M.surface ~= 'gravel' and M.surface ~= 'snow' and M.surface ~= 'mixed'
                      if tires then
                        -- (3-dic, el usuario: «con 1 es suficiente») una sola pared, centrada en la boca; (8-dic, Montecarlo
                        -- SS15, el usuario dibujó dos) en una boca ancha, las que hagan falta para cerrarla. MARK:tirewall-width
                        local nw = math.max(1, math.min(3, math.floor((2 * wb) / M.TIREWALL_LEN_M + 0.35)))
                        local span = 2 * wb - M.TIREWALL_LEN_M
                        for i = 0, nw - 1 do
                          local off = (nw > 1) and (-span / 2 + span * i / (nw - 1)) or 0
                          local bx, by = nx + ux * d0 + qx * off, ny + uy * d0 + qy * off
                          local bl, bo = geo.toGeo(t, bx, by)
                          local it3 = props.add(right and 'tireArrowsR' or 'tireArrowsL', bl, bo, ux, uy, M.TIREWALL_YAW)
                          if it3 then it3.roadOk = true it3.closure = true end
                        end
                      end
                      -- MARK:bales-touching (14-dic, el usuario recolocó las tres del corte del shakedown de Umeå: «se veían
                      -- volando; tómala de ejemplo para el resto») antes se repartían por todo el ancho de la boca (aquí a
                      -- 1,88 m una de otra) y la de arriba quedaba sobre el hueco. Como las dejó él: las de abajo PEGADAS
                      -- (BALE_STEP_M entre centros), la fila centrada en la boca, y cada paca de arriba centrada sobre la
                      -- junta de dos, a BALE_TOP_DZ del suelo. Tantas como hagan falta para que a cada lado no quede más de
                      -- BALE_SIDE_GAP_M (no cabe un coche).
                      local nb = tires and 0 or math.max(2, math.ceil((2 * wb - 2 * M.BALE_SIDE_GAP_M) / M.BALE_STEP_M))
                      local stepB = M.BALE_STEP_M
                      for i = 0, nb - 1 do
                        local off = (i - (nb - 1) / 2) * stepB
                        kinds[#kinds + 1] = { 'hayBale2', off, 0, 0 }
                        if i < nb - 1 then kinds[#kinds + 1] = { 'hayBale', off + stepB / 2, 0, M.BALE_TOP_DZ } end
                      end
                      for _, k in ipairs(kinds) do
                        local bx, by = nx + ux * (d0 + k[3]) + qx * k[2], ny + uy * (d0 + k[3]) + qy * k[2]
                        local bl, bo = geo.toGeo(t, bx, by)
                        -- la paca con su lado largo (Y, 2,5 m) a lo ancho de la calle y el corto (1,8 m) en su sentido
                        local it3 = props.add(k[1], bl, bo, ux, uy, 90, k[4] > 0 and { dz = k[4] } or nil)
                        if it3 then it3.roadOk = true it3.closure = true end
                      end
                      -- (2-dic, el usuario en TSN ruta-F: «indicar la curva con alguna señal visible») como en Utah, dos
                      -- flechas delante de las pacas, mirando a quien llega por el tramo. MARK:escape-arrows
                      for _, off in ipairs(tires and {} or { -1.3, 1.3 }) do
                        local bx, by = nx + ux * (d0 - 1.2) + qx * off, ny + uy * (d0 - 1.2) + qy * off
                        local bl, bo = geo.toGeo(t, bx, by)
                        local it3 = props.add(right and 'cornerR' or 'cornerL', bl, bo, ix, iy, -90, { scale = M.ESCAPE_ARROW_SCALE })
                        if it3 then it3.roadOk = true it3.closure = true end
                      end
                      -- (11-dic, el usuario en TSN SS5: «no he visto la señalización de la curva ni la alpaca cortando el
                      -- camino bien») en tierra y nieve, la boca cortada se ve de lejos: cinta de 10 m cruzada delante de
                      -- las pacas y malla naranja detrás de las barreras. MARK:escape-visible
                      do
                        local el, eo2 = geo.toGeo(t, nx + ux * d0, ny + uy * d0)
                        local ex2, ey2 = a.toGame(el, eo2, 0)
                        if ex2 then M.escapeSpots[#M.escapeSpots + 1] = { ex2, ey2 } end
                        doneKeys['gate|' .. canon] = true
                      end
                      if not tires then
                        for _, off in ipairs(wb > 4.5 and { -wb / 2, wb / 2 } or { 0 }) do
                          local ml, mo = geo.toGeo(t, nx + ux * (d0 + 4.4) + qx * off, ny + uy * (d0 + 4.4) + qy * off)
                          local itM = props.add('meshBarricade', ml, mo, qx, qy, 0, { noCollision = true })
                          if itM then itM.roadOk = true itM.closure = true end
                        end
                      end
                      local nB = 0
                      -- (3-dic) con la pared de neumáticos no hacen falta las barreras rojas y blancas detrás. MARK:escape-min
                      for off = -w + 0.8, tires and (-w - 1) or (w - 0.8), 1.58 do
                        local bx, by = nx + ux * (d0 + 2.7) + qx * off, ny + uy * (d0 + 2.7) + qy * off
                        local bl, bo = geo.toGeo(t, bx, by)
                        local it3 = props.add(nB % 2 == 0 and 'plasticBarrier' or 'plasticBarrierW', bl, bo, qx, qy, 90)
                        if it3 then it3.roadOk = true it3.closure = true end
                        nB = nB + 1
                      end
                      -- (8-dic, tarde, SS15 km 15: con esto cada curva con una calle de escape llevaba ~100 barreras más a los
                      -- dos lados) el pasillo de vallas a ambos lados se queda para los cruces que el usuario monta a mano
                      -- (layout); aquí no. MARK:junction-corridor
                      if M.AUTO_CORRIDOR then pcall(M.junctionCorridor, t, along) end
                      -- (11-dic, el usuario en TSN SS5: «unos 100 m antes, vallas para ir indicando la zona de frenada y
                      -- avisar del peligro; y dejar espacio para entrar rápido por el cruce delimitándolo con vallas»)
                      -- en tierra y nieve: malla naranja a los dos lados a 100, 70 y 40 m del cruce, y el cruce
                      -- delimitado con malla por los dos bordes (25 m antes a 25 m después). MARK:brake-zone
                      if M.surface == 'gravel' or M.surface == 'snow' then
                        pcall(M.brakeZone, t, along)
                        pcall(M.junctionCorridor, t, along, { mesh = true })
                      end
                    end
                    break
                  end
                end
              end
            end
          end
        end
        -- MARK:town-closures (4): el tramo gira en el cruce y no hay calle que siga recto: cartel de dirección enfrente de
        -- quien llega (en la prolongación de su calle, fuera de la calzada), para que se vea por dónde se gira
        if fwdXY and backXY and not doneKeys['arrow|' .. canon] then
          local ix, iy = nx - backXY[1], ny - backXY[2]
          local fx, fy = fwdXY[1] - nx, fwdXY[2] - ny
          local il, fl = math.sqrt(ix * ix + iy * iy), math.sqrt(fx * fx + fy * fy)
          if il > 0.5 and fl > 0.5 then
            ix, iy, fx, fy = ix / il, iy / il, fx / fl, fy / fl
            if ix * fx + iy * fy < 0.8 then
              local right = (ix * fy - iy * fx) < 0
              local r0 = (node.radius or 3)
              for _, dd in ipairs({ r0 + 2.5, r0 + 4, r0 + 6, r0 + 8.5 }) do
                local qx, qy = nx + ix * dd, ny + iy * dd
                local _, qLat = geo.project(t, qx, qy, 1, 0, #t.pts)
                if qLat > 3 then
                  local al, ao = offRoad('cornerR', geo.toGeo(t, qx, qy))
                  if al then
                    local itA = props.add(right and 'cornerR' or 'cornerL', al, ao, ix, iy, -90, { scale = M.ESCAPE_ARROW_SCALE })
                    if itA then itA.roadOk = true itA.closure = true doneKeys['arrow|' .. canon] = true end
                    break
                  end
                end
              end
            end
          end
        end
        -- (11-dic, el usuario en TSN SS5: «el resalto que incorpora a la carretera estaría bien señalizarlo con vallas
        -- naranjas»; y en la salida a tierra «no queda claro por dónde es el tramo») en tierra y nieve, donde el tramo gira
        -- en un cruce, dos mallas naranjas a los lados de la boca por la que sigue el tramo: una puerta que se ve de lejos.
        -- MARK:gravel-gate
        -- (12-dic, «demasiadas mallas, sueltas y sin orden»: la puerta de dos mallas sueltas, apagada; el cruce ya se ve por
        -- sus cortes, pacas y flechas)
        if M.GRAVEL_GATE and (M.surface == 'gravel' or M.surface == 'snow') and fwdXY and backXY and not doneKeys['gate|' .. canon] then
          local ix, iy = nx - backXY[1], ny - backXY[2]
          local fx, fy = fwdXY[1] - nx, fwdXY[2] - ny
          local il, fl = math.sqrt(ix * ix + iy * iy), math.sqrt(fx * fx + fy * fy)
          if il > 0.5 and fl > 0.5 then
            ix, iy, fx, fy = ix / il, iy / il, fx / fl, fy / fl
            if ix * fx + iy * fy < 0.7 then
              doneKeys['gate|' .. canon] = true
              local fr = (m.nodes[fwdBest] and m.nodes[fwdBest].radius) or node.radius or 3
              local dd = (node.radius or 3) + 7
              for _, sg in ipairs({ 1, -1 }) do
                local gx, gy = nx + fx * dd + fy * sg * (fr + 1.6), ny + fy * dd - fx * sg * (fr + 1.6)
                local gl, go = geo.toGeo(t, gx, gy)
                -- fuera de toda calzada (MARK:brake-zone-edge)
                local wx, wy = a.toGame(gl, go, 0)
                if wx and not (M.onRoadG(wx, wy, 0.5) or M.onRoadG(wx + fx * 5, wy + fy * 5, 0.3) or M.onRoadG(wx - fx * 5, wy - fy * 5, 0.3)) then
                  local itG = props.add('meshBarricade', gl, go, fx, fy, 0, { noCollision = true })
                  if itG then itG.roadOk = true itG.closure = true end
                end
              end
            end
          end
        end
        -- (los cortes con cinta tienen un tope por tramo; las flechas y zonas de escape de arriba, no)
        if tapeCount >= M.TAPE_MAX then goto nextNode end
        for other in pairs(NB) do
          if other == fwdBest or other == backBest then goto nextLink end
          local on = m.nodes[other]
          local key = canon < other and (canon .. '|' .. other) or (other .. '|' .. canon)
          if on and not done[key] then
            done[key] = true
            local olat, olon = a.toGeo(on.pos.x, on.pos.y, on.pos.z)
            local ox, oy = geo.toLocal(t, olat, olon)
            local _, oLat = geo.project(t, ox, oy, i, 20, 20)
            -- MARK:town-closures (2): la calle medida 30 m adentro
            local probeLen, leaves = nil, false
            do
              local okP, px0, py0, pl0 = pcall(sideProbe, m, a, t, name, other)
              if okP and px0 then
                local _, pLat = geo.project(t, px0, py0, 1, 0, #t.pts)
                if pLat > 12 and pl0 > 8 then
                  leaves = true
                  if oLat <= 12 then oLat, probeLen = pLat, pl0 end
                end
              end
            end
            -- (22-nov, el usuario: "el acceso a la línea de salida está cortado con una cinta"): la calle de llegada al
            -- tramo (el enlace t.before hasta el TC1) nunca se corta
            local onApproach = false
            if t.before and t.before.pts and #t.before.pts > 1 then
              local bx, by = geo.toLocal(t.before, olat, olon)
              local _, dB = geo.project(t.before, bx, by, 1, 0, #t.before.pts)
              onApproach = dB < 10
            end
            -- el tramo pasa por esta calle en otra pasada (cruce por el que se pasa dos veces): sin cinta
            if not onApproach and not leaves then
              local ex0, ey0 = ox - nx, oy - ny
              local l0 = math.sqrt(ex0 * ex0 + ey0 * ey0)
              if l0 > 0.5 then
                local r0 = (node.radius or 3)
                for _, dd in ipairs({ r0 + 5, r0 + 12 }) do
                  if onTrackAny(t, nx + ex0 / l0 * dd, ny + ey0 / l0 * dd, 4) then onApproach = true break end
                end
              end
            end
            if oLat > 12 and not onApproach then
              -- la calle que sale: dirección (ex, ey) desde el cruce
              local ex, ey = ox - nx, oy - ny
              local l = math.sqrt(ex * ex + ey * ey)
              -- (town-closures) con la sonda, el largo útil de la calle es el recorrido, no el del primer tramo del grafo
              if probeLen then l = math.max(l, math.min(probeLen, 26)) end
              if l > 4 then
                local el = math.sqrt(ex * ex + ey * ey)
                ex, ey = ex / el, ey / el
                -- la cinta a lo ancho de la lateral (6, 8 o 10 m según su anchura)
                local rw = on.radius or node.radius or 3
                -- NORMA (22-nov, el usuario: "la cinta no corta la calle; ponla en la boca, horizontal, y justo detrás las vallas
                -- rojas y blancas"): la calzada que se ve es más ancha que el radio del grafo y su eje va algo desplazado, así
                -- que la cinta sobra ~1 m por cada lado (6 m solo para sendas), va en la BOCA de la calle (pegada al borde de
                -- la carretera del tramo) y detrás lleva una fila de barreras de lado a lado con el bidón.
                local kind, half = 'tape10', 5
                if rw <= 1.9 then kind, half = 'tape6', 3 elseif rw <= 2.6 then kind, half = 'tape', 4 end
                local px, py = ey, -ex
                -- ninguna de sus dos estacas puede quedar en la carretera del tramo (los dos tramos de ella que salen
                -- del cruce): se aleja por la lateral hasta que las dos quedan fuera, o no se pone
                -- ESTÁNDAR de corte (22-nov, colocado a mano por el usuario): la cinta pegada al borde de la carretera del tramo
                -- (M.TAPE_EDGE_M por fuera del radio del cruce), no calle adentro
                local stageR = (node.radius or 3) + M.TAPE_EDGE_M
                local function clearOfStage(qx, qy)
                  for _, e2 in ipairs({ fwdXY, backXY }) do
                    if e2 then
                      local sx, sy = e2[1] - nx, e2[2] - ny
                      local L2 = sx * sx + sy * sy
                      local u = L2 > 0.01 and math.max(0, math.min(1, ((qx - nx) * sx + (qy - ny) * sy) / L2)) or 0
                      if (qx - nx - sx * u) ^ 2 + (qy - ny - sy * u) ^ 2 < stageR * stageR then return false end
                    end
                  end
                  return (qx - nx) ^ 2 + (qy - ny) ^ 2 >= stageR * stageR
                end
                -- en la boca de la calle (18-nov, Pravia: aparecía decenas de metros calle arriba): como mucho 12 m más
                local d, placed = stageR, false
                local dMax = math.min(l * 0.85, d + 14)
                while d <= dMax and not placed do
                  local cx, cy = nx + ex * d, ny + ey * d
                  -- y lejos del trazado del tramo (estacas y centro): nunca una cinta cruzando el tramo
                  local function farFromTrack(qx, qy)
                    -- (22-nov: el tramo pasa dos veces por la misma calle: se mira contra TODO el trazado, no solo cerca de este punto)
                    local _, lat2 = geo.project(t, qx, qy, 1, 0, #t.pts)
                    return lat2 > M.TAPE_TRACK_M
                  end
                  -- centrada en el eje real de la calle (el cruce son varios nodos juntos y la dirección desde su centro
                  -- deja la cinta 1-2 m a un lado)
                  pcall(function()
                    local la, lo = geo.toGeo(t, cx, cy)
                    local gx, gy, gz = a.toGame(la, lo, 0)
                    local n1, n2 = map.findClosestRoad(vec3(gx, gy, on.pos.z))
                    local A, B = n1 and m.nodes[n1], n2 and m.nodes[n2]
                    if not (A and B) then return end
                    local sx, sy = B.pos.x - A.pos.x, B.pos.y - A.pos.y
                    local L2 = sx * sx + sy * sy
                    if L2 < 1 or math.abs(sx * ex + sy * ey) / math.sqrt(L2) < 0.85 then return end
                    local u = ((gx - A.pos.x) * sx + (gy - A.pos.y) * sy) / L2
                    local la2, lo2 = a.toGeo(A.pos.x + sx * u, A.pos.y + sy * u, on.pos.z)
                    if la2 then cx, cy = geo.toLocal(t, la2, lo2) end
                  end)
                  if clearOfStage(cx + px * half, cy + py * half) and clearOfStage(cx - px * half, cy - py * half)
                    and farFromTrack(cx + px * half, cy + py * half) and farFromTrack(cx - px * half, cy - py * half)
                    and farFromTrack(cx, cy) then
                    -- el origen en un extremo y el largo (-Y) a lo ancho: Y = perpendicular a la calle
                    local lat0, lon0 = geo.toGeo(t, cx + px * half, cy + py * half)
                    -- props.add mide el giro desde (dx, dy): pasamos la perpendicular como dirección y giro 0
                    local itT = props.add(kind, lat0, lon0, px, py, 0, { noCollision = false })
                    if itT then itT.closure = true end
                    -- y detrás, el corte como en los rallies del juego: dos barreras de plástico rojas y un bidón
                    if M.protection ~= false then
                      -- a lo ancho de la calle (el largo de la barrera, eje X, en la dirección de la cinta)
                      local row = {}
                      local nb = math.max(2, math.floor((2 * rw + 3) / 1.52 + 0.5))
                      for i = 1, nb do row[#row + 1] = { (i - (nb + 1) / 2) * 1.52, i % 2 == 1 and 'plasticBarrier' or 'plasticBarrierW', 1.3 } end
                      row[#row + 1] = { 0, 'barrel', 2.4 }
                      for _, b in ipairs(row) do
                        local bx, by = cx + ex * b[3] + px * b[1], cy + ey * b[3] + py * b[1]
                        -- (27-nov, pasada de la IA en el shakedown: a 104 km/h se llevó la fila de un corte cuyas barreras
                        -- de los extremos quedaban a 3,5 m del eje del tramo) la fila es más ancha que la cinta: una pieza
                        -- que caiga cerca del trazado no se pone (la misma distancia que exige la cinta)
                        local _, latB = geo.project(t, bx, by, 1, 0, #t.pts)
                        if latB > M.ROW_TRACK_M then
                          local bl, bo = geo.toGeo(t, bx, by)
                          -- en la calle cortada a propósito: no se vuelve a comprobar contra la calzada
                          local it2 = props.add(b[2], bl, bo, px, py, b[2] == 'barrel' and 0 or 90)
                          if it2 then it2.roadOk = true it2.closure = true end
                        end
                      end
                    end
                    n, tapeCount, placed = n + 1, tapeCount + 1, true
                  end
                  d = d + 0.5
                end
                -- MARK:town-closures (3): sin sitio esta vez, se vuelve a probar en el siguiente repaso (hasta TAPE_TRIES)
                if not placed then
                  M.tapeTries[key] = (M.tapeTries[key] or 0) + 1
                  if M.tapeTries[key] < M.TAPE_TRIES then done[key] = nil end
                end
              end
            end
          end
          ::nextLink::
        end
      end
    end
    ::nextNode::
  end
  if n > 0 then log('I', TAG, ('closures: +%d tapes (%d total)'):format(n, tapeCount)) end
  return n
end

-- ---- puesto médico -------------------------------------------------------------------------------------------------------
-- Norma (19-nov, el usuario): la ambulancia no puede ser un estorbo. Si junto al punto médico sale una calle (un cruce a
-- menos de MEDIC_SEARCH_M), el puesto va DENTRO de esa calle, que se corta: cinta en la boca, la ambulancia detrás
-- mirando al tramo (lista para salir) y, más adentro, la carpa con la mesa, la silla y los extintores del comisario.
-- Si no hay calle, la ambulancia va fuera de la calzada con toda su planta (6,2 x 2,4 m) libre de cualquier carretera;
-- y si no cabe en ningún lado, no se pone. MARK:medic-v1
M.MEDIC_SEARCH_M = 160   -- (21-nov: el puesto médico siempre en la calle lateral más cercana si la hay, también un callejón sin salida)
M.VAN_HALF_LEN_M, M.VAN_HALF_WID_M = 3.1, 1.2

-- ¿la planta de un vehículo (centro x, y; dirección ux, uy; medias medidas) queda fuera de todas las calzadas?
-- true / false; nil si no hay carreteras cargadas por ahí (no se puede saber)
local function footprintClear(x, y, ux, uy, halfLen, halfWid, margin)
  local px, py = uy, -ux
  local any = false
  for _, c in ipairs({ { 0, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
    local qx, qy = x + ux * halfLen * c[1] + px * halfWid * c[2], y + uy * halfLen * c[1] + py * halfWid * c[2]
    local segs = props.roadsAt(qx, qy)
    if not segs then return nil end
    for _, sg in ipairs(segs) do
      any = true
      local sx, sy = sg.bx - sg.ax, sg.by - sg.ay
      local L2 = sx * sx + sy * sy
      local u = L2 > 0.01 and math.max(0, math.min(1, ((qx - sg.ax) * sx + (qy - sg.ay) * sy) / L2)) or 0
      local d = math.sqrt((qx - sg.ax - sx * u) ^ 2 + (qy - sg.ay - sy * u) ^ 2)
      if d < sg.ra + (sg.rb - sg.ra) * u + (margin or 0.4) then return false end
    end
  end
  if not any then
    local ix = props.roadIndex()
    if not (ix and #ix.segs > 0) then return nil end
  end
  return true
end
M.footprintClear = footprintClear

-- dirección del juego (ux, uy) en (x, y) -> dirección este/norte (la que usa props.add)
local function geoDirOf(a, x, y, z, ux, uy)
  local la0, lo0 = a.toGeo(x, y, z)
  local la1, lo1 = a.toGeo(x + ux * 10, y + uy * 10, z)
  local k = math.cos(math.rad(la0)) * 111195
  local ex, ny = (lo1 - lo0) * k, (la1 - la0) * 111195
  local l = math.sqrt(ex * ex + ny * ny)
  if l < 0.01 then return 0, 1 end
  return ex / l, ny / l
end

-- una calle desde el cruce `from` por el vecino `to`: polilínea { {x, y, z, r, d} } hasta maxM metros
local function walkStreet(m, from, to, maxM)
  local p0 = m.nodes[from].pos
  local pts = { { p0.x, p0.y, p0.z, m.nodes[from].radius or 3, 0 } }
  local seen, prev, cur, L = { [from] = true }, from, to, 0
  while cur and m.nodes[cur] and L < maxM do
    local q, pp = m.nodes[cur].pos, m.nodes[prev].pos
    local hx, hy = q.x - pp.x, q.y - pp.y
    local hl = math.sqrt(hx * hx + hy * hy)
    L = L + hl
    pts[#pts + 1] = { q.x, q.y, q.z, m.nodes[cur].radius or 3, L }
    seen[cur] = true
    if hl < 0.1 then break end
    local best, bd = nil, 0.6
    for nb in pairs(props.neighbors(cur)) do
      if not seen[nb] and m.nodes[nb] then
        local r = m.nodes[nb].pos
        local vx, vy = r.x - q.x, r.y - q.y
        local vl = math.sqrt(vx * vx + vy * vy)
        if vl > 0.1 then
          local dot = (vx * hx + vy * hy) / (vl * hl)
          if dot > bd then best, bd = nb, dot end
        end
      end
    end
    prev, cur = cur, best
  end
  return pts, L
end
local function streetAt(pts, d)
  for i = 2, #pts do
    if pts[i][5] >= d or i == #pts then
      local a0, b0 = pts[i - 1], pts[i]
      local l = b0[5] - a0[5]
      local u = l > 0.01 and math.max(0, math.min(1, (d - a0[5]) / l)) or 0
      local ux, uy = b0[1] - a0[1], b0[2] - a0[2]
      local ul = math.sqrt(ux * ux + uy * uy)
      if ul < 0.01 then return nil end
      return a0[1] + (b0[1] - a0[1]) * u, a0[2] + (b0[2] - a0[2]) * u, a0[3] + (b0[3] - a0[3]) * u, ux / ul, uy / ul,
        a0[4] + (b0[4] - a0[4]) * u
    end
  end
  return nil
end

-- ¿(lat, lon) está lejos del tramo y de sus accesos? (una "calle lateral" que es el propio tramo no vale)
local function farFromStage(t, lat, lon, minM)
  for _, tr in ipairs({ t, t.after, t.before }) do
    if tr and tr.pts and #tr.pts >= 2 then
      local x, y = geo.toLocal(tr, lat, lon)
      local _, lateral = geo.project(tr, x, y, 1, 0, #tr.pts)
      if lateral and lateral < minM then return false end
    end
  end
  return true
end

-- side: +1 a la derecha del sentido del trazado, -1 a la izquierda (lado preferido si no hay calle)
function M.medicPost(t, along, side, fwd)
  if M.dry then M.counts.ambulance = (M.counts.ambulance or 0) + 1 return true end
  local a = api()
  local la, lo, dx, dy = at(t, along, 0, fwd)
  if not la then return false end
  -- (26-nov, MARK:user-medic-v1) la ambulancia donde la puso el usuario en el paquete (medicPoint = {lat, lon, latHacia,
  -- lonHacia}: el sitio y hacia dónde mira), si este punto médico está cerca (Trans Sierra Nevada SS1: en el callejón)
  local mp = t.medicPoint
  if type(mp) == 'table' and mp[1] and not t._medicUsed then
    local kk0 = math.cos(math.rad(mp[1])) * 111195
    local dd = math.sqrt(((mp[1] - la) * 111195) ^ 2 + ((mp[2] - lo) * kk0) ^ 2)
    if dd < 300 then
      t._medicUsed = true
      local hx, hy = 0, 1
      if mp[3] then
        hx, hy = (mp[4] - mp[2]) * kk0, (mp[3] - mp[1]) * 111195
        local hl = math.sqrt(hx * hx + hy * hy)
        if hl > 0.01 then hx, hy = hx / hl, hy / hl else hx, hy = 0, 1 end
      end
      local it = props.add('ambulance', mp[1], mp[2], hx, hy, 0)
      -- en una calle que el usuario eligió para ella (cortada a propósito, como las del puesto médico)
      if it then it.roadOk = true it.closure = true end
      log('I', TAG, 'medical post: the ambulance where the user set it')
      return it ~= nil
    end
  end
  local x, y, z = props.ground(la, lo)
  if not x then return false end
  -- (22-nov, el usuario: "la ambulancia no está donde estaba, me corta el paso"): si las carreteras de alrededor aún no están
  -- cargadas, no se busca calle ni hueco (acababa en medio de la calzada): se aplaza hasta que haya grafo (M.pumpMedic)
  if not M._medicRetry then
    local near = false
    pcall(function()
      for _, n in pairs(map.getMap().nodes) do
        if (n.pos.x - x) ^ 2 + (n.pos.y - y) ^ 2 < 120 * 120 then near = true break end
      end
    end)
    if not near then
      M.medicQueue = M.medicQueue or {}
      M.medicQueue[#M.medicQueue + 1] = { t = t, along = along, side = side, fwd = fwd, at = os.clock() }
      return true
    end
  end
  -- la dirección del tramo en coordenadas del juego
  local kk = math.cos(math.rad(la)) * 111195
  local x2, y2 = a.toGame(la + dy * 10 / 111195, lo + dx * 10 / kk, 0)
  local gx, gy = x2 - x, y2 - y
  local gl = math.sqrt(gx * gx + gy * gy)
  if gl < 0.01 then return false end
  gx, gy = gx / gl, gy / gl

  -- 1) una calle que salga cerca: el puesto dentro de ella, cortada
  local okS, placed = pcall(function()
    local m = map.getMap()
    if not (m and m.nodes) then return false end
    local best, bs = nil, 1e9
    for name, node in pairs(m.nodes) do
      local ex, ey = node.pos.x - x, node.pos.y - y
      local al, lt = ex * gx + ey * gy, math.abs(ex * gy - ey * gx)
      if math.abs(al) <= M.MEDIC_SEARCH_M and lt < 8 and math.abs(al) < bs then
        local deg = 0
        for _ in pairs(props.neighbors(name)) do deg = deg + 1 end
        if deg >= 3 then
          for other in pairs(props.neighbors(name)) do
            local pts, L = walkStreet(m, name, other, 45)
            if L >= 30 then
              local qx, qy, qz, ux, uy = streetAt(pts, 6)
              local fx, fy, fz = streetAt(pts, 24)
              if qx and fx and math.abs(ux * gx + uy * gy) < 0.5 then
                local fla, flo = a.toGeo(fx, fy, fz)
                -- (22-nov, el usuario: el acceso a la línea de salida cortado con cinta): nunca la calle del enlace de llegada
                local onAppr = false
                if t.before and t.before.pts and #t.before.pts > 1 then
                  for _, d in ipairs({ 20, 30 }) do
                    local ax, ay, az = streetAt(pts, d)
                    if ax then
                      local al, ao = a.toGeo(ax, ay, az)
                      local lx, ly = geo.toLocal(t.before, al, ao)
                      local _, dB = geo.project(t.before, lx, ly, 1, 0, #t.before.pts)
                      if dB < 6 then onAppr = true end   -- la calle va POR el enlace (no solo nace junto a él)
                    end
                  end
                end
                if farFromStage(t, fla, flo, 28) and not onAppr then
                  best, bs = { name = name, other = other, pts = pts, node = node }, math.abs(al)
                end
              end
            end
          end
        end
      end
    end
    if not best then return false end
    local pts, node = best.pts, best.node
    local function add(kind, d, across, yaw, flip, opts)
      local px, py, pz, ux, uy = streetAt(pts, d)
      if not px then return nil end
      local qx, qy = px + uy * across, py - ux * across
      local pl, po = a.toGeo(qx, qy, pz)
      local ex, ny = geoDirOf(a, qx, qy, pz, flip and -ux or ux, flip and -uy or uy)
      local it = props.add(kind, pl, po, ex, ny, yaw or 0, opts)
      if it then it.roadOk = true it.closure = true end
      return it
    end
    local rw = select(6, streetAt(pts, 8)) or 3
    local d0 = math.max(rw + 3, (node.radius or 3) + 3.5)
    -- la cinta en la boca (si los cortes del tramo no la han puesto ya), con sus barreras y su bidón
    local key = best.name < best.other and (best.name .. '|' .. best.other) or (best.other .. '|' .. best.name)
    if not doneKeys[key] then
      doneKeys[key] = true
      local kind, half = 'tape', 4
      if rw <= 2.6 then kind, half = 'tape6', 3 elseif rw > 3.6 then kind, half = 'tape10', 5 end
      local px, py, pz, ux, uy = streetAt(pts, d0)
      -- el origen de la cinta en un extremo y su largo a lo ancho de la calle (como en M.closures)
      local ox, oy = px + uy * half, py - ux * half
      local pl, po = a.toGeo(ox, oy, pz)
      local ex, ny = geoDirOf(a, ox, oy, pz, uy, -ux)
      local itT = props.add(kind, pl, po, ex, ny, 0, { noCollision = false })
      if itT then itT.closure = true end
      add('plasticBarrier', d0 + 2.2, -1.9, 90)
      add('plasticBarrierW', d0 + 2.2, 1.9, 90)
      add('barrel', d0 + 2.2, 0, 0)
    end
    -- la ambulancia en el centro de la calle, mirando al tramo
    if not add('ambulance', d0 + 8.5, 0, 0, true) then return false end
    -- la carpa del comisario más adentro, a un lado de la calle, con su mesa, silla y extintores
    local off = math.max(0, rw - 1.7)
    add('gazebo3x3', d0 + 17, off, 0)
    add('table', d0 + 17, off - 0.6, 0)
    add('chair', d0 + 17, off + 0.3, M.CHAIR_YAW)
    add('extinguisher', d0 + 15.6, off - 1.2, 40)
    add('extinguisher', d0 + 15.4, off - 0.8, 250)
    add('coneS', d0 + 4.4, -1.4, 0)
    add('coneS', d0 + 4.4, 1.4, 0)
    log('I', TAG, ('medical post in a closed side street, %.0f m from the point'):format(bs))
    return true
  end)
  if not okS then log('W', TAG, 'medicPost: ' .. tostring(placed)) end
  if okS and placed then return true end

  -- 2) sin calle: fuera de la calzada, con toda la planta libre; si no cabe, no se pone
  local hw = halfWidth(la, lo)
  local unknown = false
  for _, sgn in ipairs({ side or -1, -(side or -1) }) do
    for _, extra in ipairs({ 3.0, 3.8, 4.6, 5.6 }) do
      local r = sgn * (hw + extra)
      if not freeTo(t, along, r + sgn * M.VAN_HALF_WID_M, fwd, sgn * (hw + 0.3)) then
        local pla, plo, pdx, pdy = at(t, along, r, fwd)
        local px, py, pz = props.ground(pla, plo)
        if px then
          local x3, y3 = a.toGame(pla + pdy * 10 / 111195, plo + pdx * 10 / kk, 0)
          local ux, uy = x3 - px, y3 - py
          local ul = math.sqrt(ux * ux + uy * uy)
          if ul > 0.01 then
            local clear = footprintClear(px, py, ux / ul, uy / ul, M.VAN_HALF_LEN_M, M.VAN_HALF_WID_M, 0.5)
            if clear == nil then unknown = true end
            if clear and not M.tooClose('ambulance', pla, plo) then
              local it = props.add('ambulance', pla, plo, pdx, pdy, 0)
              if it then it.roadOk = true end
              return it ~= nil
            end
          end
        end
      end
    end
  end
  if unknown then
    -- sin carreteras cargadas todavía: en su sitio de siempre; el repaso continuo la saca de la calzada al acercarse
    return place('ambulance', t, along, (side or -1) * (hw + 3.2), 0, fwd, { keepSide = true }) ~= nil
  end
  log('I', TAG, 'medical post: no room for the ambulance off the road, not placed')
  return false
end

-- los puestos médicos aplazados por falta de grafo: se montan en cuanto hay carreteras cargadas cerca (o a los 90 s, como estén)
function M.pumpMedic()
  local q = M.medicQueue
  if not q or #q == 0 then return end
  local keep = {}
  for _, e in ipairs(q) do
    local la, lo = at(e.t, e.along, 0, 0)
    local x, y = props.ground(la, lo)
    local near = false
    if x then
      pcall(function()
        for _, n in pairs(map.getMap().nodes) do
          if (n.pos.x - x) ^ 2 + (n.pos.y - y) ^ 2 < 120 * 120 then near = true break end
        end
      end)
    end
    if near or os.clock() - e.at > 90 then
      M._medicRetry = true
      pcall(M.medicPost, e.t, e.along, e.side, e.fwd)
      M._medicRetry = nil
    else
      keep[#keep + 1] = e
    end
  end
  M.medicQueue = keep
end

-- El aparcamiento más cercano a (lat, lon) entre 40 m y 1,5 km (Overture, por BeamNG.Earth): el box. cb(lat, lon) o cb()
function M.findBox(lat, lon, cb)
  local a = api()
  if not (a and a.has and a.has('places') and a.places) then cb() return false end
  local done = false
  local ok = a.places(lat, lon, { radius = 1500, categories = { 'parking' }, limit = 12, cachedOnly = true }, function(res)
    if done then return end
    done = true
    local best, bd = nil, math.huge
    for _, p in ipairs(res and res.places or {}) do
      if p.lat and p.lon then
        local k = math.cos(math.rad(lat))
        local d = math.sqrt(((p.lon - lon) * 111195 * k) ^ 2 + ((p.lat - lat) * 111195) ^ 2)
        if d >= 40 and d < bd then best, bd = p, d end
      end
    end
    if best then cb(best.lat, best.lon) else cb() end
  end)
  if not ok then cb() end
  return ok
end

-- Parque de asistencia: carpas 3x6 en el box (el aparcamiento más cercano al control horario); si no hay, junto al TC
function M.service(t, hw)
  local lat0, lon0, dx, dy = at(t, 0, hw + 14, -70)
  local function build(lat, lon)
    local kinds = { 'gazebo3x6', 'gazebo3x6b', 'gazebo3x6r', 'gazebo3x6d' }
    for i = 0, 3 do
      local x, y = geo.toLocal(t, lat, lon)
      local px, py = dy, -dx
      local plat, plon = geo.toGeo(t, x + px * (i * 7), y + py * (i * 7))
      props.add(kinds[i + 1], plat, plon, dx, dy, 90)
    end
  end
  local tcLat, tcLon = at(t, 0, 0, -M.TC_BEFORE_M)
  M.findBox(tcLat, tcLon, function(lat, lon) build(lat or lat0, lon or lon0) end)
end

-- Todo el montaje. Devuelve el reloj de salida y el de meta.
-- superficie a una de las categorías FIA (asphalt, gravel, snow, mixed)
function M.normSurface(sf)
  sf = tostring(sf or ''):lower()
  if sf:find('mix') or sf:find('mixto') then return 'mixed' end
  if sf:find('snow') or sf:find('nieve') or sf:find('ice') or sf:find('hielo') then return 'snow' end
  if sf:find('grav') or sf:find('tierra') or sf:find('dirt') or sf:find('terra') or sf:find('off') or sf:find('track') then return 'gravel' end
  return 'asphalt'
end

function M.build(t, notes, hazards, splitAt, opts)
  opts = opts or {}
  M.surface = M.normSurface(opts.surface)
  M.reversed = opts.reversed == true
  M.sounds = false
  M.circuit = opts.circuit == true   -- circuito cerrado: parrilla y bandera, sin control horario ni STOP
  local hw0 = halfWidth(t.lat0, t.lon0)
  local flat, flon = geo.toGeo(t, t.pts[#t.pts][1], t.pts[#t.pts][2])
  local hwF = halfWidth(flat, flon)
  local startClock, finishClock
  M.resetJobs()
  M.crowdZones = {}
  M._t = t
  M.skipped = 0
  local steps = {
    function()
      -- (21-nov) el control y la salida esperan a que el grafo de carreteras de allí esté cargado (hasta 20 s): con el
      -- coche recién llegado al sitio el TC caía en la rama equivocada (una calle sin salida) y ya no se movía. MARK:start-wait-v1
      local tries = 0
      local function startJob()
        if opts.startReady and not M.dry and tries < 40 then
          local okR, ready = pcall(opts.startReady)
          if okR and not ready then tries = tries + 1 M.later(0, startJob, t, 1.0) return end
        end
        if opts.startLater then pcall(opts.startLater) end
        local n0 = props.count()
        local obj = M.startLine(t, hwAt(t, 0))
        if opts.onStartClock and obj then pcall(opts.onStartClock, obj) end
        -- (3-dic, auditoría: Sierra Morena SS1 y TSN ruta-C, salida torcida en la primera carga) como la meta
        -- (stage MARK:finish-reframe): a los 6-24 s, si la línea ha girado > 10° o se ha movido > 2 m con el grafo ya
        -- cargado, la salida y su TC se vuelven a montar, solo con el jugador a más de 130 m de los dos. MARK:start-reframe
        pcall(function()
          local la0, lo0, dx0, dy0 = M.lineAt(t, 0, 0)
          local box = { n0 = n0, n1 = props.count(), la = la0, lo = lo0, dx = dx0, dy = dy0, tries = 0 }
          local function verify()
            if M._t ~= t or M.dry then return end
            box.tries = box.tries + 1
            local la, lo, dx, dy = M.lineAt(t, 0, 0)
            if la and dx and box.dx and opts.canRedoStart and opts.canRedoStart() then
              local cosA = math.max(-1, math.min(1, dx * box.dx + dy * box.dy))
              local k = math.cos(math.rad(la))
              local moved = math.sqrt(((la - box.la) * 111195) ^ 2 + ((lo - box.lo) * 111195 * k) ^ 2)
              if math.deg(math.acos(cosA)) > 10 or moved > 2 then
                local items = props.all()
                for j = box.n0 + 1, math.min(box.n1, #items) do if items[j] and not items[j].hidden then props.hide(items[j]) end end
                box.n0 = props.count()
                local obj2 = M.startLine(t, hwAt(t, 0))
                if opts.onStartClock and obj2 then pcall(opts.onStartClock, obj2) end
                box.n1, box.la, box.lo, box.dx, box.dy = props.count(), la, lo, dx, dy
                log('W', 'earthRaid', ('start rebuilt on the road (it had turned %.0f°, moved %.1f m)'):format(math.deg(math.acos(cosA)), moved))
              end
            end
            if box.tries < 4 then M.later(0, verify, t, 6) end
          end
          M.later(0, verify, t, 6)
        end)
      end
      M.later(0, startJob)
    end,
    function()
      if opts.finishLater then M.later(t.total, opts.finishLater)
      else finishClock = M.finishLine(t, hwF) end
    end,
    function() M.safety(t, hw0, splitAt) end,
    function() M.arrows(t, notes, hw0) end,
    function() M.cautions(t, hazards, hw0) end,
  }
  if opts.ambience ~= false then
    steps[#steps + 1] = function() M.spectators(t, notes) end
    steps[#steps + 1] = function() M.barriers(t, notes) end
    -- (el parque de asistencia junto al box ya no: no coincidía entre un sentido y otro)
  end
  M.resetClosures()
  if not M.dry then pcall(M.installGuard, t) end
  if opts.closures ~= false and not M.dry then steps[#steps + 1] = function() M.closures(t) end end
  if opts.closures ~= false and not M.dry then steps[#steps + 1] = function() M.scheduleTransitions(t) end end
  -- (12-dic) los dos primeros pasos (salida y meta, con su lógica de tramo) siempre se montan; lo demás es decoración y
  -- puede venir de la caché de montaje (MARK:dress-cache)
  M.decorQueued, M.decorDropped, M.cacheSkipped = 0, 0, 0
  M.useCache = (not M.dry) and M.cacheData ~= nil and M.cacheData.t == t
  if M.useCache then pcall(M.cacheEnqueue) end
  for i, f in ipairs(steps) do
    M.decorPhase = i > 2
    local ok, err = pcall(f)
    if not ok then log('W', TAG, 'dressing: ' .. tostring(err)) end
  end
  M.decorPhase = false
  return startClock, finishClock
end

-- (12-dic, el usuario: «que los objetos no aparezcan a la vista ni tarde; cachear el área donde se corre para tardar menos
-- en colocar objetos y reiniciar el tramo»). CACHÉ DE MONTAJE: lo que colocan los trabajos de decoración (vallas,
-- mallas, barreras, cortes, carteles de curva, pacas… todo menos la salida y la meta, que llevan la lógica del tramo) se
-- guarda al cerrar un tramo que se montó ENTERO (ningún trabajo pendiente ni descartado), en
-- settings/earthRaid/dresscache/<evento>__<tramo>.json, con una huella de las normas (versión del mod y tamaño de los
-- archivos del montaje) y del trazado. La siguiente vez esa decoración se encola entera al cargar el tramo (se coloca
-- mientras se espera en el TC, poco a poco con props.pump, y la altura se afina sola al cargar el terreno), sin esperar
-- al grafo de BeamNG.Earth. Si cambian las normas o el trazado, la caché no vale y se rehace. MARK:dress-cache
M.CACHE_DIR = '/settings/earthRaid/dresscache/'
M.CACHE_ON = true
local SKIP_FIELDS = { obj = 1, px = 1, py = 1, z = 1, pending = 1, _th = 1, hidden = 1, dead = 1, qx = 1, qy = 1, qz = 1, qw = 1,
  capYx = 1, capYy = 1, capturedGone = 1, lat = 1, lon = 1, dx = 1, dy = 1, yaw = 1, kind = 1, opts = 1, cacheTag = 1,
  refit = 1, park = 1 }
local rulesKeyV
local function rulesKey()
  if rulesKeyV then return rulesKeyV end
  local n = 0
  for _, f in ipairs({ 'dressing', 'props', 'pathgen', 'userlayout', 'bridges' }) do
    local s2 = readFile('/lua/ge/extensions/earthRaid/' .. f .. '.lua')
    n = n * 31 % 2147483647 + (s2 and #s2 or 0)
  end
  local mn = rawget(_G, 'earthRaid_main')
  rulesKeyV = tostring(mn and mn.VERSION or '?') .. ':' .. tostring(n)
  return rulesKeyV
end
local function trackKey(t)
  local p1, pn = t.pts[1], t.pts[#t.pts]
  return ('%d:%.1f:%.1f:%.1f:%.1f:%.0f'):format(#t.pts, p1[1], p1[2], pn[1], pn[2], t.total)
end
local function cacheFile(ev, stg) return M.CACHE_DIR .. tostring(ev) .. '__' .. tostring(stg) .. '.json' end
local function prim(v) local tv = type(v) return tv == 'number' or tv == 'string' or tv == 'boolean' end
-- antes de dressing.build: deja lista la caché si vale para este tramo
function M.cacheLoad(ev, stg, t)
  M.cacheData = nil
  if not (M.CACHE_ON and ev and stg and t and t.pts and #t.pts > 1) then return false end
  local j = jsonReadFile(cacheFile(ev, stg))
  if type(j) ~= 'table' or type(j.items) ~= 'table' then return false end
  if j.rules ~= rulesKey() or j.track ~= trackKey(t) then
    log('I', TAG, 'dress cache: out of date for ' .. tostring(ev) .. '/' .. tostring(stg) .. ' (rules or track changed)')
    return false
  end
  M.cacheData = { t = t, items = j.items, ev = ev, stg = stg }
  return true
end
function M.cacheEnqueue()
  local D = M.cacheData
  if not D then return 0 end
  local n = 0
  for _, w in ipairs(D.items) do
    local o = {}
    for k, v in pairs(w.o or {}) do o[k] = v end
    o.cached = true
    local it = props.add(w.k, w.p[1], w.p[2], w.d[1], w.d[2], w.y, o)
    if it then
      for k, v in pairs(w.f or {}) do it[k] = v end
      it.cacheTag = true
      n = n + 1
    end
  end
  M.cacheEnqueued = n
  log('I', TAG, ('dress cache: %d objects queued from the cache (%s/%s)'):format(n, tostring(D.ev), tostring(D.stg)))
  return n
end
-- al cerrar el tramo (antes de limpiar): si se montó entero, se guarda su decoración
function M.cacheSave(ev, stg, t, force)   -- force: solo para pruebas (guarda aunque falte decoración)
  if not (M.CACHE_ON and ev and stg and t and t.pts) then return false end
  if M.useCache then return false end                     -- ya venía de la caché: no se reescribe
  local pendingDecor = 0
  for _, j in ipairs(jobs) do if j.decor then pendingDecor = pendingDecor + 1 end end
  if not force and (pendingDecor > 0 or (M.decorDropped or 0) > 0 or (M.decorQueued or 0) == 0) then
    log('I', TAG, ('dress cache: not saved for %s/%s (decoration incomplete: %d pending, %d dropped)'):format(tostring(ev), tostring(stg), pendingDecor, M.decorDropped or 0))
    return false
  end
  local out = {}
  for _, it in ipairs(props.all()) do
    if it.cacheTag and it.lat and not it.dead and not it.hidden and not it.capturedGone then
      local nm
      if it.obj then pcall(function() nm = it.obj:getName() end) end
      if not it.obj or (nm and scenetree.findObject(nm)) then
        local o, f = {}, {}
        for k, v in pairs(it.opts or {}) do if prim(v) and k ~= 'cached' then o[k] = v end end
        for k, v in pairs(it) do if not SKIP_FIELDS[k] and prim(v) then f[k] = v end end
        out[#out + 1] = { k = it.kind, p = { it.lat, it.lon }, d = { it.dx or 0, it.dy or 1 }, y = it.yaw, o = o, f = f }
      end
    end
  end
  if #out == 0 then return false end
  jsonWriteFile(cacheFile(ev, stg), { rules = rulesKey(), track = trackKey(t), saved = os.date('%Y-%m-%d %H:%M'), items = out }, false)
  log('I', TAG, ('dress cache: saved %d objects for %s/%s'):format(#out, tostring(ev), tostring(stg)))
  return true
end

-- Simulación de un tramo (sin juego para la geometría, sin crear objetos): cuántos objetos de cada clase lleva, con la
-- anchura de calzada por defecto. Sirve para comprobar que todos los tramos tienen la señalización estándar.
function M.simulate(t, notes, hazards, splitAt)
  M.dry, M.counts = true, {}
  local ok, err = pcall(function()
    M.build(t, notes, hazards, splitAt, { ambience = true, closures = false })
    M.runJobs(math.huge)
  end)
  M.dry = false
  local c = M.counts
  M.counts = nil
  if not ok then return nil, err end
  return c
end


-- (8-dic, Montecarlo SS15 km 1,05-1,2, el usuario: «los objetos no están bien posicionados en la calzada») el montaje se
-- hace al empezar el tramo, cuando BeamNG.Earth aún no tiene cargado el grafo lejos del coche: donde el trazado de
-- rally-maps corta la horquilla (hasta 22 m) los objetos quedaban por el trazado, en el monte. Repaso por delante del
-- coche (< REFIT_M), ya con la carretera cargada: cada objeto se lleva a la carretera de la línea de guía en su mismo
-- punto del tramo, con la misma separación lateral y girado lo que gira la carretera respecto al trazado.
-- MARK:refit-to-road
M.REFIT_M, M.REFIT_MIN_M, M.REFIT_PER_TICK = 450, 1.5, 12
local refitQ = {}
function M.refitTick(dt)
  local st = package.loaded['earthRaid/stage'] and package.loaded['earthRaid/stage'].state()
  local t = st and st.track
  local veh = be:getPlayerVehicle(0)
  local a = api()
  local g = package.loaded['earthRaid/guide']
  if not (t and veh and a and g and g.linePoint) then return end
  local props = require('earthRaid/props')
  local cp = veh:getPosition()
  local done = 0
  for _, it in ipairs(props.all()) do
    if done >= M.REFIT_PER_TICK then break end
    if not it.refit and it.lat and not it.hidden and not it.dead and not it.park and not it.userFixed and not it.userLayout
      and not it.closure and it.kind ~= 'line' and it.kind ~= 'sensor' then
      local x, y = a.toGame(it.lat, it.lon)
      if x and (x - cp.x) ^ 2 + (y - cp.y) ^ 2 < M.REFIT_M ^ 2 then
        done = done + 1
        local ok, moved = pcall(function()
          -- siempre desde la posición original por el trazado (repetir el repaso no lo vuelve a desplazar)
          it.tLat, it.tLon, it.tDx, it.tDy = it.tLat or it.lat, it.tLon or it.lon, it.tDx or it.dx, it.tDy or it.dy
          x, y = a.toGame(it.tLat, it.tLon)
          local lx, ly = geo.toLocal(t, it.tLat, it.tLon)
          local s, dist, i = geo.project(t, lx, ly, 1, 0, #t.pts)
          if not s or s < 5 or s > t.total - 5 or dist > 40 then return 'lejos' end
          -- punto y dirección del trazado y de la carretera (línea de guía) en ese punto del tramo, en coordenadas del juego
          local tx, ty = geo.at(t, s)
          local tx2, ty2 = geo.at(t, math.min(t.total, s + 3))
          local la1, lo1 = geo.toGeo(t, tx, ty)
          local la2, lo2 = geo.toGeo(t, tx2, ty2)
          local Tx, Ty = a.toGame(la1, lo1)
          local Tx2, Ty2 = a.toGame(la2, lo2)
          local R = g.linePoint(a, t, s)
          local R2 = g.linePoint(a, t, math.min(t.total, s + 3))
          if not (Tx and Tx2 and R and R2) then return 'sin datos' end
          local _, _, dR = map.findClosestRoad(R)
          if not dR or dR > 3 then return 'sin carretera' end   -- sin carretera cargada aún: se vuelve a mirar después
          if (R.x - Tx) ^ 2 + (R.y - Ty) ^ 2 < M.REFIT_MIN_M ^ 2 then return 'igual' end
          local tdx, tdy = Tx2 - Tx, Ty2 - Ty
          local rdx, rdy = R2.x - R.x, R2.y - R.y
          local tl, rl = math.sqrt(tdx * tdx + tdy * tdy), math.sqrt(rdx * rdx + rdy * rdy)
          if tl < 0.3 or rl < 0.3 then return 'sin dirección' end
          tdx, tdy, rdx, rdy = tdx / tl, tdy / tl, rdx / rl, rdy / rl
          -- posición relativa al trazado: a lo largo (u) y al lado (v, derecha +)
          local ox, oy = x - Tx, y - Ty
          local u, v = ox * tdx + oy * tdy, ox * tdy - oy * tdx
          local nx, ny = R.x + rdx * u + rdy * v, R.y + rdy * u - rdx * v
          local nla, nlo = a.toGeo(nx, ny, R.z)
          if not nla then return 'sin geo' end
          -- giro: el de la carretera respecto al trazado
          local ang = math.atan2(rdy, rdx) - math.atan2(tdy, tdx)
          local c, sn = math.cos(ang), math.sin(ang)
          if it.tDx and it.tDy then
            it.dx, it.dy = it.tDx * c - it.tDy * sn, it.tDx * sn + it.tDy * c
          end
          it.lat, it.lon = nla, nlo
          if props.reapply then props.reapply(it) elseif props.move then props.move(it, nla, nlo) end
          return 'movido'
        end)
        local res = ok and moved or 'error'
        if res ~= 'sin carretera' and res ~= 'sin datos' then
          it.refit = true
          local okT, why = pcall(M.tidy, it, props)
          if okT and why then M.tidied = (M.tidied or 0) + 1 M.tidyWhy = M.tidyWhy or {} M.tidyWhy[why] = (M.tidyWhy[why] or 0) + 1 end
        end
        if res == 'movido' then M.refitted = (M.refitted or 0) + 1 end
      end
    end
  end
end


-- (8-dic, Montecarlo SS15, el usuario: «quita los objetos innecesarios o mal colocados: mal alineados, en medio de la
-- calzada, sueltos en los quitamiedos; si hay quitamiedos o muros no hacen falta objetos») repaso de limpieza con la
-- carretera ya cargada: fuera lo que pisa la calzada y las barreras/mallas/pacas junto a un quitamiedos o muro; las
-- piezas de fila se alinean con la carretera. Los carteles se quedan (salvo en la calzada). MARK:tidy-road
M.TIDY_ROW = { plasticBarrier = true, plasticBarrierW = true, meshBarricade = true }
M.TIDY_GUARDED = { plasticBarrier = true, plasticBarrierW = true, meshBarricade = true, cushion = true, hayBale = true, hayBale2 = true, barrel = true, cone = true, coneS = true, coneY = true }
M.TIDY_IN_ROAD_PAD_M = 0.4
function M.tidy(it, props)
  if not it.obj or it.hidden or it.userFixed or it.userLayout or it.closure or it.park then return nil end
  local a = api()
  local x, y = a.toGame(it.lat, it.lon)
  if not x then return nil end
  local z = it.z or (core_terrain.getTerrainHeight(vec3(x, y, 0)) or 0)
  local n1, n2 = map.findClosestRoad(vec3(x, y, z))
  local m = map.getMap()
  if not (n1 and n2 and m.nodes[n1] and m.nodes[n2]) then return nil end
  local A, B = m.nodes[n1].pos, m.nodes[n2].pos
  local sx, sy = B.x - A.x, B.y - A.y
  local L2 = sx * sx + sy * sy
  if L2 < 0.01 then return nil end
  local u = math.max(0, math.min(1, ((x - A.x) * sx + (y - A.y) * sy) / L2))
  local qx, qy = A.x + sx * u, A.y + sy * u
  local r = (m.nodes[n1].radius or 3) * (1 - u) + (m.nodes[n2].radius or 3) * u
  local dist = math.sqrt((x - qx) ^ 2 + (y - qy) ^ 2)
  -- en la calzada: fuera (también los carteles)
  if dist < r + M.TIDY_IN_ROAD_PAD_M and it.kind ~= 'line' then props.hide(it) return 'calzada' end
  -- junto a un quitamiedos o muro: sobra
  if M.TIDY_GUARDED[it.kind] and dist < r + 6 and guardedEdge(x, y, z) then props.hide(it) return 'quitamiedos' end
  -- piezas de fila: paralelas a la carretera (se conserva el sentido que tenían)
  if M.TIDY_ROW[it.kind] and it.dx and it.dy then
    local L = math.sqrt(L2)
    local tx, ty = sx / L, sy / L
    -- el eje del objeto es (dx,dy) girado `yaw`; se busca el (dx,dy) que deja ese eje paralelo a la carretera
    local c0 = it.dx * tx + it.dy * ty
    if c0 < 0 then tx, ty = -tx, -ty end
    if math.abs(it.dx * ty - it.dy * tx) > 0.05 then
      it.dx, it.dy = tx, ty
      props.move(it, it.lat, it.lon)
      return 'alineado'
    end
  end
  return nil
end

return M
