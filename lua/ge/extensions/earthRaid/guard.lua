-- Earth.Raid: sin trampas (18-nov, el usuario). Durante un tramo no se puede cambiar de coche ni teletransportarse
-- (F7 = dropPlayerAtCameraNoReset, volver a casa, cambiar de vehículo, selector de vehículos y piezas). Se puede
-- recuperar el coche (R, o mantenerlo para volver atrás en el tiempo) con su penalización.
--  - Tramo suelto: el coche se puede cambiar hasta fichar en el TC.
--  - Rally completo: solo en la asistencia.
-- Si el coche cambia de todos modos (p. ej. desde el menú), el tramo o el rally se anula.
local M = {}

M.GROUP = 'earthRaidNoCheat'
M.ACTIONS = { 'loadHome', 'switch_previous_vehicle', 'switch_next_vehicle', 'dropPlayerAtCamera',
  'dropPlayerAtCameraNoReset', 'vehicle_selector', 'parts_selector', 'reload_vehicle', 'reload_all_vehicles',
  'recover_to_last_road' }

local blocked = false
local vid = nil

local function filter() return rawget(_G, 'core_input_actionFilter') end

local function setBlocked(on)
  if on == blocked then return end
  local f = filter()
  if f and f.setGroup and f.addAction then
    pcall(f.setGroup, M.GROUP, M.ACTIONS)
    pcall(f.addAction, 0, M.GROUP, on)
  end
  blocked = on
end

local function playerId()
  local v = getPlayerVehicle and getPlayerVehicle(0)
  return v and v:getID() or nil
end

-- ¿está permitido cambiar de coche ahora?
local function allowed(stage, rally)
  if rally.active() then
    local R = rally.state()
    return R and R.phase == 'service'
  end
  local S = stage.state()
  if not S then return true end
  if S.phase == 'grid' then return true end   -- circuito: en la parrilla, hasta pulsar Iniciar
  return S.phase == 'approach' and S.tcTime == nil
end

-- (3-dic, el usuario: «otra vez no responde a los pedales ni al volante») el sistema de asientos de BeamNG
-- (gameplay_seatOccupants) dejaba al jugador como «passenger» del coche nuevo tras recolocarlo, y eso bloquea los mandos
-- (máscara de VehicleCommonActionMap). El mod Hands on the Wheel lo deja así al pasar al jugador a «sin asiento» con el
-- permiso que tuviera en ese momento. Si el coche del jugador no tiene conductor, se le devuelve el permiso de conductor.
-- MARK:driver-seat
local seatT = 0
local function keepDriver(dt)
  seatT = seatT + (dt or 0.02)
  if seatT < 1 then return end
  seatT = 0
  local G = rawget(_G, 'gameplay_seatOccupants')
  if not (G and G.getPlayerPresence and G.getSeats) then return end
  local vidNow = be and be.getPlayerVehicleID and be:getPlayerVehicleID(0)
  if not vidNow or vidNow == -1 then return end
  local okP, pr = pcall(G.getPlayerPresence, 0)
  if not okP or type(pr) ~= 'table' or pr.vehicleId ~= vidNow then return end
  local mode = pr.permissionOverride or pr.permissionMode
  if mode ~= 'passenger' then return end
  local okD, drv = pcall(G.getDriverPlayer, vidNow)
  if okD and drv ~= nil and drv ~= 0 then return end
  if pr.seatId == nil and G.requestUnseatedPresence then
    pcall(G.requestUnseatedPresence, 0, vidNow, 'driver')
  else
    local seat
    local okS, seats = pcall(G.getSeats, vidNow)
    for _, st in ipairs(okS and seats or {}) do if st.isDriver or st.driver then seat = st.id or st.seatId break end end
    if seat and G.requestEnterSeat then pcall(G.requestEnterSeat, vidNow, seat, 0, 'driver') end
  end
  log('W', 'earthRaid', 'player had passenger seat permission on its own car: driver restored')
end

-- cada fotograma (main.onUpdate); onCheat(msg) anula el tramo o el rally
function M.update(stage, rally, onCheat, dt)
  if stage.state() ~= nil or rally.active() then pcall(keepDriver, dt) end   -- (solo con un tramo o rally del mod: el taxi del juego sí va de pasajero)
  local active = stage.state() ~= nil or rally.active()
  if not active then
    setBlocked(false)
    vid = nil
    return
  end
  local ok = allowed(stage, rally)
  setBlocked(not ok)
  local id = playerId()
  if ok or not vid then vid = id return end
  if id and id ~= vid then
    vid = nil
    setBlocked(false)
    if onCheat then onCheat() end
  end
end

function M.release() setBlocked(false) vid = nil end

return M
