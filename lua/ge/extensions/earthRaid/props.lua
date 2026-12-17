-- Earth.Raid: los objetos de un tramo con los modelos del rally del juego.
-- Cada objeto se guarda en lat/lon + dirección de marcha + giro: tras un cambio de origen de BeamNG.Earth se recoloca
-- (M.replace). El giro (yaw) se mide en grados, en sentido horario desde la dirección de marcha, sobre el eje Y del
-- modelo: 0 = el eje Y del objeto mira hacia donde va el coche, 180 = mira al coche que llega, 90 = a la derecha.
-- Medido en el rally del juego (Utah, NGRC26) y en las cajas de los modelos:
--   carteles (cara en -Y)           0, al coche que llega (comprobado en Córdoba SS1)
--   sensores de cronometraje        Y hacia fuera de la carretera: el láser sale por -Y, hacia el coche
--   flechas de curva (cara en -X)   -60 en el lado derecho, -120 en el izquierdo
--   cintas de corte (largo en -Y)   origen en un extremo, Y a lo ancho de la calle que se corta
local M = {}
local phys = require('earthRaid/phys')
local TAG = 'earthRaid'
local A = '/art/shapes/race/rally/rally_assets/'

M.SHAPES = {
  start = A .. 's_rally_signboard_start.dae', finish = A .. 's_rally_signboard_finish.dae',
  finishEntry = A .. 's_rally_signboard_finish_entry.dae', stop = A .. 's_rally_signboard_stop.dae',
  tc = A .. 's_rally_signboard_time_control.dae', tcEntry = A .. 's_rally_signboard_time_control_entry.dae',
  radio = A .. 's_rally_signboard_radio_point.dae', radioWarn = A .. 's_rally_signboard_radio_point_warning.dae',
  medical = A .. 's_rally_signboard_medical_point.dae', medicalWarn = A .. 's_rally_signboard_medical_warning.dae',
  -- ambulancia: solo existe como vehículo cerca del coche (phys.lua); de lejos, un marcador oculto
  ambulance = A .. 's_rally_signboard_medical_point.dae',
  rallyCar = A .. 's_rally_signboard_medical_point.dae',     -- coche de rally aparcado en un box: igual, solo vehículo
  endArea = A .. 's_rally_signboard_end_of_area.dae',
  board1 = A .. 's_cooldown_board_01.dae', board2 = A .. 's_cooldown_board_02.dae', board3 = A .. 's_cooldown_board_03.dae',
  sensor = A .. 's_rally_start_sensor.dae', tree = A .. 's_rally_start_tree.dae',
  gazeboFrame = A .. 's_rally_gazebo_mod_frame_3x3.dae', gazeboCover = A .. 's_rally_gazebo_mod_cover_ngrc_3x3.dae',
  table = A .. 's_rally_fold_table_01.dae',
  -- el puesto de control vanilla (NGRC Rally Utah): portátil en la mesa y dos extintores
  laptop = '/art/shapes/garage_and_dealership/garage/s_laptop.dae',
  extinguisher = '/art/shapes/garage_and_dealership/Clutter/clutter_workshop_fire_extinguisher.dae', chair = A .. 's_rally_fold_chair_01.dae', cone = '/art/shapes/race/cone.dae',
  -- cono pequeño naranja a rayas (casetas, tráfico) y cono grande amarillo a rayas (peligros): estáticos de lejos, con su
  -- configuración de vehículo (cones/small_orange_white_single, large_yellow_black_double) cerca; cinta amarilla solo vehículo
  coneS = '/art/shapes/race/cone.dae', coneY = '/art/shapes/race/cone.dae', tapeY = A .. 's_spectator_tape_5m.dae', markY = A .. 's_spectator_tape_5m.dae',
  cornerR = A .. 's_corner_dir_right.dae', cornerL = A .. 's_corner_dir_left.dae',
  corner45R = A .. 's_corner_dir45_right.dae', corner45L = A .. 's_corner_dir45_left.dae',
  hairpinR = A .. 's_corner_dir135_right.dae', hairpinL = A .. 's_corner_dir225_left.dae',
  -- (11-dic 17:23, el usuario: «no cambies las vallas de color, déjalas como estaban»: la cinta roja y blanca de los cortes,
  -- como en Utah; lo naranja son las mallas de los laterales) MARK:tape-orange revertido
  tape = A .. 's_tape_road_closure_8m.dae', tape6 = A .. 's_tape_road_closure_6m.dae', tape10 = A .. 's_tape_road_closure_10m.dae',
  specTape = A .. 's_spectator_tape_5m.dae', specGrid = A .. 's_spectator_grid_center.dae',
  fenceNgrc = A .. 's_metal_fence_branding_ngrc.dae', fenceBlastr = A .. 's_metal_fence_branding_blastr.dae',
  fencePlain = '/art/shapes/objects/s_metal_fence.dae',
  fenceRotopad = A .. 's_metal_fence_branding_rotopad.dae', cushion = A .. 's_safety_cushion_01.dae',
  fenceApm = A .. 's_metal_fence_branding_apm.dae', fenceApmSpecial = A .. 's_metal_fence_branding_apm_special.dae',
  specTarp = A .. 's_spectator_tarp_4m.dae', specTarp2 = A .. 's_spectator_tarp_4m_02.dae', specTarp3 = A .. 's_spectator_tarp_4m_03.dae',
  specGridA = A .. 's_spectator_grid_a_2m.dae', specGridB = A .. 's_spectator_grid_b_2m.dae',
  specTapeBigA = A .. 's_spectator_tape_big_a.dae', specTapeBigB = A .. 's_spectator_tape_big_b.dae', specTapeBigCenter = A .. 's_spectator_tape_big_center.dae', specTarpAngle = A .. 's_spectator_tarp_angle.dae', cornerMarker = A .. 's_corner_marker.dae',
  danger = '/art/shapes/garage_and_dealership/Clutter/italy_traf_sign_warn_other_danger.dae',
  bendL = '/art/shapes/garage_and_dealership/Clutter/italy_traf_sign_warn_bend_l.dae',
  bendR = '/art/shapes/garage_and_dealership/Clutter/italy_traf_sign_warn_bend_r.dae',
  -- el box del parque de asistencia
  bigToolbox = '/art/shapes/garage_and_dealership/garage/s_big_toolbox_01.dae',
  bigToolbox2 = '/art/shapes/garage_and_dealership/garage/s_big_toolbox_02.dae',
  smallToolbox = '/art/shapes/garage_and_dealership/garage/s_small_toolbox_01.dae',
  tireRack = '/art/shapes/garage_and_dealership/garage/s_tire_rack.dae',
  -- protecciones en curvas peligrosas y cortes de calles (lo que usan los rallies del juego)
  -- pacas del juego (las de carga de vehículos; sus materiales se cargan aparte, ver create): redondas (un grupo de
  -- 4,4 m de ancho en X) y cuadradas (1,8 x 2,5 m)
  -- (la redonda, haybale_round.dae, usa un material que no existe fuera del vehículo: sale naranja; se usa la cuadrada)
  -- (12-dic, el usuario: «las alpacas no tienen físicas; ¿tienen las colisiones de Utah? ¿son duras?») la paca de la carga
  -- del vehículo no trae colisión, y forzarle la malla visible como colisión coincidió con los cierres del juego al
  -- editar: se usan las pacas redondas de los eventos de carreras del juego (assets/race_event), con su colisión.
  -- MARK:bale-race-event
  hayBale = '/assets/meshes/props/race_event/equipment/s_haybaleround_alt_01.dae',
  hayBale2 = '/assets/meshes/props/race_event/equipment/s_haybaleround_alt_01.dae',
  meshBarricade = '/art/shapes/race/ut_race_mesh_barricade_.DAE',   -- malla naranja de 10 m (Utah), larga en Y
  barrel = '/assets/meshes/props/race_event/equipment/s_trafficbarrel_01.dae',
  plasticBarrier = '/art/shapes/garage_and_dealership/Clutter/hr_plasticbarrier_red.DAE',
  plasticBarrierW = '/art/shapes/garage_and_dealership/Clutter/hr_plasticbarrier.DAE',
  -- (3-dic, el usuario: «las paredes de neumáticos con flechas en lugar de las pacas, indicando la curva») la pared de
  -- neumáticos del juego (vehicles/tirewall, 5,4 m) solo existe como vehículo con sus cinco lonas a la vez: el mod saca
  -- al empezar una copia con la lona de flechas a la izquierda y otra a la derecha (MARK:tirewall-static)
  tireArrowsL = '/temp/earthRaid/tirewall_arrows_L.dae',
  tireArrowsR = '/temp/earthRaid/tirewall_arrows_R.dae',
  -- (3-dic, Córdoba SS1) maceteros de la avenida: pila baja de 4 neumáticos del juego y la maceta de Italia. MARK:pot-shapes
  tireStack = '/temp/earthRaid/tirestack_4.dae',
  -- (3-dic, el usuario eligió la maceta redonda de Italia, a lo grande «como en la foto» y con una planta encima: un olivo)
  potPlant = '/temp/earthRaid/pot_andalucia.dae',   -- la maceta redonda de Italia pintada de blanco y verde (MARK:pot-andalucia)
  potTree = '/levels/italy/art/shapes/trees/trees_italy/olive.dae',
  workbench = '/art/shapes/garage_and_dealership/garage/s_garage_workbench_medium.dae',
  stool = '/art/shapes/garage_and_dealership/garage/s_metal_stool.dae',
}
-- sonidos de ambiente (SFXEmitter 3D; los .ogg están en el mod: art/sound/earthRaid, se pueden cambiar por grabaciones
-- reales con el mismo nombre)
local SND = '/art/sound/earthRaid/'
M.SOUNDS = {
  sndCrowd = { file = SND .. 'crowd_murmur.ogg', loop = true, volume = 0.8, ref = 8, max = 90 },
  sndCheer = { file = SND .. 'crowd_cheer.ogg', loop = false, volume = 1.0, ref = 15, max = 160 },
  sndGenerator = { file = SND .. 'generator.ogg', loop = true, volume = 0.45, ref = 3, max = 35 },
}
-- prefabs del juego (carpas montadas)
M.PREFABS = {
  gazebo3x3 = '/art/prefabs/p_rally_gazebo_mod_ngrc_3x3.prefab.json',
  gazebo3x6 = '/art/prefabs/p_rally_gazebo_mod_ngrc_3x6.prefab.json',
  gazebo3x6b = '/art/prefabs/p_rally_gazebo_mod_blastr_3x6.prefab.json',
  gazebo3x6r = '/art/prefabs/p_rally_gazebo_mod_rotopad_3x6.prefab.json',
  gazebo3x6d = '/art/prefabs/p_rally_gazebo_mod_dkblue_3x6.prefab.json',
  -- las vallas publicitarias con su valla metálica detrás, como en los rallies del juego (17-nov: salían solo las lonas)
  fenceNgrc = A .. 'p_metal_fence_branding_ngrc.prefab.json',
  fenceBlastr = A .. 'p_metal_fence_branding_blastr.prefab.json',
  fenceRotopad = A .. 'p_metal_fence_branding_rotopad.prefab.json',
  fenceApm = '/art/earthRaid/prefabs/p_metal_fence_branding_apm.prefab.json',
  fenceApmSpecial = '/art/earthRaid/prefabs/p_metal_fence_branding_apm_special.prefab.json',
}

local items = {}           -- { obj, kind, lat, lon, dx, dy, yaw, prefab }
local serial = 0

local function api() return rawget(_G, 'beamngEarth_api') end

-- x, y, z del suelo en lat, lon y si el suelo estaba cargado (BeamNG.Earth carga el terreno alrededor del jugador: más
-- lejos el rayo no encuentra nada, o da 0, y el objeto se recoloca cuando llega su terreno: M.reground)
-- El suelo de verdad bajo (x, y) (26-nov): BeamNG.Earth pone parches de terreno (TSStatic /temp/beamngEarth/…/patch_*) por
-- encima del TerrainBlock, que en esos sitios se queda más bajo (Córdoba: terreno a 72 m, suelo a 101 m; el parque de
-- Sierra Morena salía enterrado). Rayo hacia abajo saltando edificios, calles y objetos (slot_*, nuestros TSStatic) hasta
-- el primer TerrainBlock o parche. nil: nada cargado ahí.
local function isGroundObj(ob)
  if not ob then return false end
  local okC, cls = pcall(function() return ob:getClassName() end)
  if not okC then return false end
  if cls == 'TerrainBlock' then return true end
  if cls == 'TSStatic' then
    local okS, sn = pcall(function() return ob:getField('shapeName', 0) end)
    return okS and type(sn) == 'string' and sn:find('/patch_', 1, true) ~= nil
  end
  return false
end
-- (3-dic, Córdoba SS1: las vallas de la avenida y las rampas del salto quedaban 38 m bajo la acera) donde BeamNG.Earth
-- no pone parche, bajo la calle (slot_*) solo está el TerrainBlock viejo, muy por debajo (> 20 m): entonces el suelo es la propia
-- calle o acera. MARK:ground-slot
local function isSlot(ob)
  local okS, sn = pcall(function() return ob:getField('shapeName', 0) end)
  return okS and type(sn) == 'string' and sn:find('/slot_', 1, true) ~= nil
end
function M.trueGround(x, y, fromZ)
  if not (Engine and Engine.castRay) then return nil end
  local top = fromZ or 3000
  local slotZ
  for _ = 1, 10 do
    local okR, r = pcall(Engine.castRay, vec3(x, y, top), vec3(x, y, -1000), true, false)
    if not (okR and r and r.pt) then return slotZ end
    if isGroundObj(r.obj) then
      if slotZ and r.pt.z < slotZ - 20 then return slotZ end   -- (> 20 m: terreno viejo, no un puente)
      return r.pt.z
    end
    if r.obj and isSlot(r.obj) then slotZ = slotZ or r.pt.z end
    top = r.pt.z - 0.05
  end
  return slotZ
end

function M.ground(lat, lon)
  local a = api()
  local x, y, z = a.toGame(lat, lon, 0)
  if not x then return nil end
  -- sobre el río helado (ice.lua), la cara del hielo (27-nov: la meta del shakedown quedaba en el fondo del río)
  do
    local okI, ice = pcall(require, 'earthRaid/ice')
    local zt = okI and ice.topAt and ice.topAt(x, y)
    local th = zt and core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
    -- (10-dic: con el terreno de la zona aún sin cargar —«-16»— se ponía en el fondo y la meta del shakedown estuvo bajo
    -- el hielo hasta pasarla; tampoco cabía la caseta del TC: el rayo daba con la losa «encima») si hay losa, su cara.
    -- MARK:ground-ice-first
    if zt and (type(th) ~= 'number' or th <= -15.9 or zt > th) then return x, y, zt, true end
  end
  do
    local g = M.trueGround(x, y)
    local th0 = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
    -- solo cuando hay un parche por encima del terreno (si no, la lógica de siempre)
    if g and type(th0) == 'number' and g > th0 + 1.0 then
      local h = be:getSurfaceHeightBelow(vec3(x, y, g + 0.45))
      if type(h) == 'number' and h > g - 1 and h < g + 0.45 then g = h end
      return x, y, g, true
    end
  end
  -- desde el terreno y como mucho 2,5 m por encima (la calzada de BeamNG.Earth va sobre él): un rayo desde muy alto
  -- choca con copas de árboles, toldos o tejados y deja el objeto flotando
  local th = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
  local ok = type(th) == 'number' and th > -1e5 and th ~= 0
  -- el terreno del juego puede no cubrir el punto (da otra altura): se contrasta con un rayo desde arriba
  local hTop = be:getSurfaceHeightBelow(vec3(x, y, 9000))
  if ok and type(hTop) == 'number' and hTop > -1e5 and hTop ~= 0 and math.abs(hTop - th) > 60 then
    return x, y, hTop, true
  end
  if ok then
    z = th
    -- un poco por encima del terreno (la calzada); más arriba serían nuestras vallas o carpas: los objetos se
    -- quedaban subidos encima de ellas al recolocarlos (meta de Obejo, 16-nov)
    local h = be:getSurfaceHeightBelow(vec3(x, y, th + 0.45))
    if type(h) == 'number' and h > th - 1 and h < th + 0.45 then z = h end
  else
    local h = be:getSurfaceHeightBelow(vec3(x, y, 9000))
    ok = type(h) == 'number' and h > -1e5 and h ~= 0
    if ok then z = h end
    ok = false               -- sin terreno a la vista: se volverá a mirar
  end
  return x, y, z or 0, ok
end

-- Objetos del addon que siguen en la escena sin que este módulo los lleve (de una recarga del addon con un tramo
-- montado): fuera, o se duplican al montar de nuevo
-- (10-dic, el usuario: «el suelo que generamos a veces desaparece y el coche cae bajo el suelo o da saltos») al empezar
-- un tramo encima de otro (reinicio) esto borraba también lo de los otros módulos que empieza por earthRaid_: losas de
-- hielo, puentes y rampas, caminos de tierra, rodadas... y esos módulos seguían creyendo que estaban puestos. Ahora, salvo
-- con all (recarga del addon), solo se borra lo que es de este módulo (su tipo de objeto). MARK:purge-props-only
M.FOREIGN = { ice = true, iceflag = true, bridge = true, bridgeramp = true, dirtroad = true, ruts = true,
  obrasPlate = true, jumpArch = true, confetti = true }
function M.purgeOrphans(all)
  local mine = {}
  for _, it in ipairs(items) do if it.obj then pcall(function() mine[it.obj:getName()] = true end) end end
  for _, l in pairs(M._spare or {}) do
    for _, it in ipairs(l) do if it.obj then pcall(function() mine[it.obj:getName()] = true end) end end
  end
  local n = 0
  for _, cls in ipairs({ 'TSStatic', 'Prefab', 'DecalRoad', 'SFXEmitter', 'PointLight' }) do
    for _, name in ipairs(scenetree.findClassObjects(cls) or {}) do
      local kind = tostring(name):match('^earthRaid_([%w]+)_')
      local ours = all or (kind and (kind == 'line' or M.SHAPES[kind] or M.PREFABS[kind]) and not M.FOREIGN[kind])
      if tostring(name):find('^earthRaid_') and not mine[name] and ours then
        local o = scenetree.findObject(name)
        if o then pcall(function() if o.unload then o:unload() end o:delete() end) n = n + 1 end
      end
    end
  end
  return n
end

-- las líneas pintadas (spray) son DecalRoad: se rehacen en cada colocación
local function applyLine(it)
  local x1, y1, z1, ok1 = M.ground(it.lat, it.lon)
  local x2, y2, z2, ok2 = M.ground(it.lat2, it.lon2)
  if not (x1 and x2) then return false end
  if it.obj then pcall(function() it.obj:delete() end) it.obj = nil end
  local r = createObject('DecalRoad')
  r:setField('material', 0, it.material)
  r:setField('textureLength', 0, '4')
  r:setField('renderPriority', 0, '10')
  r.canSave = false
  serial = serial + 1
  r:registerObject(('earthRaid_line_%d_%d'):format(serial, os.time()))
  if scenetree.MissionGroup then scenetree.MissionGroup:addObject(r) end
  r:insertNode(vec3(x1, y1, z1), it.width, 0)
  r:insertNode(vec3(x2, y2, z2), it.width, 1)
  it.obj, it.pending, it.z = r, not (ok1 and ok2), z1
  return true
end

-- la dirección (dx, dy) girada `yaw` grados en sentido horario
local function rot(dx, dy, yaw)
  local r = math.rad(yaw or 0)
  local c, s = math.cos(r), math.sin(r)
  return dx * c + dy * s, -dx * s + dy * c
end

-- (11-dic, el usuario: «bien alineadas al terreno, he visto algunas volando; deben tener ambas patas tocando el suelo sin
-- enterrarse, ha de quedar realista») las piezas largas (cinta, malla, barreras) se inclinan con el terreno: se mide el
-- suelo en sus dos extremos, la pieza va a la altura media y con la pendiente entre ellos. MARK:slope-align
M.SLOPE_HALF = { tape = 4, tape6 = 3, tape10 = 5, meshBarricade = 5, plasticBarrier = 0.8, plasticBarrierW = 0.8 }
local function endsZ(lat, lon, fx, fy, h)
  local a = rawget(_G, 'beamngEarth_api')
  if not (a and a.toGame and a.toGeo) then return nil end
  local x, y = a.toGame(lat, lon, 0)
  if not x then return nil end
  local function zAt(px, py)
    local la, lo = a.toGeo(px, py, 0)
    if not la then return nil end
    local _, _, z, ok = M.ground(la, lo)
    return ok and z or nil
  end
  local z1, z2 = zAt(x - fx * h, y - fy * h), zAt(x + fx * h, y + fy * h)
  if z1 and z2 then return z1, z2 end
  return nil
end
local function apply(it)
  if it.line then return applyLine(it) end
  local x, y, z, ok = M.ground(it.lat, it.lon)
  if not x then return false end
  it.pending, it.z = not ok, z
  it.px, it.py = x, y   -- (12-dic) dónde quedó: para saber si el usuario lo movió en el editor (userlayout.capture)
  local fx, fy = rot(it.dx, it.dy, it.yaw)
  local h = M.SLOPE_HALF[it.kind]
  -- barreras de plástico (van con yaw 90: su largo es la dirección de la cadena, el eje X del modelo): misma idea,
  -- con la base X' inclinada y el «arriba» perpendicular a ella y al frente del modelo
  if h and ok and math.abs((it.yaw or 0) - 90) < 0.5 then
    local ul = math.sqrt(it.dx * it.dx + it.dy * it.dy)
    if ul > 0.01 then
      local ux, uy = it.dx / ul, it.dy / ul
      local okE, z1, z2 = pcall(endsZ, it.lat, it.lon, ux, uy, h)
      if okE and z1 and z2 and math.abs(z2 - z1) < h * 1.5 then
        local X = vec3(ux * 2 * h, uy * 2 * h, z2 - z1):normalized()
        local P = vec3(fx, fy, 0):normalized()
        local up = X:cross(P)
        if up.z < 0 then P = -P up = X:cross(P) end
        local zc = math.max((z1 + z2) / 2, z - 0.05)
        local q = quatFromDir(P, up:normalized())
        it.obj:setPosRot(x, y, zc + (it.dz or 0), q.x, q.y, q.z, q.w)
        pcall(function() local c1 = it.obj:getTransform():getColumn(1) it.c1x, it.c1y = c1.x, c1.y end)   -- (12-dic) giro real con el que quedó, para userlayout.capture
        return true
      end
    end
  end
  if h and ok and (it.yaw or 0) == 0 then
    local fl = math.sqrt(fx * fx + fy * fy)
    if fl > 0.01 then
      local ux, uy = fx / fl, fy / fl
      local okE, z1, z2 = pcall(endsZ, it.lat, it.lon, ux, uy, h)
      if okE and z1 and z2 and math.abs(z2 - z1) < h * 1.2 then
        local zc = (z1 + z2) / 2
        -- el centro no puede quedar enterrado (un bache en medio): nunca por debajo del suelo del centro
        if zc < z - 0.05 then zc = z - 0.05 end
        local q = quatFromDir(vec3(ux * 2 * h, uy * 2 * h, z2 - z1):normalized(), vec3(0, 0, 1))
        it.obj:setPosRot(x, y, zc + (it.dz or 0), q.x, q.y, q.z, q.w)
        pcall(function() local c1 = it.obj:getTransform():getColumn(1) it.c1x, it.c1y = c1.x, c1.y end)   -- (12-dic) giro real con el que quedó, para userlayout.capture
        return true
      end
    end
  end
  local q = quatFromDir(vec3(fx, fy, 0), vec3(0, 0, 1))
  it.obj:setPosRot(x, y, z + (it.dz or 0), q.x, q.y, q.z, q.w)
  pcall(function() local c1 = it.obj:getTransform():getColumn(1) it.c1x, it.c1y = c1.x, c1.y end)   -- (12-dic) giro real con el que quedó, para userlayout.capture
  return true
end

local function register(o, kind)
  o:setField('canSave', 0, '0')
  o.canSave = false
  serial = serial + 1
  o:registerObject(('earthRaid_%s_%d_%d'):format(kind, serial, os.time()))
  if scenetree.MissionGroup then scenetree.MissionGroup:addObject(o) end
end

-- (11-dic, el usuario: «los objetos tardan en aparecer y me da bastante lag cuando los va cargando; hay que optimizarlo sí
-- o sí») la primera vez que aparece un modelo en la sesión el juego lo lee y lo prepara (tirón). Al empezar el tramo se
-- crea una copia oculta, bajo el mapa, de cada modelo que monta el tramo: el tirón pasa en la cuenta atrás, y como se
-- quedan durante la sesión, el modelo sigue en memoria. Se reparte en varios fotogramas (WARM_PER_CALL por llamada).
-- MARK:warm-shapes
M.WARM_KINDS = { 'tape', 'tape6', 'tape10', 'meshBarricade', 'plasticBarrier', 'plasticBarrierW', 'barrel', 'hayBale', 'hayBale2',
  'cornerR', 'cornerL', 'corner45R', 'corner45L', 'hairpinR', 'hairpinL', 'danger', 'bendL', 'bendR', 'coneS', 'coneY',
  'fenceNgrc', 'fenceBlastr', 'fenceApm', 'fenceRotopad', 'specTarp', 'specTarp2', 'specTarp3', 'tireArrowsR', 'tireArrowsL' }
M.WARM_PER_CALL = 4
M.warm, M.warmIdx = {}, 1
function M.warmShapes()
  local n = 0
  while M.warmIdx <= #M.WARM_KINDS and n < M.WARM_PER_CALL do
    local kind = M.WARM_KINDS[M.warmIdx]
    M.warmIdx = M.warmIdx + 1
    local shape = M.SHAPES[kind]
    if shape and not scenetree.findObject(('earthRaid_warm_%s'):format(kind)) then
      local ok, o = pcall(function()
        local o = createObject('TSStatic')
        o:setField('shapeName', 0, shape)
        o:setField('canSave', 0, '0')
        o.canSave = false
        o:setPosition(vec3(0, 0, -3000))
        o:registerObject(('earthRaid_warm_%s'):format(kind))
        o:setHidden(true)
        return o
      end)
      if ok and o then M.warm[kind] = o end
      n = n + 1
    end
  end
  return M.warmIdx > #M.WARM_KINDS
end
M.SOLID = { tireArrowsL = true, tireArrowsR = true, tireStack = true, potPlant = true, hayBale = true, hayBale2 = true, plasticBarrier = true, plasticBarrierW = true, table = true, chair = true, cushion = true, bigToolbox = true, bigToolbox2 = true, smallToolbox = true,
  tireRack = true, workbench = true, stool = true, gazeboFrame = true }
-- (20-nov, norma del usuario: las vallas que delimitan el circuito NO chocan, para ahorrar; lo que cierra una calle o una
-- zona de escape —pacas y barreras de plástico— sí, con la malla visible, para que el coche no se salga del tramo)
M.HARD = { tireArrowsL = true, tireArrowsR = true, tireStack = true, potPlant = true, hayBale = true, hayBale2 = true, plasticBarrier = true, plasticBarrierW = true }
-- (10-dic, el usuario: «las texturas del puente y del hielo estaban en naranja, NO MATERIAL») algo de la sesión borra
-- los materiales que cargamos a mano (earthRaid_ice, earthRaid_bridge_*: medido, ninguno vivo tras reiniciar el tramo) y
-- los módulos no los volvían a cargar (cargado = true para toda la sesión). Además, el modelo (.dae) se queda en la caché
-- del juego con «NO MATERIAL» y aunque se cargue el material no se arregla: solo con otra ruta al mismo archivo
-- (/dir/./x.dae) se vuelve a leer. matGuard() mira cada pocos segundos si faltan, los carga, sube la generación y
-- vuelve a poner el modelo de cada objeto nuestro con la ruta nueva; shapePath() da la ruta de la generación actual.
-- MARK:mats-guard
M.MAT_SETS = {
  { json = '/art/earthRaid/ice/main.materials.json', names = { 'earthRaid_ice' } },
  { json = '/art/earthRaid/bridge/main.materials.json', names = { 'earthRaid_bridge_deck', 'earthRaid_bridge_beam' } },
}
M.matGen = 0
local matT = 1e9
function M.shapePath(path)
  if M.matGen <= 0 then return path end
  local dir, file = tostring(path):match('^(.*/)([^/]+)$')
  if not dir then return path end
  return dir .. string.rep('./', M.matGen) .. file
end
function M.matGuard(force)
  local now = os.clock()
  if not force and now - matT < 3 then return false end
  matT = now
  local missing = false
  for _, set in ipairs(M.MAT_SETS) do
    for _, n in ipairs(set.names) do
      if not scenetree.findObject(n) then missing = true break end
    end
    if missing then break end
  end
  if not missing then return false end
  for _, set in ipairs(M.MAT_SETS) do pcall(loadJsonMaterialsFile, set.json) end
  M.matGen = M.matGen + 1
  local n = 0
  for _, nm in ipairs(scenetree.findClassObjects('TSStatic') or {}) do
    if tostring(nm):find('^earthRaid_ice_') or tostring(nm):find('^earthRaid_bridge') or tostring(nm):find('^earthRaid_tape') then
      local o = scenetree.findObject(nm)
      if o then
        pcall(function()
          local sh = tostring(o:getField('shapeName', 0)):gsub('/%./', '/')
          o:preApply()
          o:setField('shapeName', 0, M.shapePath(sh))
          o:postApply()
        end)
        n = n + 1
      end
    end
  end
  log('W', TAG, ('materials were gone: reloaded (gen %d), %d objects refreshed'):format(M.matGen, n))
  return true
end

function M.isSolid(kind) return M.SOLID[kind] == true end

-- Las dos paredes de neumáticos con flechas (MARK:tirewall-static): del modelo del juego se quitan las otras cuatro lonas
-- (nodos de la escena COLLADA) y se cargan sus materiales, que solo existen como vehículo
-- (15-dic, BeamNG 0.41) los materiales de vehículo (materialTag1 'vehicle', translúcidos) ya no se pintan en un objeto
-- estático: las paredes de neumáticos salían naranjas con «NO MATERIAL». Se hace una copia estática de cada material (la
-- misma definición, leída de la instalación del jugador, con prefijo er_) en /temp, y el .dae generado apunta a ella.
-- MARK:static-vehicle-mats
local function patEsc(s) return (s:gsub('[%^%$%(%)%%%.%[%]%*%+%-%?]', '%%%0')) end
local function staticMats(srcJson, outJson, dae)
  local j = jsonReadFile(srcJson)
  if type(j) ~= 'table' then return dae end
  local out, names = {}, {}
  for name, m in pairs(j) do
    if type(m) == 'table' and m.Stages then
      local c = { class = 'Material', version = m.version or 1.5, name = 'er_' .. name, mapTo = 'er_' .. name,
        materialTag0 = 'beamng', materialTag1 = 'object', Stages = { m.Stages[1] or {}, {}, {}, {} } }
      if m.alphaTest then c.alphaTest, c.alphaRef = m.alphaTest, m.alphaRef end
      if m.doubleSided then c.doubleSided = true end
      out['er_' .. name] = c
      names[#names + 1] = name
    end
  end
  jsonWriteFile(outJson, out, true)
  pcall(loadJsonMaterialsFile, outJson)
  if dae then
    for _, name in ipairs(names) do
      local function rep(a, b) dae = dae:gsub(patEsc(a), (b:gsub('%%', '%%%%'))) end
      rep('"' .. name .. '-material" name="' .. name .. '"', '"er_' .. name .. '-material" name="er_' .. name .. '"')
      rep('"' .. name .. '-material"', '"er_' .. name .. '-material"')
      rep('"#' .. name .. '-material"', '"#er_' .. name .. '-material"')
    end
  end
  return dae
end

local twReady = false
function M.tirewallShapes()
  if twReady then return true end
  twReady = true
  local mj = '/temp/earthRaid/tirewall_static.materials.json'
  for _, side in ipairs({ 'L', 'R' }) do
    local k = 'tireArrows' .. side
    if not M.SHAPES[k]:find('_v2%.dae$') then M.SHAPES[k] = M.SHAPES[k]:gsub('%.dae$', '_v2.dae') end
  end
  if FS:fileExists(mj) and FS:fileExists(M.SHAPES.tireArrowsL) and FS:fileExists(M.SHAPES.tireArrowsR) then
    pcall(loadJsonMaterialsFile, mj)
    return true
  end
  local src = readFile('/vehicles/tirewall/tirewall.dae')
  if not src then return false end
  src = staticMats('/vehicles/tirewall/main.materials.json', mj, src)
  for _, side in ipairs({ 'L', 'R' }) do
    local s = src
    for _, id in ipairs({ 'tirewall_banner_arrows_R', 'tirewall_banner_arrows_L', 'tirewall_banner_etk', 'tirewall_banner_gripall', 'tirewall_banner_hirochi' }) do
      if id ~= 'tirewall_banner_arrows_' .. side then
        local a = s:find('<node id="' .. id .. '"', 1, true)
        local b = a and s:find('</node>', a, true)
        if a and b then s = s:sub(1, a - 1) .. s:sub(b + 7) end
      end
    end
    writeFile(M.SHAPES['tireArrows' .. side], s)
  end
  return true
end

-- pila de 4 neumáticos: del modelo de 16 con mástil se quitan los neumáticos 5-16 y el mástil (MARK:tirestack-static)
local tsReady = false
function M.tirestackShape()
  if tsReady then return true end
  tsReady = true
  pcall(loadJsonMaterialsFile, '/vehicles/tirestacks/main.materials.json')
  local out = M.SHAPES.tireStack
  if FS:fileExists(out) then return true end
  local s = readFile('/vehicles/tirestacks/tirestacks.DAE') or readFile('/vehicles/tirestacks/tirestacks.dae')
  if not s then return false end
  local drop = { 'tirestack_pole', 'tirestack_attachments' }
  for i = 5, 16 do drop[#drop + 1] = 'tirestack_tire_' .. i end
  for _, id in ipairs(drop) do
    local a = s:find('<node id="' .. id .. '"', 1, true)
    local b = a and s:find('</node>', a, true)
    if a and b then s = s:sub(1, a - 1) .. s:sub(b + 7) end
  end
  writeFile(out, s)
  return true
end

-- (3-dic, el usuario: «el macetero lo podríamos pintar de blanco y verde, la bandera de Andalucía») la maceta redonda de Italia
-- con sus materiales cambiados: el cuerpo blanco y el borde verde (art/earthRaid/pot). MARK:pot-andalucia
local potReady = false
function M.potShape()
  if potReady then return true end
  potReady = true
  pcall(loadJsonMaterialsFile, '/art/earthRaid/pot/main.materials.json')
  local out = M.SHAPES.potPlant
  if FS:fileExists(out) then return true end
  local s = readFile('/levels/italy/art/shapes/misc/italy_planter_round_1.dae')
  if not s then return false end
  s = s:gsub('italy_bld_trim_concrete', 'er_pot_green'):gsub('italy_bld_concrete', 'er_pot_white')
  writeFile(out, s)
  return true
end

-- Coloca un objeto: kind (clave de SHAPES o PREFABS), lat, lon, dx, dy (dirección de marcha), yaw (grados, horario)
local baleMats = false
local function create(kind, opts)
  local shape, prefab, snd = M.SHAPES[kind], M.PREFABS[kind], M.SOUNDS[kind]
  if kind == 'tireArrowsL' or kind == 'tireArrowsR' then M.tirewallShapes() shape = M.SHAPES[kind] end   -- (16-dic) la 1.ª pared salía con el .dae viejo sin textura. MARK:tirewall-first
  if kind == 'tireStack' then M.tirestackShape() end
  if kind == 'potPlant' then M.potShape() end
  if kind == 'potTree' and not M._oliveMats then M._oliveMats = true pcall(loadJsonMaterialsFile, '/levels/italy/art/shapes/trees/trees_italy/main.materials.json') end
  if (kind == 'hayBale' or kind == 'hayBale2') and not baleMats then
    -- los materiales de las pacas solo existen como carga de vehículo: se cargan a mano (18-nov: salían naranjas)
    baleMats = true
    pcall(loadJsonMaterialsFile, '/vehicles/common/loads/haybale/main.materials.json')
  end
  local o
  if kind == 'lamp' then
    -- luz cálida bajo las carpas (se ve de noche)
    o = createObject('PointLight')
    o:setField('radius', 0, '10')
    o:setField('brightness', 0, '1.4')
    o:setField('color', 0, '1 0.82 0.55 1')
    o:setField('castShadows', 0, '0')
    o:setPosition(vec3(0, 0, 0))
  elseif snd then
    o = createObject('SFXEmitter')
    o:setField('fileName', 0, snd.file)
    o:setField('isLooping', 0, snd.loop and '1' or '0')
    o:setField('is3D', 0, '1')
    o:setField('isStreaming', 0, '0')
    o:setField('volume', 0, tostring(snd.volume))
    o:setField('referenceDistance', 0, tostring(snd.ref))
    o:setField('maxDistance', 0, tostring(snd.max))
    o:setField('playOnAdd', 0, '1')
    o:setPosition(vec3(0, 0, 0))
  elseif prefab then
    o = createObject('Prefab')
    o:setField('filename', 0, prefab)
    o:setPosition(vec3(0, 0, 0))
  else
    o = createObject('TSStatic')
    o:setField('shapeName', 0, shape)
    o:setPosition(vec3(0, 0, 0))
    local sc = (opts and tonumber(opts.scale)) or 1   -- (2-dic) flechas grandes en las zonas de escape
    local sxy, sz = (opts and tonumber(opts.scaleXY)) or sc, (opts and tonumber(opts.scaleZ)) or sc   -- (3-dic) maceta gigante
    o.scale = vec3(sxy, sxy, sz)
    -- Colisión (17-nov): solo lo sólido (vallas, colchones, mesas, cajas de herramientas...) choca, con su propia
    -- malla de colisión. Carteles, conos y cintas no: son papel en un palo o plástico, y cerca del coche se cambian
    -- por su versión con física (phys.lua), que se cae o se rompe al tocarla.
    -- (26-nov, el usuario: «todos los objetos que spawneamos, como están en el rally del juego y con sus mismas
    -- condiciones») la colisión es la que trae cada modelo, como los TSStatic del rally de Utah (sin tocar collisionType):
    -- las barreras rojas y blancas, por ejemplo, no chocan. Antes: None salvo lo sólido y Visible Mesh en pacas/barreras.
    if opts and opts.noCollision then o:setField('collisionType', 0, 'None')
    else M.collisionDirty = true end
  end
  if kind == 'ambulance' or phys.PHYS_ONLY[kind] then pcall(function() o:setHidden(true) end) end
  register(o, kind)
  -- las vallas son prefabs (armazón + lona) y sus piezas traen colisión propia: fuera (20-nov, norma del usuario: lo que
  -- delimita el circuito no choca). Las piezas existen desde que el prefab se registra. MARK:fence-nocol-v1
  if prefab and (opts and opts.noCollision) then
    pcall(function()
      local g = o:getChildGroup()
      for i = 0, g:getCount() - 1 do
        local c = Sim.upcast(g:getObject(i))
        if c and c:getClassName() == 'TSStatic' then c:setField('collisionType', 0, 'None') pcall(function() c:postApply() end) end
      end
      M.collisionDirty = true
    end)
  end
  if prefab and o.load then pcall(function() o:load() end) end
  return o
end

-- Los objetos no se crean todos de golpe (un montaje de salida son ~100 y se notaba un tirón de 0,25 s con el sonido
-- entrecortado): se encolan y M.pump los crea poco a poco, con un presupuesto de tiempo por fotograma. El semáforo y
-- los relojes se crean al momento (el reloj del juego los busca enseguida).
M.PUMP_MS = 2.5
M.IMMEDIATE = { tree = true }
local queue = {}
-- Reciclaje entre tramos: al empezar otro tramo lo del anterior no se borra, queda de repuesto; si el nuevo pone el
-- mismo objeto (tipo, opciones, dirección) en el mismo sitio (ida y vuelta, salida donde acabó el otro), se reutiliza
-- en vez de crear uno nuevo. Lo que no se aprovecha se borra cuando su zona ya está montada.
M.REUSE_M = 1.2
M.reused = 0
local spare = {}             -- tipo -> { item... }
M._spare = spare

local function optsKey(o)
  if type(o) ~= 'table' then return '' end
  local ks = {}
  for k, v in pairs(o) do if type(v) ~= 'table' and type(v) ~= 'function' then ks[#ks + 1] = tostring(k) .. '=' .. tostring(v) end end
  table.sort(ks)
  return table.concat(ks, ';')
end

local function dropObj(it)
  pcall(function()
    if it.obj then
      if it.obj.unload then pcall(function() it.obj:unload() end) end
      it.obj:delete()
    end
  end)
  it.obj = nil
end

local function takeSpare(it)
  local l = spare[it.kind]
  if not l or #l == 0 then return false end
  local k = math.cos(math.rad(it.lat))
  local key = optsKey(it.opts)
  local fx, fy = rot(it.dx or 0, it.dy or 1, it.yaw or 0)
  for i, sp in ipairs(l) do
    local ex = (sp.lon - it.lon) * 111195 * k
    local ny = (sp.lat - it.lat) * 111195
    if ex * ex + ny * ny < M.REUSE_M * M.REUSE_M and (sp.key or optsKey(sp.opts)) == key then
      local gx, gy = rot(sp.dx or 0, sp.dy or 1, sp.yaw or 0)
      if fx * gx + fy * gy > 0.97 then
        table.remove(l, i)
        it.obj = sp.obj
        pcall(apply, it)
        M.reused = M.reused + 1
        return true
      end
    end
  end
  return false
end

-- lo de este tramo pasa a ser de repuesto para el siguiente (las luces, sonidos y líneas pintadas no: se borran)
-- el parque de asistencia (boxes, casetas, vallas, TC0) se queda hasta que arranca el tramo (M.releasePark)
M.group = nil
local function parkKeep(it) return it.park == true end

function M.retire()
  phys.clear()
  local kept = {}
  for _, it in ipairs(queue) do if parkKeep(it) then kept[#kept + 1] = it else it.dead = true end end
  local keepQ = {}
  for _, it in ipairs(queue) do if parkKeep(it) then keepQ[#keepQ + 1] = it end end
  queue = keepQ
  kept = {}
  for _, it in ipairs(items) do
    if parkKeep(it) then kept[#kept + 1] = it
    elseif it.obj and not it.line and it.kind ~= 'lamp' and not M.SOUNDS[it.kind] then
      it.key = optsKey(it.opts)
      local l = spare[it.kind] or {}
      spare[it.kind] = l
      l[#l + 1] = it
    else
      dropObj(it)
    end
  end
  items = kept
  M.reused = 0
end

-- el tramo empieza: el parque de asistencia se libera (memoria)
function M.releasePark()
  local rest, n = {}, 0
  for _, it in ipairs(items) do
    if it.park then dropObj(it) n = n + 1 else rest[#rest + 1] = it end
  end
  local q = {}
  for _, it in ipairs(queue) do if it.park then it.dead = true else q[#q + 1] = it end end
  queue, items = q, rest
  if n > 0 then M.collisionDirty = true end
  return n
end

-- borra los de repuesto que no pasen keep(item) (sin keep: todos)
function M.flushSpare(keep)
  local n = 0
  for kind, l in pairs(spare) do
    local rest = {}
    for _, it in ipairs(l) do
      if keep and keep(it) then rest[#rest + 1] = it else dropObj(it) n = n + 1 end
    end
    spare[kind] = rest
  end
  if n > 0 then M.collisionDirty = true end
  return n
end

function M.spareCount()
  local n = 0
  for _, l in pairs(spare) do n = n + #l end
  return n
end

-- (8-dic, el usuario en Montecarlo SS15: «los objetos que aparecen encima de la montaña no tienen ningún sentido; evita
-- que pase y aprovechamos objetos inútiles que afean el tramo») bidones, conos, señales y vallas que caen fuera de la
-- carretera y muy por encima o por debajo de ella (el trazado de rally-maps corta las horquillas por la ladera) no se
-- ponen. Lo del puesto de control, salida, meta, médico, asistencia y cortes de calle no se toca. MARK:props-stray
M.STRAY_KEEP = { start = true, finish = true, finishEntry = true, tc = true, tcEntry = true, stop = true, radio = true,
  medical = true, ambulance = true, rallyCar = true, endArea = true, board1 = true, sensor = true, gazeboFrame = true,
  gazebo3x3 = true, gazebo3x6 = true, gazebo3x6b = true, table = true, chair = true, laptop = true, extinguisher = true,
  tree = true, lamp = true, tape = true, tape6 = true, tape10 = true, bigToolbox = true, bigToolbox2 = true,
  smallToolbox = true, tireRack = true }
M.STRAY_OFF_M = 8        -- a más de esto del eje de la carretera más cercana
M.STRAY_FAR_M = 60       -- (más lejos que esto no hay carretera cerca: un camino generado, se deja)
M.STRAY_DZ = 3.5         -- y con más diferencia de altura que esto
M.strays = 0
local function stray(kind, lat, lon, opts)
  if M.STRAY_KEEP[kind] or M.group == 'park' or (opts and (opts.user or opts.keep)) then return false end
  local ok, res = pcall(function()
    local a = api()
    local x, y = a.toGame(lat, lon, 0)
    if not x then return false end
    local z = core_terrain.getTerrainHeight(vec3(x, y, 0))
    if not z then return false end
    local n1, n2, d = map.findClosestRoad(vec3(x, y, z))
    if not (n1 and n2 and d) or d <= M.STRAY_OFF_M or d > M.STRAY_FAR_M then return false end
    local m = map.getMap()
    local A, B = m.nodes[n1].pos, m.nodes[n2].pos
    local sx, sy = B.x - A.x, B.y - A.y
    local L2 = sx * sx + sy * sy
    local u = L2 > 0.01 and math.max(0, math.min(1, ((x - A.x) * sx + (y - A.y) * sy) / L2)) or 0
    local zr = A.z + (B.z - A.z) * u
    return math.abs(z - zr) > M.STRAY_DZ
  end)
  return ok and res == true
end

function M.add(kind, lat, lon, dx, dy, yaw, opts)
  -- lo que el usuario dejó colocado a mano manda: el montaje automático no pone otro objeto igual encima ni al lado
  -- (userlayout pone M.userGuard). MARK:user-guard
  if M.userGuard and not (opts and opts.user) and M.userGuard(kind, lat, lon) then return nil end
  -- (12-dic) la guardia del tramo (dressing pone M.trackGuard): nada que delimite sobre el trazado, y mallas sin
  -- paralelas ni de más. MARK:track-guard
  if M.trackGuard and not (opts and (opts.user or opts.cached)) then
    local okG, bad = pcall(M.trackGuard, kind, lat, lon, dx, dy, yaw, opts)
    if okG and bad then M.guarded = (M.guarded or 0) + 1 return nil end
  end
  local shape, prefab, snd = M.SHAPES[kind], M.PREFABS[kind], M.SOUNDS[kind]
  if not (shape or prefab or snd or kind == 'lamp') then return nil end
  local it = { kind = kind, lat = lat, lon = lon, dx = dx, dy = dy, yaw = yaw or 180, dz = opts and opts.dz, opts = opts, park = M.group == 'park' or nil }
  if M.tagJob then it.cacheTag = true end   -- lo coloca un trabajo de decoración del montaje (dressing MARK:dress-cache)
  if stray(kind, lat, lon, opts) then
    it.dead = true
    M.strays = M.strays + 1
    return it
  end
  items[#items + 1] = it
  if takeSpare(it) then return it end
  if M.IMMEDIATE[kind] or M.sync then
    local ok, obj = pcall(create, kind, opts)
    if not ok or not obj then log('W', TAG, 'props ' .. kind .. ': ' .. tostring(obj)) return it end
    it.obj = obj
    pcall(apply, it)
  else
    queue[#queue + 1] = it
  end
  return it
end

-- crea lo encolado hasta gastar budgetMs (o M.PUMP_MS); devuelve cuántos quedan
-- (9-dic, el usuario: «los objetos que se colocan bajo la pista o encima y no se ven no tienen sentido; si no se
-- pueden poner junto a la carretera, se omiten y se ahorran objetos») un objeto automático con algo sólido del mapa
-- (un puente, un viaducto, la calzada de otra carretera) entre 0,4 y 6 m por encima de su sitio no se crea: no se vería.
-- Lo colocado a mano por el usuario no se toca. MARK:skip-covered
M.COVER_FROM, M.COVER_TO = 0.4, 6
function M.covered(it)
  if it.userLayout or it.userFixed or (it.opts and it.opts.user) or it.line or not it.lat then return false end
  local ok, res = pcall(function()
    local x, y, z = M.ground(it.lat, it.lon)
    if not x then return false end
    local d = castRayStatic(vec3(x, y, z + M.COVER_FROM), vec3(0, 0, 1), M.COVER_TO - M.COVER_FROM)
    return d ~= nil and d < M.COVER_TO - M.COVER_FROM - 0.05
  end)
  return ok and res == true
end
function M.pump(budgetMs)
  -- MARK:editor-freeze: con el editor abierto no se crea ni se cambia nada (el juego se cerraba)
  if editor and editor.isEditorActive and editor.isEditorActive() then return #queue end
  if M.warmIdx <= #M.WARM_KINDS then pcall(M.warmShapes) end   -- MARK:warm-shapes
  if #queue == 0 then return 0 end
  local t0 = os.clock()
  local limit = (budgetMs or M.PUMP_MS) / 1000
  local i = 1
  while i <= #queue do
    local it = queue[i]
    if not it.dead and not it.hidden and M.covered(it) then
      it.dead = true
      M.coveredSkips = (M.coveredSkips or 0) + 1
    end
    if not it.dead and not it.hidden then
      local ok, obj = pcall(create, it.kind, it.opts)
      if ok and obj then it.obj = obj pcall(apply, it) else log('W', TAG, 'props ' .. it.kind .. ': ' .. tostring(obj)) end
    end
    i = i + 1
    if os.clock() - t0 > limit then break end
  end
  for _ = 1, i - 1 do table.remove(queue, 1) end
  return #queue
end
function M.pending() return #queue end

-- Una línea pintada en el suelo de (lat, lon) a (lat2, lon2): material de spray del juego, ancho en metros
function M.addLine(lat, lon, lat2, lon2, material, width)
  local it = { line = true, kind = 'line', lat = lat, lon = lon, lat2 = lat2, lon2 = lon2,
    material = material or 'spraypaint_mark', width = width or 0.35 }
  items[#items + 1] = it
  pcall(apply, it)
  return it
end

function M.replace() for _, it in ipairs(items) do pcall(apply, it) end end

-- lleva un objeto a otro sitio (lat, lon), con la misma dirección
-- (2-dic, el usuario: «un portátil volando encima de la carretera; debe estar anclado a la mesa») un objeto puede llevar
-- hijos (it.kids: el portátil sobre la mesa) que se mueven y se esconden con él, con su desplazamiento. MARK:prop-kids
function M.attach(parent, kid)
  if not (parent and kid) then return end
  parent.kids = parent.kids or {}
  parent.kids[#parent.kids + 1] = kid
  kid.parent = parent
  kid.dLat, kid.dLon = (kid.lat or parent.lat) - parent.lat, (kid.lon or parent.lon) - parent.lon
end
function M.move(it, lat, lon)
  it.lat, it.lon = lat, lon
  local ok, err = pcall(apply, it)
  for _, k in ipairs(it.kids or {}) do
    if not k.hidden then M.move(k, lat + (k.dLat or 0), lon + (k.dLon or 0)) end   -- (en cadena: carpa → mesa → portátil)
  end
  return ok, err
end

-- Recoloca en altura lo que está a menos de radiusM de (lat, lon): lo que se puso sin terreno cargado y lo que ha
-- quedado por encima o por debajo del suelo (el terreno de BeamNG.Earth se afina al acercarse)
-- NORMA (22-nov): nada se mueve a la vista. A menos de M.NEAR_FREEZE_M del jugador solo se corrige lo que nunca tuvo suelo
-- o ha quedado a más de 1 m de él (flotando o enterrado se ve peor); `free` = pantalla de carga, se corrige todo.
M.NEAR_FREEZE_M = 130
-- (7-dic, noche, pasada de rendimiento en Kefalari: un tirón de ~120 ms cada 1,5 s con el coche parado) el repaso de altura
-- medía el suelo con varios rayos de CADA objeto a menos de 900 m (262 objetos = 90 ms) cada 1,5 s. Ahora, fuera de la
-- pantalla de carga, la medida completa solo se hace con los objetos cuyo terreno ha cambiado (consulta barata de la
-- altura del terreno, la que cambia cuando BeamNG.Earth afina el relieve), los pendientes y unos pocos por turno
-- (REGROUND_RR) para no perder los parches de Earth por encima del terreno; como mucho REGROUND_MAX por llamada.
-- MARK:reground-budget
M.REGROUND_RR = 10
M.REGROUND_MAX = 15
M.REGROUND_FREE_MAX = 30
M.REGROUND_TH_EPS = 0.05
local rrCursor = 0
local function cheapTh(it)
  local a = api()
  if not (a and a.toGame) then return nil end
  local x, y = a.toGame(it.lat, it.lon, 0)
  if not (x and y) then return nil end
  local th = core_terrain and core_terrain.getTerrainHeight and core_terrain.getTerrainHeight(vec3(x, y, 0))
  return type(th) == 'number' and th or nil
end
-- (9-dic, el usuario: «en el cruce he llegado y no han aparecido los objetos») los objetos se crean al empezar el
-- tramo, con el terreno de su zona sin cargar, y quedan a una altura cualquiera hasta que este repaso los pone en el
-- suelo. El repaso iba por orden de lista en 900 m a la redonda, así que los de delante del coche podían esperar detrás
-- de otros lejanos. Ahora primero los de menos de REGROUND_NEAR_M (con su propio cupo) y después el resto.
-- MARK:reground-near-first
M.REGROUND_NEAR_M = 320
-- (9-dic, medido con el usuario conduciendo: cada repaso lanzaba hasta 30 rayos al suelo en un solo fotograma, picos de
-- 26-71 ms cada 1,5 s) con `div` el repaso se hace en `div` trozos más pequeños y seguidos: el mismo trabajo por
-- segundo, repartido. MARK:reground-sliced
function M.reground(lat, lon, radiusM, free, div)
  div = (not free and div and div > 1) and div or 1
  local MAXN, RRN = math.ceil(M.REGROUND_MAX / div), math.ceil(M.REGROUND_RR / div)
  local k = math.cos(math.rad(lat))
  local n, trees = 0, 0
  if not free and radiusM > M.REGROUND_NEAR_M then
    local okN, n1, t1 = pcall(M.reground, lat, lon, M.REGROUND_NEAR_M, nil, div)
    if okN then n, trees = n1 or 0, t1 or 0 end
  end
  local full, rr = 0, 0
  local N = #items
  if N == 0 then return 0, 0 end
  rrCursor = rrCursor % N
  for idx = 1, N do
    local i = (rrCursor + idx - 1) % N + 1
    local it = items[i]
    local dx = (it.lon - lon) * 111195 * k
    local dy = (it.lat - lat) * 111195
    local d2 = dx * dx + dy * dy
    local go = false
    if (it.obj or it.line) and d2 < radiusM * radiusM then
      if free or it.pending or it._th == nil then go = true
      else
        local th = cheapTh(it)
        if th and math.abs(th - it._th) > M.REGROUND_TH_EPS then go = true
        elseif rr < RRN then go = true rr = rr + 1 end
      end
      if go and not free and full >= MAXN then go = false end
      -- MARK:reground-free-cap (14-dic, vigilante: hasta 38 ms) también al apoyar «todo» tras cambiar el terreno hay
      -- tope por llamada; el resto lo recoge la rueda normal en los fotogramas siguientes
      if go and free and full >= M.REGROUND_FREE_MAX then go = false end
    end
    if go then
      full = full + 1
      it._th = cheapTh(it)
      if not free then rrCursor = i end
      local _, _, z, ok = M.ground(it.lat, it.lon)
      local tol = (free or d2 > M.NEAR_FREEZE_M * M.NEAR_FREEZE_M) and 0.25 or 1.0
      if ok and (it.pending or math.abs((it.z or 0) - z) > tol) then
        pcall(apply, it)
        n = n + 1
        if it.kind == 'tree' then trees = trees + 1 end
      end
    end
  end
  return n, trees
end

function M.clear()
  phys.clear()
  M.flushSpare()
  for _, it in ipairs(queue) do it.dead = true end
  queue = {}
  for _, it in ipairs(items) do
    pcall(function()
      if it.obj then
        if it.obj.unload then pcall(function() it.obj:unload() end) end
        it.obj:delete()
      end
    end)
  end
  items = {}
end

-- quita un objeto de la escena sin romper la lista (offRoad no le encontró sitio fuera de la calzada)
function M.hide(it)
  it.hidden = true
  for _, k in ipairs(it.kids or {}) do if not k.hidden then M.hide(k) end end
  phys.forget(it)
  if it.obj then
    pcall(function() if it.obj.unload then it.obj:unload() end it.obj:delete() end)
    it.obj = nil
    M.collisionDirty = true
  end
end

function M.count() return #items end
function M.find(kind) for _, it in ipairs(items) do if it.kind == kind then return it.obj end end end
function M.all() return items end

-- (28-nov, auditoría: el coche del box quedaba a 0,1-0,2 m del poste central de la carpa) el punto de referencia de muchos
-- coches no está en el centro de la carrocería: en sunburst2 y etki va ~0,34 m hacia un lado. Esto devuelve cuánto se
-- desvía la carrocería hacia la derecha del coche respecto a su punto de referencia (m); al colocar un coche se resta para
-- que quede centrado de verdad. Si la caja no es fiable (más de 0,8 m), 0. MARK:body-center
function M.bodyLateral(v)
  local ok, L = pcall(function()
    local wb, p, f = v:getWorldBox(), v:getPosition(), v:getDirectionVector()
    local cx, cy = (wb.minExtents.x + wb.maxExtents.x) / 2, (wb.minExtents.y + wb.maxExtents.y) / 2
    local n = math.sqrt(f.x * f.x + f.y * f.y)
    if n < 0.1 then return 0 end
    local rx, ry = f.y / n, -f.x / n
    return (cx - p.x) * rx + (cy - p.y) * ry
  end)
  if not ok or type(L) ~= 'number' or math.abs(L) > 0.8 then return 0 end
  return L
end


-- La carretera más cercana a (x, y) en planta: n1, n2, distancia, punto más cercano (cx, cy). map.findClosestRoad solo
-- mira unos 100 m (más allá devuelve 128): si no hay nada ahí, se recorre el grafo entero (son pocos cientos de nodos)
function M.nearestRoad(x, y, z, maxD)
  maxD = maxD or 300
  local ok, n1, n2, d = pcall(map.findClosestRoad, vec3(x, y, z or 0))
  local m = map.getMap()
  if not (m and m.nodes) then return nil end
  local function seg(a, b)
    local A, B = m.nodes[a].pos, m.nodes[b].pos
    local sx, sy = B.x - A.x, B.y - A.y
    local L2 = sx * sx + sy * sy
    local u = L2 > 0.01 and math.max(0, math.min(1, ((x - A.x) * sx + (y - A.y) * sy) / L2)) or 0
    local cx, cy = A.x + sx * u, A.y + sy * u
    return math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2), cx, cy
  end
  if ok and n1 and n2 and d and d < 100 and m.nodes[n1] and m.nodes[n2] then
    local dd, cx, cy = seg(n1, n2)
    return n1, n2, dd, cx, cy
  end
  local bd, b1, b2, bx, by = maxD, nil, nil, nil, nil
  for id, nd in pairs(m.nodes) do
    local p = nd.pos
    if math.abs(p.x - x) < maxD + 200 and math.abs(p.y - y) < maxD + 200 then
      for nb in pairs(nd.links or {}) do
        if m.nodes[nb] then
          local dd, cx, cy = seg(id, nb)
          if dd < bd then bd, b1, b2, bx, by = dd, id, nb, cx, cy end
        end
      end
    end
  end
  if b1 then return b1, b2, bd, bx, by end
  return nil
end


-- Índice de todas las carreteras cargadas (tramos entre nodos del grafo), en celdas de 32 m. Se rehace cuando el grafo
-- cambia (BeamNG.Earth carga carreteras nuevas al moverse). Lo usa dressing.offRoad: un objeto no puede quedar en
-- ninguna calzada, ni la del tramo ni las que cruzan.
M.CELL_M = 32
local roadIdx = { n = -1, cells = {}, segs = {}, t = -1e9 }
function M.roadIndex()
  local m = map.getMap()
  if not (m and m.nodes) then return nil end
  -- contar los nodos cuesta: como mucho cada medio segundo
  local now = os.clock()
  if roadIdx.map == m and now - (roadIdx.checked or 0) < 0.5 then return roadIdx end
  local count = 0
  for _ in pairs(m.nodes) do count = count + 1 end
  roadIdx.checked = now
  if count == roadIdx.n and roadIdx.map == m then return roadIdx end
  local cells, segs, C = {}, {}, M.CELL_M
  local seen = {}
  for id, nd in pairs(m.nodes) do
    for nb in pairs(nd.links or {}) do
      local o = m.nodes[nb]
      if o and not seen[tostring(nb) .. '|' .. tostring(id)] then
        seen[tostring(id) .. '|' .. tostring(nb)] = true
        local A, B = nd.pos, o.pos
        local sg = { ax = A.x, ay = A.y, bx = B.x, by = B.y, ra = nd.radius or 3, rb = o.radius or 3 }
        segs[#segs + 1] = sg
        local pad = math.max(sg.ra, sg.rb) + 4
        local x0, x1 = math.floor((math.min(A.x, B.x) - pad) / C), math.floor((math.max(A.x, B.x) + pad) / C)
        local y0, y1 = math.floor((math.min(A.y, B.y) - pad) / C), math.floor((math.max(A.y, B.y) + pad) / C)
        if (x1 - x0 + 1) * (y1 - y0 + 1) <= 400 then
          for cx = x0, x1 do
            for cy = y0, y1 do
              local k = cx .. ':' .. cy
              local l = cells[k]
              if not l then l = {} cells[k] = l end
              l[#l + 1] = sg
            end
          end
        end
      end
    end
  end
  -- el trazado del tramo donde el juego no tiene carretera (pistas de tierra, caminos): también cuenta como calzada,
  -- con la anchura de su superficie, para que nada se quede encima (17-nov: una ruta de tierra importada por un amigo
  -- del usuario se montó mal porque el grafo no tenía ese camino)
  local virt = 0
  for _, sg in ipairs(M._virtual or {}) do
    local mx, my = (sg.ax + sg.bx) / 2, (sg.ay + sg.by) / 2
    local covered = false
    for _, g in ipairs(cells[math.floor(mx / C) .. ':' .. math.floor(my / C)] or {}) do
      local gx, gy = g.bx - g.ax, g.by - g.ay
      local L2 = gx * gx + gy * gy
      local u = L2 > 0.01 and math.max(0, math.min(1, ((mx - g.ax) * gx + (my - g.ay) * gy) / L2)) or 0
      if (mx - g.ax - gx * u) ^ 2 + (my - g.ay - gy * u) ^ 2 < M.VIRTUAL_COVER_M ^ 2 then covered = true break end
    end
    if not covered then
      virt = virt + 1
      segs[#segs + 1] = sg
      local pad = sg.ra + 4
      for cx = math.floor((math.min(sg.ax, sg.bx) - pad) / C), math.floor((math.max(sg.ax, sg.bx) + pad) / C) do
        for cy = math.floor((math.min(sg.ay, sg.by) - pad) / C), math.floor((math.max(sg.ay, sg.by) + pad) / C) do
          local k = cx .. ':' .. cy
          local l = cells[k]
          if not l then l = {} cells[k] = l end
          l[#l + 1] = sg
        end
      end
    end
  end
  roadIdx = { n = count, map = m, cells = cells, segs = segs, version = (roadIdx.version or 0) + 1, checked = now, virtual = virt }
  return roadIdx
end

M.VIRTUAL_COVER_M = 15   -- solo donde no hay ninguna carretera del juego a menos de esto (el KMZ suele ir desplazado unos metros)
-- trazados que cuentan como calzada aunque el grafo no los tenga: lista de puntos {x, y} del juego y media anchura
function M.setVirtualRoad(pts, halfW)
  local v = {}
  for i = 2, #(pts or {}) do
    local a, b = pts[i - 1], pts[i]
    v[#v + 1] = { ax = a[1], ay = a[2], bx = b[1], by = b[2], ra = halfW, rb = halfW, virtual = true }
  end
  M._virtual = v
  roadIdx.n = -1
  roadIdx.checked = 0
end

-- los tramos de carretera cerca de (x, y)
function M.roadsAt(x, y)
  local ix = M.roadIndex()
  if not ix then return nil end
  return ix.cells[math.floor(x / M.CELL_M) .. ':' .. math.floor(y / M.CELL_M)] or {}, ix
end

-- Vecinos de cada nodo del grafo en los dos sentidos: BeamNG.Earth guarda cada enlace en uno solo de sus extremos
-- (17-nov: por eso la carretera de antes de la salida no se encontraba y el TC caía en un prado)
local adj = { map = nil, n = -1 }
function M.neighbors(id)
  local m = map.getMap()
  if not (m and m.nodes) then return {} end
  local count = 0
  if adj.map == m and os.clock() - (adj.t or 0) < 0.5 then
    return adj.list[id] or {}
  end
  for _ in pairs(m.nodes) do count = count + 1 end
  if adj.map ~= m or adj.n ~= count then
    local list = {}
    for a, nd in pairs(m.nodes) do
      for b in pairs(nd.links or {}) do
        if m.nodes[b] then
          list[a] = list[a] or {}
          list[b] = list[b] or {}
          list[a][b] = true
          list[b][a] = true
        end
      end
    end
    adj = { map = m, n = count, list = list }
  end
  adj.t = os.clock()
  return adj.list[id] or {}
end

-- MARK:forests-near (14-dic, vigilante de rendimiento: dressing.railNear 6 ms por llamada, pathgen.roadSweep 13 ms)
-- BeamNG.Earth tiene más de 2500 objetos Forest y casi todos están vacíos o lejos; preguntarles uno a uno en cada consulta
-- era el coste. Aquí, la lista de los que tienen algo a menos de FOREST_NEAR_M del coche, rehecha como mucho cada
-- FOREST_NEAR_S (o al moverse el coche FOREST_NEAR_MOVE_M). Todo el que busque en el bosque recorre solo esta lista.
M.FOREST_NEAR_M, M.FOREST_NEAR_S, M.FOREST_NEAR_MOVE_M = 500, 3, 80
-- (14-dic, vigilante: rehacer la lista de una vez eran hasta 79 ms, 146 veces en una pasada) la lista se rehace por
-- partes: FOREST_NEAR_SLICE bosques o FOREST_NEAR_MS por llamada; mientras tanto vale la anterior
M.FOREST_NEAR_SLICE, M.FOREST_NEAR_MS = 150, 2
local fnList, fnAt, fnX, fnY = nil, -1e9, 0, 0
local fnJob = nil
local function fnStep(job, slice, ms)
  local tm = hptimer()
  local n = 0
  while job.i <= #job.names do
    local f = scenetree.findObject(job.names[job.i])
    if f then
      local ok, items = pcall(function() return f:getData():getItemsCircle(job.c, job.r) end)
      if ok and items and #items > 0 then job.out[#job.out + 1] = job.names[job.i] end
    end
    job.i, n = job.i + 1, n + 1
    if slice and (n >= slice or (n % 20 == 0 and tm:stop() > ms)) then return false end
  end
  return true
end
function M.forestsNear()
  local v = be and be:getPlayerVehicle(0)
  local p = v and v:getPosition()
  if not p then return fnList or scenetree.findClassObjects('Forest') or {} end
  local now = os.clock()
  if not fnList then
    -- la primera vez (en la carga del tramo), entera
    local job = { names = scenetree.findClassObjects('Forest') or {}, i = 1, out = {}, c = vec3(p.x, p.y, p.z), r = M.FOREST_NEAR_M }
    fnStep(job)
    fnList, fnAt, fnX, fnY = job.out, now, p.x, p.y
    return fnList
  end
  if not fnJob then
    local moved = (p.x - fnX) ^ 2 + (p.y - fnY) ^ 2
    if now - fnAt > M.FOREST_NEAR_S or moved > M.FOREST_NEAR_MOVE_M ^ 2 then
      fnJob = { names = scenetree.findClassObjects('Forest') or {}, i = 1, out = {}, c = vec3(p.x, p.y, p.z), r = M.FOREST_NEAR_M, x = p.x, y = p.y, step = -1 }
    end
  end
  if fnJob and fnJob.step ~= now then
    fnJob.step = now
    if fnStep(fnJob, M.FOREST_NEAR_SLICE, M.FOREST_NEAR_MS) then
      fnList, fnAt, fnX, fnY = fnJob.out, now, fnJob.x, fnJob.y
      fnJob = nil
    end
  end
  return fnList
end

return M
