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
local M = {}
local TAG = 'earthRaid.steps'

M.SHAPE = '/art/earthRaid/obras/plate.dae'
M.MATS = '/art/earthRaid/obras/main.materials.json'
M.STEP = 1            -- m entre muestras
M.JUMP = 0.35         -- salto de altura en un metro que se considera escalón
M.SMOOTH_N = 8        -- metros seguidos sin saltos para dar por buena la carretera de después
M.SMOOTH_DH = 0.2     -- salto máximo por metro en la carretera buena
M.EDGE_PAD = 6        -- metros de carretera buena antes del escalón en los que empieza la rampa
M.MAX_FIX_LEN = 45    -- trozo más largo que se intenta salvar
M.MAX_GRADE = 0.22    -- pendiente máxima de la rampa
M.HALF_W = 2.5        -- media anchura de la rampa (la que se mide)
M.SEG = 2.5           -- largo máximo de cada placa
M.AHEAD = 450         -- metros por delante del coche que se miran
M.NEAR_M = 130        -- nunca se pone una rampa con el coche más cerca de esto (nada aparece a la vista)
M.PER_TICK = 40       -- muestras por fotograma
M.WARN_M = 350        -- se avisa al jugador de un trozo sin arreglar a esta distancia

local S = { t = nil, upTo = 0, prevH = nil, run = nil, found = {}, objs = {}, matsLoaded = false, serial = 0 }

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
local function surfaceAt(t, s)
  local p, fx, fy = axis(t, s)
  if not p then return nil end
  local th = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(p.x, p.y, 0))
  if not th or th < -15 then return nil end
  local hi, mid
  for _, l in ipairs({ -M.HALF_W, -M.HALF_W / 2, 0, M.HALF_W / 2, M.HALF_W }) do
    local x, y = p.x - fy * l, p.y + fx * l
    local h = be:getSurfaceHeightBelow(vec3(x, y, th + 30))
    if not h or h < -1e5 then return nil end
    hi = math.max(hi or -1e9, h)
    if l == 0 then mid = h end
  end
  return mid, hi, p, fx, fy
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

-- trozos rotos encontrados (para el auditor y el informe): { from, to, rise, fixed, why }
function M.found() return S.found end

function M.set(t)
  if S.t == t then return end   -- (el montaje lo vuelve a llamar al rehacer la meta: no se pierde lo hecho)
  M.clear()
  S.t = t
end

-- mide [from, to] del trazado sin colocar nada (auditor): devuelve los trozos rotos
function M.scanRange(t, from, to)
  local out, prev, run = {}, nil, nil
  for s = math.max(0, from), math.min(t.total, to), M.STEP do
    local mid = surfaceAt(t, s)
    if mid and prev then
      local dh = mid - prev
      if math.abs(dh) > M.JUMP then
        if not run then run = { from = math.max(0, s - M.EDGE_PAD), at = s, rise = 0, smooth = 0 } end
        run.rise = run.rise + dh
        run.maxJump = math.max(run.maxJump or 0, math.abs(dh))
        run.smooth = 0
      elseif run then
        if math.abs(dh) <= M.SMOOTH_DH then run.smooth = run.smooth + M.STEP end
        if run.smooth >= M.SMOOTH_N then
          run.to = s
          out[#out + 1] = run
          run = nil
        end
      end
    end
    prev = mid or prev
  end
  if run then run.to = math.min(t.total, to) out[#out + 1] = run end
  return out
end

local function announce(r)
  local km = r.at / 1000
  local msg = r.fixed and ('Obras en el km %.2f: carretera de BeamNG.Earth rota, salvada con placas de acero'):format(km)
    or ('¡Atención! Obras en el km %.2f: carretera de BeamNG.Earth rota (escalón de %.1f m)'):format(km, math.abs(r.rise))
  pcall(function() ui_message(msg, 8, 'earthRaid_steps', r.fixed and 'info' or 'warning') end)
end

-- durante el tramo: mira por delante del coche, intenta salvar los trozos rotos lejos de la vista y avisa
function M.update(along)
  local t = S.t
  if not (t and along) then return end
  local target = math.min(t.total, along + M.AHEAD)
  local n = 0
  while S.upTo < target and n < M.PER_TICK do
    local s = S.upTo
    S.upTo = S.upTo + M.STEP
    n = n + 1
    local mid = surfaceAt(t, s)
    if not mid then S.upTo = s break end   -- aún sin cargar: se vuelve a intentar en el siguiente fotograma
    if S.prevH then
      local dh = mid - S.prevH
      if math.abs(dh) > M.JUMP then
        if not S.run then S.run = { from = math.max(0, s - M.EDGE_PAD), at = s, rise = 0, smooth = 0 } end
        S.run.rise = S.run.rise + dh
        S.run.smooth = 0
      elseif S.run then
        if math.abs(dh) <= M.SMOOTH_DH then S.run.smooth = S.run.smooth + M.STEP end
        if S.run.smooth >= M.SMOOTH_N then
          S.run.to = s
          S.found[#S.found + 1] = S.run
          log('W', TAG, ('broken road at %.0f-%.0f m (step %.1f m)'):format(S.run.from, S.run.to, S.run.rise))
          S.run = nil
        end
      end
    end
    S.prevH = mid
  end
  for _, r in ipairs(S.found) do
    if not r.tried and r.from - along > M.NEAR_M then
      r.tried = true
      if r.to - r.from > M.MAX_FIX_LEN then r.why = 'too long'
      else
        local ok, info = build(t, r)
        r.fixed, r.why = ok, info
        if not ok and info == 'surface not loaded' then r.tried = false end   -- otra vez cuando haya cargado
      end
      if r.tried then log(r.fixed and 'I' or 'W', TAG, ('broken road at %.0f-%.0f m: %s'):format(r.from, r.to, r.fixed and ('fixed, ' .. tostring(r.why)) or ('NOT fixed: ' .. tostring(r.why)))) end
    end
    if not r.warned and r.tried and r.at - along < M.WARN_M and r.at > along then
      r.warned = true
      announce(r)
    end
  end
end

function M.clear()
  local had = #S.objs > 0
  for _, o in ipairs(S.objs) do pcall(function() o:delete() end) end
  S.t, S.upTo, S.prevH, S.run, S.found, S.objs = nil, 0, nil, nil, {}, {}
  if had then pcall(function() be:reloadStaticCollision(false) end) end
end

return M
