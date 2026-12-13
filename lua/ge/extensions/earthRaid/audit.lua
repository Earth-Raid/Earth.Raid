-- Earth.Raid: control de calidad automático de los tramos (18-nov, el usuario: "comprueba que todos los tramos
-- cumplan la norma"). Para cada tramo: viaje a la salida con la carga normal, se mide el control horario y la salida;
-- viaje a la meta, se mide la meta y el STOP; se cuentan los objetos que han quedado en la calzada. Mueve el coche del
-- jugador: solo cuando no esté jugando. Resultado en /settings/earthRaid/audit.json y en el log (tag earthRaid.audit).
local M = {}
local TAG = 'earthRaid.audit'

local props = require('earthRaid/props')
local dressing = require('earthRaid/dressing')
local geo = require('earthRaid/geo')
local phys = require('earthRaid/phys')

M.FILE = '/settings/earthRaid/audit.json'
M.LINE_OK_M = 1.6            -- el centro de una línea, a menos de esto del eje de la carretera
M.ALIGN_OK = 0.6             -- 1 - |coseno| entre la línea y la carretera (1 = cruzada del todo)
-- (7-dic, el usuario tras Kefalari: «la mitad del tramo va por el monte... actualiza el auditor para verificar si el tramo es
-- conducible») recorrido del tramo entero a saltos: el coche viaja cada DRV_SPAN_M (BeamNG.Earth carga allí el suelo y las
-- carreteras) y se mira cada DRV_STEP_M del trazado si hay carretera del mapa a menos de DRV_ROAD_M. Menos de DRV_MIN_OK
-- del tramo con carretera, o un trozo seguido sin ella de más de DRV_GAP_MAX_M = no conducible. MARK:audit-drivable
M.DRIVABLE = true
M.WORKS_FILE = '/settings/earthRaid/obras_registro.json'   -- (8-dic) registro de obras: cada auditoría añade una entrada por tramo
M.DRV_SPAN_M = 1000
M.DRV_STEP_M = 10
M.DRV_ROAD_M = 15
M.DRV_MIN_OK = 0.85
M.DRV_GAP_MAX_M = 400
M.DRV_NEAR_M = 80
-- (7-dic, decisión de Ramiro: «monte y bosque») un trozo sin carretera solo cuenta en contra si va por pendiente o
-- bosque: sobre un río helado o terreno llano y abierto el camino generado vale (Suecia SS2). Se marca «difícil» el
-- punto sin carretera con pendiente a lo largo > DRV_GRADE, ladera de través > DRV_CROSS, o DRV_TREES árboles a menos
-- de DRV_TREE_R. No conducible: más de DRV_HARD_GAP_M seguidos difíciles o más de DRV_HARD_PCT del tramo. MARK:audit-hard-ground
M.DRV_GRADE = 0.12
M.DRV_CROSS = 0.25
M.DRV_TREES = 2
M.DRV_TREE_R = 6
M.DRV_HARD_GAP_M = 300
M.DRV_HARD_PCT = 0.10
M.DRV_WAIT_S = 60
M.DRV_RETRY_S = 50
M.DRV_REACH_M = 520
M.SETTLE_S = 30              -- espera tras un viaje para que carguen carreteras y terreno
M.JOBS_S = 130               -- espera máxima a que se monte la zona (tras soltar los trabajos retenidos)
M.BUILD_S = 12               -- y un momento más para que se creen los objetos
M.LINE_KINDS = { line = true }
M.BOARD_KINDS = { tc = true, start = true, finish = true, stop = true, tcEntry = true, finishEntry = true }   -- carteles
M.BOARD_OK_M = 1.0           -- (28-nov, norma del usuario) un cartel, a menos de 1 m del borde de la calzada (antes 3)
-- (29-nov, auditoría) normas nuevas que se miden también
M.SENSORS_MIN = 2            -- sensores obligatorios en la línea de salida y en la de meta (uno a cada lado)
M.SENSOR_NEAR_M = 8          -- a esta distancia del centro de la línea
M.TC_ENTRY_MIN_M = 20        -- el aviso amarillo, al menos esto antes del cartel del TC (norma: 25)
M.FINISH_ENTRY_M = { 60, 140 }   -- el aviso de meta, a esta distancia de la meta (norma: 100)
M.STOP_M = { 140, 320 }      -- el STOP, a esta distancia de la meta (norma: 150-300)
M.TC_KIT = { table = 1, laptop = 1, extinguisher = 1, chair = 1 }   -- el puesto del TC (como Utah), a menos de 15 m
-- (Utah, mainPrefab) el semáforo, a esta distancia EN LÍNEA RECTA del centro de la línea de salida: 6,3-9,4 m en sus 4
-- salidas (5,8-7,4 m es solo el avance; antes se comparaba la recta con el avance y salían falsos fallos)
M.TREE_M = { 5.7, 9.9 }
M.ROAD_OK = { cone = true, coneS = true, line = true, laptop = true, sensor = true, tc = true, start = true, finish = true, stop = true,
  finishEntry = true, tcEntry = true, sndCrowd = true, sndCheer = true, sndGenerator = true, lamp = true }

local A = nil   -- la auditoría en marcha

local function api() return rawget(_G, 'beamngEarth_api') end
local function main() return rawget(_G, 'earthRaid_main') end
local function stage() return require('earthRaid/stage') end

-- posición y dirección (eje Y del objeto) de un objeto
local function objDir(obj)
  local ok, d = pcall(function() return obj:getTransform():getColumn(1) end)
  if ok and d then return d.x, d.y end
  return nil
end

-- la carretera más cercana a (x, y): del grafo del juego o, donde no la hay (pistas de tierra que el mapa no tiene),
-- la virtual del tramo (índice de props): distancia al eje, radio y dirección del segmento
local function roadAt(x, y, z)
  local graphRes
  local n1, n2, d = props.nearestRoad(x, y, z, 60)
  local m = map.getMap()
  if n1 and n2 and m.nodes[n1] and m.nodes[n2] then
    local a, b = m.nodes[n1].pos, m.nodes[n2].pos
    -- el radio en el punto (entre el de los dos nodos; junto a un nodo, el suyo si es mayor), como dressing.edgeGuard:
    -- con el del primer nodo, lo que está junto a una calle estrecha que sale de un cruce ancho contaba como en la calzada
    local sx, sy = b.x - a.x, b.y - a.y
    local L2 = sx * sx + sy * sy
    local u = L2 > 0.01 and math.max(0, math.min(1, ((x - a.x) * sx + (y - a.y) * sy) / L2)) or 0
    local r1, r2 = m.nodes[n1].radius or 3, m.nodes[n2].radius or 3
    local r = math.max(r1 + (r2 - r1) * u, u < 0.5 and r1 or r2)
    graphRes = { d, r, sx, sy }
  end
  -- (3-dic, auditoría: Suecia SS8, aviso de meta «a 23-27 m de la carretera») donde el tramo va por una pista que el
  -- grafo no tiene, la carretera más cercana es la virtual del tramo aunque haya una del grafo a menos de 60 m
  -- MARK:audit-virtual-road
  local best = nil
  for _, sg in ipairs(props.roadsAt(x, y) or {}) do
    if sg.virtual then
      local sx, sy = sg.bx - sg.ax, sg.by - sg.ay
      local L2 = sx * sx + sy * sy
      local u = L2 > 0.01 and math.max(0, math.min(1, ((x - sg.ax) * sx + (y - sg.ay) * sy) / L2)) or 0
      local dd = math.sqrt((x - sg.ax - sx * u) ^ 2 + (y - sg.ay - sy * u) ^ 2)
      if not best or dd < best[1] then best = { dd, sg.ra + (sg.rb - sg.ra) * u, sx, sy } end
    end
  end
  if best and (not graphRes or best[1] < graphRes[1]) then return best[1], best[2], best[3], best[4], true end
  if graphRes then return graphRes[1], graphRes[2], graphRes[3], graphRes[4], false end
  return nil
end

-- distancia del centro de un objeto al eje de la carretera más cercana, su radio y la alineación con ella
local function roadRel(obj)
  local q = obj:getPosition()
  local d, r, sx, sy = roadAt(q.x, q.y, q.z)
  if not d then return nil end
  local L = math.sqrt(sx * sx + sy * sy)
  local align = nil
  local ox, oy = objDir(obj)
  if ox and L > 0.1 then
    local ol = math.sqrt(ox * ox + oy * oy)
    if ol > 0.01 then align = math.abs((ox * sx + oy * sy) / (L * ol)) end
  end
  return d, r, align
end

-- lo que hay montado cerca de (x, y): las líneas y lo que está en la calzada
-- (26-nov) al conducir, el repaso (dressing.recheck/edgeGuard) aparta lo que pisa la calzada mientras el coche se acerca;
-- la auditoría llega de golpe y lo mediría sin repasar: se repasa como en la carga antes de medir
local function guardNow()
  local a = api()
  local pl, po = a and a.position and a.position()
  if not pl then return end
  dressing.forceGuard = true
  for _ = 1, 4 do pcall(dressing.recheck, pl, po) end
  dressing.forceGuard = nil
end

local function measure(cx, cy, radius)
  local lines, onRoad, hidden = {}, {}, 0
  local pos, solid = {}, 0
  local a = api()
  for _, it in ipairs(props.all()) do
    if it.obj and it.kind then
      local q = it.obj:getPosition()
      if (q.x - cx) ^ 2 + (q.y - cy) ^ 2 < radius * radius then
        if not it.hidden or phys.isLive(it) then
          pos[it.kind] = pos[it.kind] or {}
          table.insert(pos[it.kind], { q.x, q.y })
        end
        -- (28-nov, decisión del usuario) vallas rojas y blancas sin colisión forzada, como Utah
        if (it.kind == 'plasticBarrier' or it.kind == 'plasticBarrierW') and not it.closure then
          local okC, ct = pcall(function() return it.obj:getField('collisionType', 0) end)
          if okC and ct == 'Visible Mesh' then solid = solid + 1 end
        end
        -- (un cartel con física cerca del coche tiene el estático oculto: sigue contando, con su posición)
        if it.hidden and not phys.isLive(it) then hidden = hidden + 1
        elseif it.line and it.lat2 then
          -- una línea pintada (DecalRoad de borde a borde): su centro en el eje y cruzada a la carretera
          local mx, my = a.toGame((it.lat + it.lat2) / 2, (it.lon + it.lon2) / 2, 0)
          local ex, ey = a.toGame(it.lat2, it.lon2, 0)
          if mx then
            local _, _, gz = props.ground((it.lat + it.lat2) / 2, (it.lon + it.lon2) / 2)
            local d, r, sx, sy = roadAt(mx, my, gz or q.z)
            local perp = nil
            if d then
              local lx, ly = ex - mx, ey - my
              local L1, L2 = math.sqrt(sx * sx + sy * sy), math.sqrt(lx * lx + ly * ly)
              if L1 > 0.1 and L2 > 0.1 then perp = 1 - math.abs((sx * lx + sy * ly) / (L1 * L2)) end
              -- (3-dic, auditoría: TSN ruta-C y Sierra Morena SS1) en un cruce el segmento más cercano al centro de la línea
              -- puede ser la calle que sale de lado: cuenta el tramo de calzada (a < 3 m) al que la línea va más cruzada
              -- MARK:audit-align-junction
              if perp and perp < M.ALIGN_OK and L2 > 0.1 then
                for _, sg in ipairs(props.roadsAt(mx, my) or {}) do
                  local ux, uy = sg.bx - sg.ax, sg.by - sg.ay
                  local U2 = ux * ux + uy * uy
                  if U2 > 0.25 then
                    local u = math.max(0, math.min(1, ((mx - sg.ax) * ux + (my - sg.ay) * uy) / U2))
                    local dd = math.sqrt((mx - sg.ax - ux * u) ^ 2 + (my - sg.ay - uy * u) ^ 2)
                    if dd < 3 then
                      local p2 = 1 - math.abs((ux * lx + uy * ly) / (math.sqrt(U2) * L2))
                      if p2 > perp then perp = p2 end
                    end
                  end
                end
              end
            end
            lines[#lines + 1] = { kind = 'line', d = d, r = r, align = perp, x = math.floor(mx), y = math.floor(my) }
          end
        else
          local d, r, align = roadRel(it.obj)
          if M.BOARD_KINDS[it.kind] then
            lines[#lines + 1] = { kind = it.kind, d = d, r = r, align = nil, x = math.floor(q.x), y = math.floor(q.y), board = true }
          elseif d and r and d < r and not M.ROAD_OK[it.kind] and not it.closure then
            -- dentro de la línea de borde (el asfalto sigue ~0,6 m más allá del radio del grafo)
            onRoad[#onRoad + 1] = { kind = it.kind, d = d, r = r, x = math.floor(q.x), y = math.floor(q.y) }
          end
        end
      end
    end
  end
  return lines, onRoad, hidden, pos, solid
end

-- cuántos objetos de un tipo hay a menos de r m de (x, y), y la distancia al más cercano
local function near(pos, kind, x, y, r)
  local n, best = 0, nil
  for _, q in ipairs(pos[kind] or {}) do
    local d = math.sqrt((q[1] - x) ^ 2 + (q[2] - y) ^ 2)
    if d < r then n = n + 1 end
    if not best or d < best then best = d end
  end
  return n, best
end
local function add(res, msg) res.problems[#res.problems + 1] = msg end
-- (29-nov) el centro de una línea, el de la línea pintada más cercana (a menos de 30 m) al punto del tramo: el punto del
-- tramo (S.line, el final del trazado) puede quedar a varios metros de la línea montada, que se ajusta a la carretera, y
-- se medían sensores y semáforo desde ahí (Suecia SS2: a 7,6 m, «1 sensor» con los dos puestos). MARK:audit-line-centre
local function lineCentre(lines, x, y)
  local bx, by, bd = x, y, 30 * 30
  for _, l in ipairs(lines) do
    if l.kind == 'line' and l.x then
      local d = (l.x + 0.5 - x) ^ 2 + (l.y + 0.5 - y) ^ 2
      if d < bd then bx, by, bd = l.x + 0.5, l.y + 0.5, d end
    end
  end
  return bx, by
end
local function lineOk(l)
  if not l.d then return false, 'no road' end
  if l.board then
    if l.d > (l.r or 3) + M.BOARD_OK_M then return false, ('%.1f m from the road edge'):format(l.d - (l.r or 3)) end
    return true
  end
  if l.d > M.LINE_OK_M then return false, ('%.1f m off the axis'):format(l.d) end
  return true
end

local function gazeboNear(cx, cy)
  for _, it in ipairs(props.all()) do
    if it.obj and it.kind == 'gazebo3x3' and not it.hidden then
      local q = it.obj:getPosition()
      if (q.x - cx) ^ 2 + (q.y - cy) ^ 2 < 30 * 30 then return true end
    end
  end
  return false
end

local function save()
  if not A then return end
  pcall(function()
    FS:directoryCreate('/settings/earthRaid')
    jsonWriteFile(M.FILE, { startedAt = A.startedAt, done = A.done, results = A.results }, true)
  end)
end

local function teleport(lat, lon)
  local v = be:getPlayerVehicle(0)
  local x, y, z = props.ground(lat, lon)
  if not (v and x) then return false end
  v:setPositionRotation(x, y, z + 0.6, 0, 0, 0, 1)
  pcall(function() v:queueLuaCommand('obj:requestReset(RESET_PHYSICS)') end)
  return true
end

local function next_()
  A.i = A.i + 1
  A.step, A.t = 'begin', 0
end

local function finishStage(res)
  res.ok = #res.problems == 0
  A.results[#A.results + 1] = res
  log(res.ok and 'I' or 'W', TAG, ('%s / %s: %s'):format(res.event, res.stage, res.ok and 'OK' or table.concat(res.problems, '; ')))
  save()
  pcall(function() main().uiCancelStage() end)
  next_()
end

-- Empieza: list = { { eventId, stageId, reverse }... } o nil (todos los tramos de todos los eventos)
function M.run(list)
  local mn = main()
  if not mn then return false end
  if not list then
    list = {}
    for _, e in ipairs(mn.events and mn.events() or {}) do
      local full = mn.event(e.id)
      for _, s in ipairs(full and full.stages or {}) do list[#list + 1] = { full.id, s.id, false } end
    end
  end
  A = { list = list, i = 1, step = 'begin', t = 0, results = {}, startedAt = os.date('%Y-%m-%d %H:%M') }
  pcall(function() mn.uiCancelStage() end)
  log('I', TAG, ('audit: %d stages'):format(#list))
  return true
end
function M.stop() if A then A.done = true save() end A = nil end
-- (29-nov) resumen corto para leer el resultado sin el JSON entero: cuántos OK, y los fallos agrupados por tipo
-- (el texto del fallo sin números), con los tramos en que salen. MARK:audit-summary
function M.summary(file)
  local d = jsonReadFile(file or M.FILE)
  if not d or not d.results then return 'no results' end
  local ok, groups, order = 0, {}, {}
  for _, r in ipairs(d.results) do
    if r.ok then ok = ok + 1 end
    for _, pr in ipairs(r.problems or {}) do
      local key = pr:gsub('%-?%d+[%.,]?%d*', '#'):gsub('@#,#', ''):gsub(' at #,#', '')
      if not groups[key] then groups[key] = {} order[#order + 1] = key end
      table.insert(groups[key], (r.event or '?'):gsub('^imp%-', ''):sub(1, 14) .. '/' .. tostring(r.stage))
    end
  end
  local out = { ('%d/%d OK%s'):format(ok, #d.results, d.done and '' or ' (running)') }
  for _, k in ipairs(order) do out[#out + 1] = ('%s x%d: %s'):format(k, #groups[k], table.concat(groups[k], ' ')) end
  return table.concat(out, '\n')
end
-- el detalle de un tramo
function M.detail(stageId, file)
  local d = jsonReadFile(file or M.FILE)
  for _, r in ipairs(d and d.results or {}) do
    if tostring(r.stage) == tostring(stageId) then return table.concat(r.problems or {}, '; ') end
  end
  return 'not found'
end
-- (29-nov) el parque de asistencia en una línea: boxes, coche contra los postes de las carpas (caja orientada; cada 3x6 son
-- dos armazones 3x3: postes en x = -3, 0, 3 e y = ±1,5), casetas del TC0 frente a la salida, conos del TC0, asfalto.
-- Para la auditoría sin mandar código al juego: audit.park(). MARK:audit-park
function M.park()
  local sp = require('earthRaid/servicepark')
  local d = require('earthRaid/dressing')
  local t = sp.tcSpot
  local poles, n, c = {}, 0, {}
  for _, o in pairs(props.all()) do
    if o.obj and not o.hidden then n = n + 1 c[o.kind] = (c[o.kind] or 0) + 1 end
    if o.kind and o.kind:match('^gazebo3x6') and o.obj then
      local tr = o.obj:getTransform()
      local P, X, Y = tr:getColumn(3), tr:getColumn(0), tr:getColumn(1)
      for _, lx in ipairs({ -3, 0, 3 }) do for _, ly in ipairs({ -1.5, 1.5 }) do
        poles[#poles + 1] = { P.x + X.x * lx + Y.x * ly, P.y + X.y * lx + Y.y * ly }
      end end
    end
  end
  local m = {}
  for _, v in ipairs(getAllVehicles()) do
    local wb = v:getWorldBox()
    local cx, cy = (wb.minExtents.x + wb.maxExtents.x) / 2, (wb.minExtents.y + wb.maxExtents.y) / 2
    local h = v:getSpawnWorldOOBB():getHalfExtents()
    local f = v:getDirectionVector()
    local nn = math.sqrt(f.x ^ 2 + f.y ^ 2)
    local fx, fy = f.x / nn, f.y / nn
    local hw, hl = math.min(h.x, h.y), math.max(h.x, h.y)
    local best = math.huge
    for _, q in ipairs(poles) do
      local dx, dy = q[1] - cx, q[2] - cy
      local a1, b1 = math.abs(dx * fx + dy * fy) - hl, math.abs(-dx * fy + dy * fx) - hw
      local dd = (a1 < 0 and b1 < 0) and -math.min(-a1, -b1) or math.sqrt(math.max(a1, 0) ^ 2 + math.max(b1, 0) ^ 2)
      best = math.min(best, dd)
    end
    if best < 20 then m[#m + 1] = ('%.2f'):format(best) end
  end
  local ang = {}
  if t then
    for _, o in pairs(props.all()) do
      if o.obj and not o.hidden and o.kind == 'gazebo3x3' then
        local X = o.obj:getTransform():getColumn(0)
        ang[#ang + 1] = ('%.0f'):format(math.deg(math.acos(math.min(1, math.abs(X.x * t.ux + X.y * t.uy)))))
      end
    end
  end
  local cones = 0
  for _, o in ipairs(d.tc0Cones or {}) do if not o.dead and not o.hidden then cones = cones + 1 end end
  local boxes = ((c.gazebo3x6 or 0) + (c.gazebo3x6b or 0) + (c.gazebo3x6r or 0)) / 2
  local minPole = math.huge
  for _, x in ipairs(m) do minPole = math.min(minPole, tonumber(x)) end
  local bad = {}
  if boxes < 1 then bad[#bad + 1] = 'no boxes' end
  if minPole < 0.3 then bad[#bad + 1] = 'car vs pole ' .. ('%.2f'):format(minPole) end
  if not t then bad[#bad + 1] = 'no TC0' end   -- (el asfalto se informa: los parques manuales pueden salir por tierra)
  return ('%s | boxes %d | coche-postes %s | casetas %s deg | conos TC0 %d | TC0 asfalto %s | objetos %d'):format(
    #bad == 0 and 'OK' or ('FALLO: ' .. table.concat(bad, ', ')), boxes, table.concat(m, ' '), table.concat(ang, ' '), cones,
    tostring(t and sp.isPaved(t.x, t.y)), n)
end
function M.onTeleported() if A then A.teleported = true end end
function M.active() return A ~= nil end
function M.state() return A and { i = A.i, n = #A.list, step = A.step, results = #A.results, pausedS = A.pausedS } or nil end

local function hardGround(t, sv, gx, gy)
  local a = api()
  local function hAt(s2, side)
    local x, y = geo.at(t, math.max(0, math.min(t.total, s2)))
    if side ~= 0 then
      local dx, dy = geo.dirAt(t, s2)
      x, y = x - dy * side, y + dx * side
    end
    local la, lo = geo.toGeo(t, x, y)
    local qx, qy = a.toGame(la, lo, 0)
    return qx and core_terrain.getTerrainHeight(vec3(qx, qy, 0)) or nil
  end
  local h1, h2 = hAt(sv - 5, 0), hAt(sv + 5, 0)
  if h1 and h2 and math.abs(h2 - h1) / 10 > M.DRV_GRADE then return true, 'grade' end
  local l, r = hAt(sv, -6), hAt(sv, 6)
  if l and r and math.abs(r - l) / 12 > M.DRV_CROSS then return true, 'cross' end
  local n = 0
  -- (7-dic) el círculo es en 3D: con z = 0 no encontraba ningún árbol (a cientos de metros de altura)
  local gz = core_terrain.getTerrainHeight(vec3(gx, gy, 0)) or 0
  for _, name in ipairs(scenetree.findClassObjects('Forest') or {}) do
    local f = scenetree.findObject(name)
    local ok, items = pcall(function() return f:getData():getItemsCircle(vec3(gx, gy, gz), M.DRV_TREE_R) end)
    if ok and items then n = n + #items end
    if n >= M.DRV_TREES then return true, 'trees' end
  end
  return false
end

function M.update(dt)
  if not A then return end
  -- BeamNG.Earth pausa el juego mientras carga el terreno (depende del PC y la conexión): ese tiempo no cuenta y no
  -- se toca nada (19-nov: quitar la pausa dejaba el coche cayendo por el mapa en bucle)
  if simTimeAuthority.getPause() then A.pausedS = (A.pausedS or 0) + (dt or 0) return end
  A.t = A.t + (dt or 0)
  local mn, st = main(), stage()
  local item = A.list[A.i]
  if not item then
    A.done = true
    save()
    log('I', TAG, 'audit finished: ' .. #A.results .. ' stages')
    A = nil
    return
  end
  if A.step == 'begin' then
    A.res = { event = item[1], stage = item[2], problems = {}, cut = 0 }
    local keep = mn.PLAY_TELEPORT_M
    mn.PLAY_TELEPORT_M = 0
    local ok, err = pcall(mn.uiPlay, item[1], item[2], item[3], true)
    mn.PLAY_TELEPORT_M = keep
    if not ok then A.res.problems[#A.res.problems + 1] = 'uiPlay: ' .. tostring(err) finishStage(A.res) return end
    A.step, A.t = 'loading', 0
    A.retries = A.retries or 0
  elseif A.step == 'loading' then
    local L = require('earthRaid/loader')
    if not L.active() and A.t > 2 then
      if not st.state() then
        -- el viaje puede negarse mientras el mapa carga el suelo ("Loading the ground"): otra vez en 15 s, hasta 8 veces
        if A.retries < 8 then
          A.retries = A.retries + 1
          A.step, A.t = 'retryWait', 0
          return
        end
        A.res.problems[#A.res.problems + 1] = 'stage did not start' finishStage(A.res) return
      end
      A.step, A.t = 'startSettle', 0
    elseif A.t > 240 then A.res.problems[#A.res.problems + 1] = 'loading timed out' finishStage(A.res) return end
  elseif A.step == 'retryWait' then
    if A.t < 15 then return end
    local keep = mn.PLAY_TELEPORT_M
    mn.PLAY_TELEPORT_M = 0
    pcall(mn.uiPlay, item[1], item[2], item[3], true)
    mn.PLAY_TELEPORT_M = keep
    A.step, A.t = 'loading', 0
  elseif A.step == 'startSettle' then
    -- primero junto a la salida (lo de allí se recomprueba al acercarse, como al conducir), luego la medida
    if A.t < 6 then return end
    if not A.atLine then
      A.atLine = true
      local S0 = st.state()
      if S0 and S0.line then teleport(S0.line.lat, S0.line.lon) end
      A.t = 0
      return
    end
    if A.t < 8 then return end
    A.atLine = nil
    if A.onlyDrivable then A.drv = nil A.step, A.t = 'drvNext', 0 return end
    local S = st.state()
    local t = S.track
    local a = api()
    local tx, ty = a.toGame(S.tcLat, S.tcLon, 0)
    guardNow()
    local lines, onRoad, _, pos, solid = measure(tx, ty, 300)
    A.res.cut = (t.cutStart or 0)
    A.res.startInfo = t.startInfo
    local seen = {}
    local sx, sy = a.toGame(S.line.lat, S.line.lon, 0)
    for _, l in ipairs(lines) do
      local nearStart = sx and (l.x - sx) ^ 2 + (l.y - sy) ^ 2 < 30 * 30
      if l.kind == 'tc' or l.kind == 'tcEntry' or l.kind == 'start' or (l.kind == 'line' and nearStart) then
        local name = l.kind == 'line' and 'start' or l.kind
        seen[name] = true
        local ok, why = lineOk(l)
        if not ok then A.res.problems[#A.res.problems + 1] = ('%s %s %s at %d,%d'):format(name, l.board and 'board' or 'line', why, l.x, l.y) end
        if not l.board and l.align and l.align < M.ALIGN_OK then A.res.problems[#A.res.problems + 1] = ('%s line misaligned (%.2f)'):format(name, l.align) end
      end
    end
    -- (26-nov) un circuito (meta junto a la salida) sale en parrilla, sin TC ni STOP: no es un fallo
    A.circuit = S.circuit == true
    for _, k in ipairs({ 'tc', 'start' }) do if not seen[k] and not (A.circuit and k == 'tc') then A.res.problems[#A.res.problems + 1] = 'no ' .. k end end
    if not A.circuit and not gazeboNear(tx, ty) then A.res.problems[#A.res.problems + 1] = 'no gazebo at the time control' end
    -- (29-nov) normas nuevas: sensores de la salida, aviso del TC, puesto completo, vallas sin colisión forzada
    -- (2-dic, norma del usuario) salida y meta en el mismo sitio (< 20 m) o circuito: la línea lleva los dos juegos;
    -- si no, una salida solo los de salida y una meta solo los de meta. MARK:audit-signs-by-role
    A.both = A.circuit
    pcall(function()
      local ex, ey = geo.at(t, t.total)
      local ela, elo = geo.toGeo(t, ex, ey)
      local gx0, gy0 = a.toGame(ela, elo, 0)
      if sx and gx0 and (gx0 - sx) ^ 2 + (gy0 - sy) ^ 2 < 400 then A.both = true end
    end)
    if sx then
      sx, sy = lineCentre(lines, sx, sy)
      local ns = near(pos, 'sensor', sx, sy, M.SENSOR_NEAR_M)
      if ns < M.SENSORS_MIN then add(A.res, ('start sensors: %d (min %d)'):format(ns, M.SENSORS_MIN)) end
      if not A.both and near(pos, 'finish', sx, sy, 4) > 0 then add(A.res, 'finish signs at a start-only line') end
      -- (29-nov) como Utah: semáforo a 5,8-7,4 m de la línea, pizarra junto a la línea, END OF AREA cerca. MARK:audit-start-utah
      if not A.circuit then
        local _, dT = near(pos, 'tree', sx, sy, 20)
        if not dT then add(A.res, 'no start clock')
        elseif dT < M.TREE_M[1] or dT > M.TREE_M[2] then add(A.res, ('start clock at %.1f m (Utah 6.3-9.4)'):format(dT)) end
        local _, dB = near(pos, 'board1', sx, sy, 10)
        -- (2-dic) con la línea marcada por el usuario, más ancha que la calzada, la pizarra va en su extremo
        -- (3-dic, Sierra Morena SS1: calzada de 10 m) y en una calzada ancha, a su borde
        local hw0 = 0
        pcall(function() hw0 = require('earthRaid/dressing').hwAt(t, 0) or 0 end)
        if not dB or dB > 5 + math.max(0, (t.startHalfW or 0) - 2, hw0 - 3) then add(A.res, 'no start board next to the line') end
        local _, dA = near(pos, 'endArea', sx, sy, 60)
        if not dA or dA > 30 then add(A.res, 'no END OF AREA board after the start') end
      end
    end
    -- (11-dic, Trans Sierra Nevada SS5: el TC quedó 60 m PASADA la salida, en el propio tramo, y no se avisó)
    -- el TC tiene que estar ANTES de la salida: si cae sobre el tramo (proyección dentro y a menos de 15 m del eje),
    -- fallo grave. MARK:audit-tc-before-start
    if not A.circuit then
      pcall(function()
        local la, lo = a.toGeo(tx, ty, 0)
        local lx, ly = geo.toLocal(t, la, lo)
        local al, d = geo.project(t, lx, ly, 1, 0, #t.pts)
        if al and d and al > 8 and al < t.total - 50 and d < 15 then
          A.res.problems[#A.res.problems + 1] = ('TC AFTER the start, on the stage (%.0f m in): you drive through it'):format(al)
        end
      end)
    end
    if not A.circuit then
      local _, dTc = near(pos, 'tc', tx, ty, 30)
      local _, dEntry = near(pos, 'tcEntry', tx, ty, 200)
      -- (2-dic) por el camino que llega al TC, como el STOP: en línea recta, con una curva entre medias, salía a 14-18 m
      -- (Suecia shakedown y SS8). MARK:audit-tcentry-path
      if dEntry and t.before then
        pcall(function()
          local bt = t.before
          local function alongOf(x, y)
            local la, lo = a.toGeo(x, y, 0)
            local lx, ly = geo.toLocal(bt, la, lo)
            local al, d = geo.project(bt, lx, ly, 1, 0, #bt.pts)
            if d and d < 15 then return al end
          end
          local bx, by
          for _, q in ipairs(pos.tcEntry or {}) do
            if math.sqrt((q[1] - tx) ^ 2 + (q[2] - ty) ^ 2) <= dEntry + 0.01 then bx, by = q[1], q[2] break end
          end
          local a1, a2 = alongOf(tx, ty), bx and alongOf(bx, by)
          if a1 and a2 and a2 > a1 then dEntry = a2 - a1 end
        end)
      end
      if not dEntry then add(A.res, 'no TC warning board')
      elseif dTc and dEntry < M.TC_ENTRY_MIN_M then add(A.res, ('TC warning board only %.0f m before the TC'):format(dEntry)) end
      -- (2-dic) alrededor de la carpa del control (la más cercana a menos de 30 m), que puede estar apartada de su sitio
      local kx, ky, kd = tx, ty, 30
      for _, q in ipairs(pos.gazebo3x3 or {}) do
        local dd = math.sqrt((q[1] - tx) ^ 2 + (q[2] - ty) ^ 2)
        if dd < kd then kx, ky, kd = q[1], q[2], dd end
      end
      for kind, mn in pairs(M.TC_KIT) do
        if near(pos, kind, kx, ky, 5) < mn then add(A.res, 'TC post without ' .. kind) end
      end
    end
    if solid > 0 then add(A.res, ('%d red/white barriers with forced collision near the start'):format(solid)) end
    if #onRoad > 0 then
      local k = {}
      for i = 1, math.min(6, #onRoad) do k[#k + 1] = ('%s@%d,%d'):format(onRoad[i].kind, onRoad[i].x, onRoad[i].y) end
      A.res.problems[#A.res.problems + 1] = ('%d objects on the road near the start: %s'):format(#onRoad, table.concat(k, ' '))
    end
    A.res.startOnRoad = #onRoad
    A.res.before = t.before and math.floor(t.before.total) or 0
    -- a la meta
    local fx, fy = geo.at(t, math.max(0, t.total - 250))
    local fla, flo = geo.toGeo(t, fx, fy)
    A.finishLL = { fla, flo }
    st.holdJobs(true)
    -- el viaje lo hace BeamNG.Earth (carga el terreno, pausa mientras tanto y deja el coche en el suelo)
    A.teleported, A.tpTries = false, 0
    A.step, A.t = 'finishTp', 0
  elseif A.step == 'finishTp' then
    local a = api()
    if not A.tpSent then
      local ok, err = a.teleport(A.finishLL[1], A.finishLL[2], 'audit')
      if ok then A.tpSent = true A.t = 0
      else
        A.tpTries = A.tpTries + 1
        if A.tpTries > 40 then A.res.problems[#A.res.problems + 1] = 'could not travel to the finish: ' .. tostring(err) finishStage(A.res) return end
        A.t = -3   -- otra vez en 3 s
      end
      return
    end
    if (A.teleported and A.t > 2 and a.ready and a.ready()) or A.t > 180 then
      A.tpSent = nil
      A.step, A.t = 'finishSettle', 0
    end
  elseif A.step == 'finishSettle' then
    if A.t < 8 then return end
    if st.jobsHeld then
      -- la meta se monta cuando el grafo de carreteras está cargado allí (como cuando se llega conduciendo)
      local S0 = st.state()
      if S0 and A.t < 60 then
        local t0 = S0.track
        local fx0, fy0 = geo.at(t0, t0.total)
        local fla0, flo0 = geo.toGeo(t0, fx0, fy0)
        local gx0, gy0, gz0 = props.ground(fla0, flo0)
        local n1 = gx0 and props.nearestRoad(gx0, gy0, gz0, 80)
        if not n1 then return end
      end
      st.holdJobs(false)
    end
    local a = api()
    local pl, po = a.position()
    local left = pl and dressing.pendingJobsNear(pl, po) or 0
    if left > 0 and A.t < M.JOBS_S then return end
    -- la meta puede esperar a las carreteras (finishLater se repite): hasta que haya carteles de meta, o 150 s
    local S1 = st.state()
    if S1 and not A.built then
      local t1 = S1.track
      local fx1, fy1 = geo.at(t1, t1.total)
      local fla1, flo1 = geo.toGeo(t1, fx1, fy1)
      local gx1, gy1 = a.toGame(fla1, flo1, 0)
      local seenF = false
      for _, it in ipairs(props.all()) do
        if it.obj and it.kind == 'finish' and (not it.hidden or phys.isLive(it)) then
          local q = it.obj:getPosition()
          if gx1 and (q.x - gx1) ^ 2 + (q.y - gy1) ^ 2 < 450 * 450 then seenF = true break end
        end
      end
      if not seenF and A.t < M.JOBS_S + 150 then return end
      A.built = A.t
    end
    if not A.built then A.built = A.t end
    if A.t < A.built + M.BUILD_S then return end
    A.built = nil
    local S = st.state()
    if not S then A.res.problems[#A.res.problems + 1] = 'stage lost on the way to the finish' finishStage(A.res) return end
    local t = S.track
    local fx, fy = geo.at(t, t.total)
    local fla, flo = geo.toGeo(t, fx, fy)
    local gx, gy = a.toGame(fla, flo, 0)
    guardNow()
    -- (11-dic, NORMA, el usuario: «vallas cruzando la calzada por donde pasa el coche, no se puede permitir») ninguna
    -- valla, barrera, malla, cinta o paca sobre el trazado del tramo (menos de 2,2 m del eje), salvo las del usuario.
    -- MARK:audit-fence-on-track
    pcall(function()
      local K = { plasticBarrier = 1, plasticBarrierW = 1, meshBarricade = 1, tape = 1, tape6 = 1, tape10 = 1, hayBale = 1, hayBale2 = 1, barrel = 1 }
      local bad = 0
      for _, it in ipairs(props.all()) do
        if it.obj and K[it.kind] and not it.hidden and not it.dead and not it.userLayout and it.lat then
          local lx, ly = geo.toLocal(t, it.lat, it.lon)
          local al, d = geo.project(t, lx, ly, 1, 0, #t.pts)
          if al and d and math.abs(d) < 2.2 and al > 5 and al < t.total - 5 then
            bad = bad + 1
            if bad <= 5 then A.res.problems[#A.res.problems + 1] = ('%s ON THE STAGE at %.0f m (%.1f m from the axis)'):format(it.kind, al, math.abs(d)) end
          end
        end
      end
    end)
    local lines, onRoad, _, pos, solid = measure(gx, gy, 350)
    local seen = {}
    for _, l in ipairs(lines) do
      local nearFinish = gx and (l.x - gx) ^ 2 + (l.y - gy) ^ 2 < 30 * 30
      if l.kind == 'finish' or l.kind == 'finishEntry' or l.kind == 'stop' or (l.kind == 'line' and nearFinish) then
        local name = l.kind == 'line' and 'finish' or l.kind
        seen[name] = true
        local ok, why = lineOk(l)
        if not ok then A.res.problems[#A.res.problems + 1] = ('%s %s %s at %d,%d'):format(name, l.board and 'board' or 'line', why, l.x, l.y) end
        if not l.board and l.align and l.align < M.ALIGN_OK then A.res.problems[#A.res.problems + 1] = ('%s line misaligned (%.2f)'):format(name, l.align) end
      end
    end
    for _, k in ipairs({ 'finish', 'stop' }) do if not seen[k] and not (A.circuit and k == 'stop') then A.res.problems[#A.res.problems + 1] = 'no ' .. k end end
    -- (29-nov) sensores de la meta, aviso de meta y STOP a su distancia, vallas sin colisión forzada
    if gx then
      gx, gy = lineCentre(lines, gx, gy)
      local ns = near(pos, 'sensor', gx, gy, M.SENSOR_NEAR_M)
      if ns < M.SENSORS_MIN then add(A.res, ('finish sensors: %d (min %d)'):format(ns, M.SENSORS_MIN)) end
      if not A.both and near(pos, 'start', gx, gy, 4) > 0 then add(A.res, 'start signs at a finish-only line') end
      if not A.circuit then
        local _, dE = near(pos, 'finishEntry', gx, gy, 400)
        -- (2-dic) por el tramo, como el aviso del TC (MARK:audit-tcentry-path)
        if dE then
          pcall(function()
            local ex, ey
            for _, q in ipairs(pos.finishEntry or {}) do
              if math.sqrt((q[1] - gx) ^ 2 + (q[2] - gy) ^ 2) <= dE + 0.01 then ex, ey = q[1], q[2] break end
            end
            local la, lo = a.toGeo(ex, ey, 0)
            local lx, ly = geo.toLocal(t, la, lo)
            local n = #t.pts
            local al, d = geo.project(t, lx, ly, math.max(1, n - 60), 0, 60)
            if al and d and d < 25 then A.res.finishEntryPath = t.total - al dE = t.total - al end
          end)
        end
        if not dE then add(A.res, 'no finish warning board')
        elseif dE < M.FINISH_ENTRY_M[1] or dE > M.FINISH_ENTRY_M[2] then add(A.res, ('finish warning board at %.0f m (norm 100)'):format(dE)) end
        local _, dS = near(pos, 'stop', gx, gy, 400)
        -- (29-nov) la norma (150-300 m) es por la carretera: en línea recta, con curvas tras la meta, salía 80-118 m con el
        -- STOP a 150 m de camino (Sierra Morena SS9/SS10). Se mide por el camino de después de la meta si lo hay. MARK:audit-stop-path
        local pS = dS and t and t.after and dressing.stopAt(t) or dS
        if pS and (pS < M.STOP_M[1] or pS > M.STOP_M[2]) then add(A.res, ('STOP at %.0f m from the finish (norm 150-300)'):format(pS)) end
      end
    end
    if solid > 0 then add(A.res, ('%d red/white barriers with forced collision near the finish'):format(solid)) end
    if #onRoad > 0 then
      local k = {}
      for i = 1, math.min(6, #onRoad) do k[#k + 1] = ('%s@%d,%d'):format(onRoad[i].kind, onRoad[i].x, onRoad[i].y) end
      A.res.problems[#A.res.problems + 1] = ('%d objects on the road near the finish: %s'):format(#onRoad, table.concat(k, ' '))
    end
    A.res.finishOnRoad = #onRoad
    A.res.after = t.after and math.floor(t.after.total) or 0
    A.res.finishCut = t.finishCut == true
    if M.DRIVABLE then A.drv = nil A.step, A.t = 'drvNext', 0 return end
    finishStage(A.res)
  elseif A.step == 'drvNext' then
    if A.t < 0 then return end
    -- (8-dic, noche: 5 «carreteras rotas» de la auditoría no existían al ir a verlas; se midieron con el grafo aún
    -- cambiando) cada una se vuelve a medir 5 s después y solo cuenta si sigue ahí. MARK:audit-works-confirm
    if A.drv and A.drv.works then
      local pending = false
      for _, w in ipairs(A.drv.works) do if w.unconfirmed then pending = true end end
      if pending then
        if A.t < 5 then return end
        local S0 = st.state()
        local keepW = {}
        for _, w in ipairs(A.drv.works) do
          if w.unconfirmed then
            local okS, again = pcall(require('earthRaid/steps').scanRange, S0 and S0.track, w.from - 10, w.to + 10)
            if okS and again and #again > 0 then w.unconfirmed = nil keepW[#keepW + 1] = w end
          else
            keepW[#keepW + 1] = w
          end
        end
        A.drv.works = keepW
      end
    end
    local S = st.state()
    if not S then add(A.res, 'stage lost during the drivability sweep') finishStage(A.res) return end
    local t = S.track
    A.drv = A.drv or { k = 0, on = 0, n = 0, run = 0, gap = 0, gapAt = 0, chunks = 0 }
    local D = A.drv
    D.k = D.k + 1
    D.s = (D.k - 0.5) * M.DRV_SPAN_M
    if D.s - M.DRV_SPAN_M / 2 > t.total then
      local pct = D.n > 0 and D.on / D.n or 0
      A.res.drivable = math.floor(pct * 100 + 0.5)
      A.res.offRoadLongest = math.floor(D.gap)
      A.res.offRoadAt = math.floor(D.gapAt or 0)   -- dónde empieza el hueco más largo (m)
      local hpct = D.n > 0 and (D.hard or 0) / D.n or 0
      A.res.hardPct = math.floor(hpct * 100 + 0.5)
      A.res.hardLongest = math.floor(D.hgap or 0)
      A.res.hardWhy = D.why
      A.res.cornerCutPct = D.n > 0 and math.floor((D.cut or 0) / D.n * 100 + 0.5) or 0
      if D.n > 0 and (hpct > M.DRV_HARD_PCT or (D.hgap or 0) > M.DRV_HARD_GAP_M) then
        add(A.res, ('NOT DRIVABLE: %d%% of the stage off-road over slope or forest, longest such stretch %d m (from km %.1f); road nearby %d%%')
          :format(A.res.hardPct, A.res.hardLongest, (D.hgapAt or 0) / 1000, A.res.drivable))
      elseif D.n > 0 and (pct < M.DRV_MIN_OK or D.gap > M.DRV_GAP_MAX_M) then
        A.res.generated = true   -- se conduce por camino generado sobre terreno llano o hielo (como Suecia SS2)
      end
      -- (12-dic) el generador de caminos solo trabaja en los tramos que el auditor marca (MARK:pathgen-only-marked)
      pcall(function() require('earthRaid/pathgen').setMarked(A.res.event, A.res.stage, A.res.generated == true) end)
      -- trozos de carretera rota (escalones) y el registro de obras, para ver con el tiempo si BeamNG.Earth los arregla
      A.res.works = {}
      for _, w in ipairs(D.works or {}) do
        A.res.works[#A.res.works + 1] = { km = math.floor(w.at) / 1000, rise = math.floor(w.rise * 10 + 0.5) / 10, len = math.floor(w.to - w.from) }
        add(A.res, ('BROKEN ROAD at km %.2f: step of %.1f m over %d m'):format(w.at / 1000, w.rise, math.floor(w.to - w.from)))
      end
      pcall(function()
        local f = M.WORKS_FILE
        local reg = jsonReadFile(f) or {}
        local key = tostring(A.res.event) .. '/' .. tostring(A.res.stage)
        reg[key] = reg[key] or {}
        table.insert(reg[key], { date = os.date('%Y-%m-%d %H:%M'), drivable = A.res.drivable, hardPct = A.res.hardPct,
          hardLongest = A.res.hardLongest, works = A.res.works })
        jsonWriteFile(f, reg, true)
      end)
      log('I', TAG, ('audit drivable: %s/%s %d%% road, longest gap %d m, hard %d%% (longest %d m) %s'):format(tostring(A.res.event),
        tostring(A.res.stage), A.res.drivable, A.res.offRoadLongest, A.res.hardPct, A.res.hardLongest, dumps(D.why or {}):gsub('%s+', ' ')))
      A.drv = nil
      finishStage(A.res)
      return
    end
    local x, y = geo.at(t, math.min(t.total, D.s))
    local la, lo = geo.toGeo(t, x, y)
    local a = api()
    D.jla, D.jlo = la, lo
    A.teleported = false
    local ok = a.teleport(la, lo, 'audit')
    if not ok then D.k = D.k - 1 A.t = -3 return end   -- otra vez en 3 s
    A.step, A.t = 'drvWait', 0
  elseif A.step == 'drvWait' then
    local a = api()
    if not ((A.teleported and A.t > 2 and a.ready and a.ready()) or A.t > 120) then return end
    A.step, A.t = 'drvGraph', 0
    A.drv.nodes, A.drv.same, A.drv.check = -1, 0, 0
    -- tras el viaje (BeamNG.Earth puede haber movido el origen de coordenadas)
    A.drv.jx, A.drv.jy = api().toGame(A.drv.jla, A.drv.jlo, 0)
  elseif A.step == 'drvGraph' then
    local D = A.drv
    D.check = D.check + (dt or 0)
    if D.check < 1 then return end
    D.check = 0
    -- (7-dic) el grafo de la zona nueva tarda en llegar (20-30 s; con el número de nodos quieto se medía con el grafo
    -- de la zona anterior y salía todo «sin carretera»): se espera a tener un nodo a menos de DRV_NEAR_M del punto del
    -- salto, y si no llega en DRV_WAIT_S, ese trozo es de verdad sin carreteras.
    local nodes, best = 0, 1e9
    local jx, jy = D.jx, D.jy
    for _, nd in pairs(map.getMap().nodes or {}) do
      nodes = nodes + 1
      if jx then
        local dd = (nd.pos.x - jx) ^ 2 + (nd.pos.y - jy) ^ 2
        if dd < best then best = dd end
      end
    end
    if nodes > 0 and nodes == D.nodes then D.same = D.same + 1 else D.same = 0 end
    D.nodes = nodes
    local ready = best < M.DRV_NEAR_M ^ 2 and D.same >= 2
    if not ready and A.t < M.DRV_WAIT_S then return end
    local S = st.state()
    if not S then add(A.res, 'stage lost during the drivability sweep') finishStage(A.res) return end
    local t = S.track
    local a = api()
    local cp0 = D.jx and vec3(D.jx, D.jy, 0) or (be:getPlayerVehicle(0) and be:getPlayerVehicle(0):getPosition())
    local s0 = math.max(0, D.s - M.DRV_SPAN_M / 2)
    local s1 = math.min(t.total, D.s + M.DRV_SPAN_M / 2)
    -- (8-dic, tarde: SS15 km 3-4 salió «1.010 m sin carretera» y comprobado a mano tiene carretera en 20 de 21 puntos;
    -- se midió antes de que llegase el grafo de la zona) si el trozo parece sin carretera (menos del 70 % a menos de
    -- DRV_ROAD_M), se sigue esperando hasta DRV_RETRY_S y se vuelve a mirar: solo entonces vale. MARK:audit-retry-empty
    do
      local onq, nq = 0, 0
      for sv = s0, s1, 50 do
        local x, y = geo.at(t, sv)
        local la, lo = geo.toGeo(t, x, y)
        local gx, gy = a.toGame(la, lo, 0)
        if gx then
          local z = core_terrain.getTerrainHeight(vec3(gx, gy, 0)) or 0
          local _, _, d = map.findClosestRoad(vec3(gx, gy, z))
          nq = nq + 1
          if d and d <= M.DRV_ROAD_M then onq = onq + 1 end
        end
      end
      if nq > 0 and onq / nq < 0.7 and A.t < M.DRV_RETRY_S then
        -- (el origen de coordenadas puede haberse movido mientras tanto)
        D.jx, D.jy = a.toGame(D.jla, D.jlo, 0)
        return
      end
    end
    -- (8-dic, tarde) un trozo «fuera de carretera» cuyos dos extremos une el grafo del juego por un camino de menos de
    -- 3 veces su largo + 100 m NO es monte: el trazado de rally-maps corta la curva y el coche va por la carretera (la
    -- línea de guía y el generador de caminos ya lo tratan así: MARK:gps-map-match, MARK:pathgen-corner-cut-v3). Esos
    -- puntos cuentan como carretera. MARK:audit-corner-cut
    local m = map.getMap()
    local buf, lastOn = {}, nil
    local function joined(nA, nB, len)
      if not (nA and nB) then return false end
      local best
      for _, na in ipairs(nA) do
        for _, nb in ipairs(nB) do
          local okP, path = pcall(map.getPath, na, nb)
          if okP and type(path) == 'table' and #path >= 1 then
            local L = 0
            for i = 2, #path do
              local A1, B1 = m.nodes[path[i - 1]], m.nodes[path[i]]
              if A1 and B1 then L = L + A1.pos:distance(B1.pos) end
            end
            if not best or L < best then best = L end
          end
        end
      end
      return best ~= nil and best <= 3 * len + 100
    end
    local function flush(nextOn)
      if #buf == 0 then return end
      if joined(lastOn, nextOn, #buf * M.DRV_STEP_M) then
        D.on = D.on + #buf
        D.cut = (D.cut or 0) + #buf
        D.run, D.hrun = 0, 0
      else
        for _, b in ipairs(buf) do
          if D.run == 0 then D.runFrom = b.sv end
          D.run = D.run + M.DRV_STEP_M
          if D.run > D.gap then D.gap, D.gapAt = D.run, D.runFrom end
          if b.hard then
            D.hard = (D.hard or 0) + 1
            D.why = D.why or {}
            D.why[b.why] = (D.why[b.why] or 0) + 1
            if (D.hrun or 0) == 0 then D.hrunFrom = b.sv end
            D.hrun = (D.hrun or 0) + M.DRV_STEP_M
            if D.hrun > (D.hgap or 0) then D.hgap, D.hgapAt = D.hrun, D.hrunFrom end
          else
            D.hrun = 0
          end
        end
      end
      buf = {}
    end
    for sv = s0, s1, M.DRV_STEP_M do
      local x, y = geo.at(t, sv)
      local la, lo = geo.toGeo(t, x, y)
      local gx, gy = a.toGame(la, lo, 0)
      if gx and cp0 and (gx - cp0.x) ^ 2 + (gy - cp0.y) ^ 2 > M.DRV_REACH_M ^ 2 then gx = nil end   -- fuera del grafo cargado
      if gx then
        local z = core_terrain.getTerrainHeight(vec3(gx, gy, 0)) or 0
        local n1, n2, d = map.findClosestRoad(vec3(gx, gy, z))
        D.n = D.n + 1
        if d and d <= M.DRV_ROAD_M then
          local here = (d <= 6 and n1 and n2) and { n1, n2 } or nil
          flush(here)
          D.on = D.on + 1
          D.run, D.hrun = 0, 0
          if here then lastOn = here end
        else
          local okH, hard, why = pcall(hardGround, t, sv, gx, gy)
          buf[#buf + 1] = { sv = sv, hard = okH and hard or false, why = why }
        end
      end
    end
    flush(nil)
    -- (8-dic) escalones de la carretera de Earth en este trozo (registro de obras). MARK:audit-works
    pcall(function()
      local st2 = require('earthRaid/steps')
      for _, r in ipairs(st2.scanRange(t, s0, s1)) do
        D.works = D.works or {}
        local dup = false
        for _, w in ipairs(D.works) do if math.abs(w.at - r.at) < 20 then dup = true end end
        if not dup then D.works[#D.works + 1] = { at = r.at, from = r.from, to = r.to, rise = r.rise, maxJump = r.maxJump, unconfirmed = true } end
      end
    end)
    A.step, A.t = 'drvNext', 0
  end
end
-- solo la prueba de conducible (sin medir salida ni meta): audit.runDrivable(lista)
function M.runDrivable(list)
  local ok = M.run(list)
  if ok and A then A.onlyDrivable = true end
  return ok
end

return M
