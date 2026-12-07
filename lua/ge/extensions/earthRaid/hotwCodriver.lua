-- Earth.Raid · copiloto sentado en el coche con el mod Hands On The Wheel (HOTW, de 1Matzh) — 7-dic-2026
--
-- Si HOTW está instalado y activo, al empezar un tramo se sienta un copiloto en el asiento delantero libre, con el mismo
-- personaje que lleva el piloto (p. ej. «Original Driver», casco y guantes). Al parar el tramo se quita, si lo puso
-- Earth.Raid. Solo usa las funciones públicas de la extensión `hotw` (no copia ni cambia nada del mod).
--
-- HOTW elige el pasajero al azar entre los personajes permitidos: para que salga el del piloto se deja permitido solo
-- ese un momento y después se vuelve a la lista que tenía el jugador.

local M = {}
local TAG = 'earthRaid.hotwCodriver'

M.added = nil   -- { vid, seat }: el copiloto que puso Earth.Raid

local function api()
  local h = extensions.hotw
  if not (h and h.getPassengers and h.setPassengerSeat) then return nil end
  return h
end

-- asiento delantero que no es el del piloto
local function frontSeat(st)
  for _, s in ipairs(st.seats or {}) do
    if s.row == 1 and not s.driver and s.available and not s.blocked then return s end
  end
end

function M.add()
  local h = api()
  if not h then return false, 'no hotw' end
  local st = h.getPassengers()
  if not (st and st.success) then return false, 'no state' end
  local seat = frontSeat(st)
  if not seat then return false, 'no seat' end
  if seat.enabled then return true, 'already' end   -- ya hay copiloto (puesto por el jugador): no se toca

  local driver = 'default'
  pcall(function() local c = h.getCharacterColors(); if c and c.character then driver = c.character end end)

  -- solo el personaje del piloto permitido mientras se sienta el copiloto; después, la lista del jugador
  local before = {}
  for id, on in pairs(st.allowed or {}) do before[id] = on end
  for id, on in pairs(before) do if on and id ~= driver then h.setPassengerCharacterAllowed(id, false) end end
  if not before[driver] then h.setPassengerCharacterAllowed(driver, true) end
  local r = h.setPassengerSeat(seat.id, true)
  for id, on in pairs(before) do if on and id ~= driver then h.setPassengerCharacterAllowed(id, true) end end
  if not before[driver] then h.setPassengerCharacterAllowed(driver, false) end

  local ok = r and r.success ~= false
  if ok then
    local veh = be:getPlayerVehicle(0)
    M.added = { vid = veh and veh:getID(), seat = seat.id }
  end
  log('I', TAG, string.format('copiloto %s en %s (%s)', ok and 'sentado' or 'NO sentado', tostring(seat.id), driver))
  return ok
end

function M.remove()
  local h, a = api(), M.added
  M.added = nil
  if not (h and a) then return false end
  local veh = be:getPlayerVehicle(0)
  if not veh or veh:getID() ~= a.vid then return false end   -- otro coche: el suyo ya no está
  local r = h.setPassengerSeat(a.seat, false)
  return r and r.success ~= false
end

return M
