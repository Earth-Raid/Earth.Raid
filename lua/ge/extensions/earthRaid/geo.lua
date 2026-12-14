-- Earth.Raid: geometría de un tramo en metros locales (este, norte) alrededor de su salida. Puro.
local M = {}
local floor = math.floor
local rad, cos, sqrt, max, min = math.rad, math.cos, math.sqrt, math.max, math.min
M.M_PER_DEG = 111195

-- path { {lat, lon}... } -> track { lat0, lon0, k, pts = { {x, y} }, cum = { m }, total }
function M.track(path)
  local lat0, lon0 = path[1][1], path[1][2]
  local k = cos(rad(lat0))
  local t = { lat0 = lat0, lon0 = lon0, k = k, pts = {}, cum = { 0 }, total = 0 }
  for i, p in ipairs(path) do
    t.pts[i] = { (p[2] - lon0) * M.M_PER_DEG * k, (p[1] - lat0) * M.M_PER_DEG }
    if i > 1 then
      local a, b = t.pts[i - 1], t.pts[i]
      t.cum[i] = t.cum[i - 1] + sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
    end
  end
  t.total = t.cum[#t.cum]
  return t
end

-- quita el principio del trazado hasta `along` (la salida pasa a estar ahí); devuelve el trozo quitado como path
-- { {lat, lon}... } (con el punto de corte al final). Mismo origen local (lat0, lon0): toLocal/toGeo siguen valiendo
function M.cutStart(t, along)
  if along <= 0 or along >= t.total then return nil end
  local x, y = M.at(t, along)
  local removed = {}
  local i = 1
  while t.cum[i + 1] and t.cum[i + 1] <= along do i = i + 1 end
  for k = 1, i do removed[#removed + 1] = { M.toGeo(t, t.pts[k][1], t.pts[k][2]) } end
  removed[#removed + 1] = { M.toGeo(t, x, y) }
  local pts, cum = { { x, y } }, { 0 }
  for k = i + 1, #t.pts do
    pts[#pts + 1] = t.pts[k]
    cum[#cum + 1] = t.cum[k] - along
  end
  if #pts >= 2 and cum[2] < 0.01 then table.remove(pts, 2) table.remove(cum, 2) end
  t.pts, t.cum = pts, cum
  t.total = cum[#cum]
  return removed
end

-- corta el trazado en `along` (la meta pasa a estar ahí)
function M.truncate(t, along)
  if along >= t.total or along <= 0 then return end
  local x, y = M.at(t, along)
  local i = 1
  while t.cum[i + 1] and t.cum[i + 1] < along do i = i + 1 end
  for k = #t.pts, i + 1, -1 do t.pts[k], t.cum[k] = nil, nil end
  t.pts[i + 1], t.cum[i + 1] = { x, y }, along
  t.total = along
end

function M.toLocal(t, lat, lon) return (lon - t.lon0) * M.M_PER_DEG * t.k, (lat - t.lat0) * M.M_PER_DEG end
function M.toGeo(t, x, y) return t.lat0 + y / M.M_PER_DEG, t.lon0 + x / (M.M_PER_DEG * t.k) end

-- El punto a `along` metros de la salida y la dirección de marcha allí: x, y, dx, dy (unitario)
function M.at(t, along)
  local n = #t.pts
  along = max(0, min(t.total, along))
  -- MARK:geo-bsearch (14-dic, rendimiento) búsqueda binaria: antes se recorría el trazado desde el principio en cada
  -- consulta (miles de puntos en un tramo de 27 km, y esto se llama miles de veces)
  local cum = t.cum
  local lo, hi = 1, n - 1
  while lo < hi do
    local mid = floor((lo + hi) / 2)
    if cum[mid + 1] < along then lo = mid + 1 else hi = mid end
  end
  local i = lo
  local a, b = t.pts[i], t.pts[i + 1]
  local len = t.cum[i + 1] - t.cum[i]
  local f = len > 0 and (along - t.cum[i]) / len or 0
  local dx, dy = b[1] - a[1], b[2] - a[2]
  local l = sqrt(dx * dx + dy * dy)
  if l < 1e-6 then dx, dy, l = 0, 1, 1 end
  return a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, dx / l, dy / l
end

-- el índice del segmento del trazado en `along` (para dar pista a project)
function M.idx(t, along)
  local cum, n = t.cum, #t.pts
  local lo, hi = 1, n - 1
  while lo < hi do
    local mid = floor((lo + hi) / 2)
    if cum[mid + 1] < along then lo = mid + 1 else hi = mid end
  end
  return lo
end

-- La dirección de marcha suavizada en `along` (entre along-back y along+fwd)
function M.dirAt(t, along, span)
  -- salida con línea marcada por el usuario (stage.lua, MARK:user-start-line): su dirección fija
  if t.startDir and along <= 0.5 then return t.startDir[1], t.startDir[2] end
  span = span or 12
  local x1, y1 = M.at(t, max(0, along - span))
  local x2, y2 = M.at(t, min(t.total, along + span))
  local dx, dy = x2 - x1, y2 - y1
  local l = sqrt(dx * dx + dy * dy)
  if l < 1e-6 then local _, _, ax, ay = M.at(t, along) return ax, ay end
  return dx / l, dy / l
end

-- Proyección de (x, y) sobre el trazado cerca del tramo `hint` (índice): along, lateral (m), índice
function M.project(t, x, y, hint, back, fwd)
  local n = #t.pts
  local i0 = max(1, (hint or 1) - (back or 6))
  local i1 = min(n - 1, (hint or 1) + (fwd or 40))
  local best, bAlong, bi = 1e18, 0, i0
  for i = i0, i1 do
    local a, b = t.pts[i], t.pts[i + 1]
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local l2 = dx * dx + dy * dy
    local f = l2 > 0 and ((x - a[1]) * dx + (y - a[2]) * dy) / l2 or 0
    f = max(0, min(1, f))
    local px, py = a[1] + dx * f, a[2] + dy * f
    local d2 = (x - px) ^ 2 + (y - py) ^ 2
    if d2 < best then best, bAlong, bi = d2, t.cum[i] + sqrt(l2) * f, i end
  end
  return bAlong, sqrt(best), bi
end

-- MARK:geo-bsearch: proyección solo en el trozo del trazado entre along-span y along+span (project con todo el
-- trazado recorre miles de puntos: 14-dic, vigilante de rendimiento, cada malla del perímetro lo hacía seis veces)
function M.projectNear(t, x, y, along, span)
  local i0 = M.idx(t, max(0, along - span))
  local i1 = M.idx(t, min(t.total, along + span))
  return M.project(t, x, y, i0, 0, i1 - i0 + 1)
end

-- El reloj del rally es la hora del mapa (scenetree.tod: 0 = mediodía, 0.5 = medianoche), no la del ordenador
-- (19-nov: el reloj marcaba las 19:36 con el sol de las 9 de la mañana). Sin escena de hora, la del ordenador.
-- (3-dic, el usuario: «el reloj de salida se queda en 60») con la hora del mapa parada (tod.play = false) el reloj del
-- rally no avanzaba y la salida no llegaba nunca: si la hora no cambia en 1,5 s, el reloj sigue solo desde ella, en
-- tiempo real, hasta que la hora del mapa vuelva a moverse o la cambien. MARK:clock-tod-frozen
local fz = {}
function M.dayClock()
  local ok, v = pcall(function() local t = scenetree.tod return t and t.time end)
  if ok and type(v) == 'number' then
    local secs = math.floor(((v + 0.5) % 1) * 86400 + 0.5) % 86400
    local now = (os.clockhp and os.clockhp()) or os.clock()
    if fz.v ~= v then fz.v, fz.base, fz.run, fz.last = v, secs, 0, now end
    -- (con el juego en pausa no corre)
    local paused = simTimeAuthority and simTimeAuthority.getPause and simTimeAuthority.getPause()
    if not paused then fz.run = fz.run + math.max(0, math.min(1, now - (fz.last or now))) end
    fz.last = now
    if fz.run > 1.5 then return math.floor(fz.base + fz.run) % 86400 end
    return secs
  end
  local tm = os.date('*t')
  return tm.hour * 3600 + tm.min * 60 + tm.sec
end
function M.setDayClock(secs)
  pcall(function() local t = scenetree.tod if t then t.time = ((secs % 86400) / 86400 + 0.5) % 1 end end)
end

return M
