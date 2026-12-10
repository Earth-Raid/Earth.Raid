-- Earth.Raid: cámara para OBS mientras se conduce (9-dic, el usuario: «diferentes planos de cámara, de exterior o dron,
-- mientras yo conduzco con mi HUD, como el plugin de Assetto Corsa para OBS»).
-- Una vista aparte del juego (RenderView, como la ventana del semáforo) que sigue al coche del jugador sin interfaz, dibujada
-- en una ventana ImGui propia. ImGui tiene las ventanas múltiples activadas: la ventana se puede arrastrar fuera del juego
-- (a otra pantalla) y OBS la captura con «Captura de ventana». El jugador sigue con su cámara y su HUD en la pantalla del juego.
-- Cuesta un segundo dibujado de la escena mientras está abierta: solo para rodar.
-- Uso (consola o MCP): earthRaid_obscam.start('chase'|'drone'|'side'|'low'|'heli'|'auto'[, w, h]), .mode(m), .stop()
local M = {}
local TAG = 'earthRaid.obscam'
local im = ui_imgui
local imUtils = require('ui/imguiUtils')

M.VIEW = 'earthRaidObsCam'
M.TITLE = 'Earth.Raid OBS cam'
M.W, M.H = 1920, 1080
M.FOV = 60
M.AUTO_S = 8
-- posición respecto al coche (atrás, lado, alto) y punto al que mira (adelante, alto); suavizado (1/s)
M.MODES = {
  chase = { back = 7.5, side = 0, up = 2.4, ahead = 6, lookUp = 0.9, k = 5, fov = 62 },
  low = { back = 5, side = 0.9, up = 0.55, ahead = 25, lookUp = 0.6, k = 7, fov = 70 },
  side = { back = 1.5, side = 6.5, up = 1.3, ahead = 1, lookUp = 0.7, k = 4, fov = 55 },
  drone = { back = 22, side = 4, up = 13, ahead = 12, lookUp = 0, k = 1.6, fov = 55 },
  heli = { back = 0, side = 0, up = 55, ahead = 0, lookUp = 0, k = 0.8, fov = 40, orbit = 70 },
}
M.AUTO = { 'chase', 'drone', 'side', 'low', 'heli' }

local S = nil   -- { mode, view, pos, look, t, autoI, autoT, orbitA }

local function ensureView(w, h)
  local v = RenderViewManagerInstance:getOrCreateView(M.VIEW)
  if not v then return nil end
  v.luaOwned = true
  v.namedTexTargetColor = M.VIEW
  v.renderCubemap = false
  v.renderEditorIcons = false
  v.renderEditorGizmo = false
  v.renderShadows = true
  v.usePostEffects = true
  v.resolution = Point2I(w, h)
  v.viewPort = RectI(0, 0, w, h)
  v.compositeRect = RectI(0, 0, 0, 0)   -- no se pinta encima del juego: solo en su textura
  return v
end

function M.start(mode, w, h)
  M.W, M.H = w or M.W, h or M.H
  if not RenderViewManagerInstance then return 'sin RenderView' end
  S = { mode = mode or 'chase', t = 0, autoI = 1, autoT = 0, orbitA = 0 }
  if S.mode == 'auto' then S.auto = true S.mode = M.AUTO[1] end
  S.view = ensureView(M.W, M.H)
  log('I', TAG, 'on (' .. tostring(mode) .. ')')
  return S.view and 'on' or 'sin vista'
end

function M.mode(m)
  if not S then return M.start(m) end
  S.auto = m == 'auto'
  S.mode = S.auto and M.AUTO[1] or m
  S.pos, S.look = nil, nil   -- corte seco al cambiar de plano
  return S.mode
end

function M.stop()
  if S then
    pcall(function() RenderViewManagerInstance:destroyView(M.VIEW) end)
    S = nil
    log('I', TAG, 'off')
  end
  return 'off'
end

function M.active() return S ~= nil end

local function lerp(a, b, f) return a + (b - a) * f end

local function camUpdate(dt)
  local veh = be:getPlayerVehicle(0)
  if not veh then return false end
  local P = M.MODES[S.mode] or M.MODES.chase
  local p = veh:getPosition()
  local d = veh:getDirectionVector() d.z = 0
  if d:squaredLength() < 1e-4 then d = vec3(0, 1, 0) end
  d:normalize()
  local r = vec3(d.y, -d.x, 0)
  local up = vec3(0, 0, 1)
  local tp, tl
  if P.orbit then
    S.orbitA = S.orbitA + dt * 0.08
    tp = p + vec3(math.cos(S.orbitA), math.sin(S.orbitA), 0) * P.orbit + up * P.up
    tl = p
  else
    tp = p - d * P.back + r * P.side + up * P.up
    tl = p + d * P.ahead + up * P.lookUp
  end
  -- que no quede bajo tierra ni dentro de un talud: por encima del terreno y con vista libre al coche
  local gz = core_terrain and core_terrain.getTerrainHeight(tp)
  if gz and tp.z < gz + 0.4 then tp.z = gz + 0.4 end
  local from = p + up * 1.0
  local dir = tp - from
  local len = dir:length()
  if len > 0.5 then
    local hit = castRayStatic(from, dir / len, len)
    if hit and hit > 0 and hit < len - 0.3 then tp = from + dir / len * math.max(1.5, hit - 0.5) + up * 0.8 end
  end
  if not S.pos then S.pos, S.look = tp, tl end
  local f = 1 - math.exp(-dt * P.k)
  local fl = 1 - math.exp(-dt * (P.k * 2))
  S.pos = vec3(lerp(S.pos.x, tp.x, f), lerp(S.pos.y, tp.y, f), lerp(S.pos.z, tp.z, f))
  S.look = vec3(lerp(S.look.x, tl.x, fl), lerp(S.look.y, tl.y, fl), lerp(S.look.z, tl.z, fl))
  local q = quatFromDir(S.look - S.pos, up)
  local ok = RenderViewManagerInstance:updateViewCamera(M.VIEW, S.pos.x, S.pos.y, S.pos.z, q.x, q.y, q.z, q.w,
    P.fov or M.FOV, 0.1, 2000, false, 0)
  if S.view then
    S.view.active = ok and true or false
    local main = RenderViewManagerInstance:getView('main')
    if main then S.view.currentExposure = main.currentExposure end
  end
  return ok
end

local function draw()
  local flags = im.WindowFlags_NoScrollbar + im.WindowFlags_NoScrollWithMouse + im.WindowFlags_NoCollapse
  im.SetNextWindowSize(im.ImVec2(M.W / 2, M.H / 2 + 20), im.Cond_FirstUseEver)
  im.PushStyleVar2(im.StyleVar_WindowPadding, im.ImVec2(0, 0))
  if im.Begin(M.TITLE, nil, flags) then
    local tex = imUtils.texObj('#' .. M.VIEW)
    local a = im.GetContentRegionAvail()
    if tex and tex.tex then im.Image(tex.tex:getID(), im.ImVec2(a.x, a.y)) end
  end
  im.End()
  im.PopStyleVar()
end

function M.onUpdate(dtReal)
  if not S then return end
  local dt = math.min(dtReal or 0.016, 0.1)
  if S.auto then
    S.autoT = S.autoT + dt
    if S.autoT >= M.AUTO_S then
      S.autoT = 0
      S.autoI = S.autoI % #M.AUTO + 1
      S.mode = M.AUTO[S.autoI]
      S.pos, S.look = nil, nil
    end
  end
  local ok, err = pcall(camUpdate, dt)
  if not ok then log('W', TAG, tostring(err)) end
  ok, err = pcall(draw)
  if not ok then log('W', TAG, 'draw: ' .. tostring(err)) end
end

function M.onExtensionUnloaded() M.stop() end

return M
