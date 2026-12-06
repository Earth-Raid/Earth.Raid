-- Earth.Raid: editor sencillo de las pegatinas del coche Earth.Raid (ventana del juego, ImGui).
-- Se abre desde el panel de Earth.Raid (botón 🏷) o con earthRaid_main.uiStickerEditor(). Extensión: earthRaid_stickerEditor.
-- Lista de pegatinas, botones grandes para moverlas y cambiar su tamaño, logo y zona, y vista previa en el coche al momento.
-- Guarda en /settings/earthRaid/stickers.json (la copia del jugador, que manda sobre la del mod).

local M = {}
local TAG = 'earthRaid.stickerEditor'
local im = ui_imgui

local USER_FILE = '/settings/earthRaid/stickers.json'
local MOD_FILE = '/vehicles/sunburst2/earthraid/stickers.json'
local SPONSORS = '/art/earthRaid/brand/sponsors/'

local open = nil        -- im.BoolPtr de la ventana
local list = {}         -- pegatinas en edición
local doors = nil       -- { names = {f,y,w}, panel = {f,y,h} } de la puerta delantera
local sel = 1           -- número de pegatina, o 'names' / 'panel'
local dirty, wait = false, 0
local saved = true
local msg, msgT = nil, 0
local logos = {}
local fine = nil        -- im.BoolPtr: pasos finos

local function livery() return require('earthRaid/livery') end

local function es()
  local ok, l = pcall(function() return Lua:getSelectedLanguage() end)
  return not (ok and type(l) == 'string') or l:sub(1, 2) == 'es'
end
local function T(sp, en) return es() and sp or en end

local ZONES = { 'side', 'roof', 'hood', 'spoiler', 'front', 'rear' }
local function zoneName(z)
  if z == 'roof' then return T('Techo', 'Roof') end
  if z == 'hood' then return T('Capó', 'Bonnet') end
  if z == 'spoiler' then return T('Alerón (los dos lados)', 'Spoiler (both sides)') end
  if z == 'front' then return T('Delante (paragolpes)', 'Front bumper') end
  if z == 'rear' then return T('Detrás (paragolpes)', 'Rear bumper') end
  return T('Laterales (los dos)', 'Sides (both)')
end
-- valores de partida al cambiar de zona
local DEFAULTS = {
  side = { f = 0.5, y = 0.6, w = 0.08 }, roof = { f = 0.34, s = 0.64, w = 0.30 },
  front = { pos = 0.5, y = 0.12, w = 0.2 }, rear = { pos = 0.5, y = 0.68, w = 0.24 },
  hood = { f = 0.56, pos = 0.5, w = 0.4 }, spoiler = { f = 0.6, y = 0.5, w = 0.7 },
}

local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
local function round3(v) return math.floor(v * 1000 + 0.5) / 1000 end

local function deepcopy(t) return jsonDecode(jsonEncode(t)) end

local function scanLogos()
  logos = {}
  local seen = {}
  for _, f in ipairs(FS:findFiles(SPONSORS, 'sp_*.png', 0, true, false)) do
    local n = f:match('sp_(.-)%.png$')
    if n then
      if n:match('^escudo_') then n = 'escudo_{ring}'
      elseif n:match('_[wd]$') then n = n:gsub('_[wd]$', '_{ink}') end
      if not seen[n] then seen[n] = true logos[#logos + 1] = n end
    end
  end
  table.sort(logos)
end

local function logoLabel(n)
  if n:find('^escudo') then return T('ESCUDO EARTH.RAID', 'EARTH.RAID SHIELD') end
  return (n:gsub('_{ink}', '')):upper()
end

local function notify(text) msg, msgT = text, 3 end

local function preview()
  local ok, err = pcall(function() return livery().apply(nil, { stickers = list, doors = doors, preview = true, highlight = type(sel) == 'number' and sel or nil }) end)
  if not ok then log('W', TAG, tostring(err)) end
end

local function changed() dirty, wait, saved = true, 0.35, false end
-- solo repintar (p. ej. al elegir otra pegatina, para mover el marco), sin marcar cambios
local function refresh() dirty, wait = true, 0.2 end
local lastSel

local function load()
  list = deepcopy(livery().stickers() or {})
  doors = deepcopy(livery().doorsConfig() or livery().DOOR_DEFAULTS)
  for k, v in pairs(livery().DOOR_DEFAULTS) do
    if type(doors[k]) ~= 'table' then doors[k] = deepcopy(v) end
  end
  if type(sel) == 'number' then sel = math.min(math.max(sel, 1), math.max(#list, 1)) end
  saved = true
end

local function save()
  local mod = jsonReadFile(MOD_FILE) or {}
  local out = { _ayuda = mod._ayuda, version = 2, doors = doors, stickers = list }
  for _, part in pairs(doors or {}) do
    for k, v in pairs(part) do if type(v) == 'number' then part[k] = round3(v) end end
  end
  for _, st in ipairs(list) do
    for k, v in pairs(st) do if type(v) == 'number' then st[k] = round3(v) end end
  end
  if jsonWriteFile(USER_FILE, out, true) then
    saved = true
    pcall(function() livery().apply(nil) end)   -- textura definitiva a resolución completa
    notify(T('Guardado', 'Saved'))
  else
    notify(T('No se pudo guardar', 'Could not save'))
  end
end

-- mover la pegatina elegida: dx = a lo largo (morro/cola o izquierda/derecha), dy = altura (arriba/abajo o centro/borde)
local function move(dx, dy)
  local step = (fine and fine[0]) and 0.004 or 0.015
  if sel == 'names' or sel == 'panel' then
    local d = doors[sel]
    d.f = clamp((d.f or 0.37) + dx * step, 0, 1)
    d.y = clamp((d.y or 0.5) + dy * step * 2, 0, 1)
    changed()
    return
  end
  local st = list[sel]
  if not st then return end
  if st.zone == 'hood' then
    st.pos = clamp((st.pos or 0.5) + dx * step * 2, 0, 1)
    st.f = clamp((st.f or 0.56) - dy * step * 2, 0, 1)
  elseif st.zone == 'spoiler' then
    st.f = clamp((st.f or 0.6) + dx * step * 3, 0, 1)
    st.y = clamp((st.y or 0.5) + dy * step * 3, 0, 1)
  elseif st.zone == 'roof' then
    st.f = clamp((st.f or 0.34) + dx * step, 0, 1)
    st.s = clamp((st.s or 0.6) + dy * step * 2, 0, 1)
  elseif st.zone == 'front' or st.zone == 'rear' then
    st.pos = clamp((st.pos or 0.5) + dx * step, 0, 1)
    st.y = clamp((st.y or 0.5) + dy * step * 2, 0, 1)
  else
    st.f = clamp((st.f or 0.5) + dx * step, 0, 1)
    st.y = clamp((st.y or 0.6) + dy * step * 2, 0, 1)
  end
  changed()
end

local function resize(k)
  local step = (fine and fine[0]) and 1.03 or 1.1
  if sel == 'names' then
    doors.names.w = clamp((doors.names.w or 0.22) * (k > 0 and step or 1 / step), 0.08, 0.5)
    changed()
    return
  elseif sel == 'panel' then
    doors.panel.h = clamp((doors.panel.h or 0.305) * (k > 0 and step or 1 / step), 0.1, 0.6)
    changed()
    return
  end
  local st = list[sel]
  if not st then return end
  st.w = clamp((st.w or 0.08) * (k > 0 and step or 1 / step), 0.02, 0.8)
  changed()
end

local function bigButton(label, w)
  return im.Button(label, im.ImVec2(w or 110, 34))
end

local function dirLabels(st)
  if st.zone == 'hood' then
    return T('<  Izquierda', '<  Left'), T('Derecha  >', 'Right  >'), T('^  Al parabrisas', '^  To windscreen'), T('v  Al morro', 'v  To front')
  elseif st.zone == 'spoiler' then
    return T('<  Adelante', '<  Forward'), T('Atrás  >', 'Back  >'), T('^  Arriba', '^  Up'), T('v  Abajo', 'v  Down')
  elseif st.zone == 'roof' then
    return T('<  Al morro', '<  To front'), T('A la cola  >', 'To rear  >'), T('^  Al centro', '^  To centre'), T('v  Al borde', 'v  To edge')
  elseif st.zone == 'front' or st.zone == 'rear' then
    return T('<  Izquierda', '<  Left'), T('Derecha  >', 'Right  >'), T('^  Arriba', '^  Up'), T('v  Abajo', 'v  Down')
  end
  return T('<  Al morro', '<  To front'), T('A la cola  >', 'To rear  >'), T('^  Arriba', '^  Up'), T('v  Abajo', 'v  Down')
end

local function draw()
  im.SetNextWindowSize(im.ImVec2(380, 560), im.Cond_FirstUseEver)
  if im.Begin(T('Earth.Raid · Pegatinas del coche', 'Earth.Raid · Car stickers') .. '###earthRaidStickers', open) then
    if sel ~= lastSel then lastSel = sel refresh() end
    if not livery().isEarthRaidCar() then
      im.TextWrapped(T('Sube a un Sunburst con una configuración Earth.Raid para ver los cambios en el coche.',
        'Get in a Sunburst with an Earth.Raid configuration to see the changes on the car.'))
      im.Separator()
    end

    -- 1. lista
    im.Text(T('1. Elige qué quieres mover:', '1. Pick what to move:'))
    if im.Selectable1(T('NOMBRES (piloto y copiloto) · Puerta', 'NAMES (driver and co-driver) · Door') .. '##names', sel == 'names') then sel = 'names' end
    if im.Selectable1(T('ESCUDO DEL RALLY · Puerta', 'RALLY SHIELD · Door') .. '##panel', sel == 'panel') then sel = 'panel' end
    if im.BeginListBox and im.BeginListBox('##list', im.ImVec2(-1, 150)) then
      for i, st in ipairs(list) do
        if im.Selectable1(string.format('%s  ·  %s##%d', logoLabel(st.logo or '?'), zoneName(st.zone), i), sel == i) then sel = i end
      end
      im.EndListBox()
    else
      for i, st in ipairs(list) do
        if im.Selectable1(string.format('%s  ·  %s##%d', logoLabel(st.logo or '?'), zoneName(st.zone), i), sel == i) then sel = i end
      end
    end
    if bigButton(T('+ Añadir', '+ Add'), 110) then
      local st = { logo = 'gripall', zone = 'side' }
      for k, v in pairs(DEFAULTS.side) do st[k] = v end
      list[#list + 1] = st
      sel = #list
      changed()
    end
    im.SameLine()
    if bigButton(T('Quitar', 'Remove'), 110) and type(sel) == 'number' and list[sel] then
      table.remove(list, sel)
      sel = math.max(1, math.min(sel, #list))
      changed()
    end
    im.SameLine()
    if bigButton(T('Poner encima', 'Bring to front'), 120) and type(sel) == 'number' and list[sel] and sel < #list then
      local st = table.remove(list, sel)
      list[#list + 1] = st
      sel = #list
      changed()
    end
    im.TextDisabled(T('Las de abajo en la lista tapan a las de arriba.', 'Stickers lower in the list cover the ones above.'))
    im.Separator()

    local st = type(sel) == 'number' and list[sel] or nil
    if sel == 'names' or sel == 'panel' then
      im.Text(sel == 'names' and T('Nombres en la puerta delantera (los dos lados)', 'Names on the front door (both sides)')
        or T('Escudo del rally en la puerta delantera (los dos lados)', 'Rally shield on the front door (both sides)'))
      im.Separator()
      im.Text(T('3. Muévelo y cambia su tamaño:', '3. Move it and change its size:'))
      local l, r, u, d = T('<  Al morro', '<  To front'), T('A la cola  >', 'To rear  >'), T('^  Arriba', '^  Up'), T('v  Abajo', 'v  Down')
      im.Dummy(im.ImVec2(118, 1)) im.SameLine()
      if bigButton(u) then move(0, -1) end
      if bigButton(l) then move(-1, 0) end
      im.SameLine()
      if bigButton(d) then move(0, 1) end
      im.SameLine()
      if bigButton(r) then move(1, 0) end
      if bigButton(T('- Más pequeño', '- Smaller'), 170) then resize(-1) end
      im.SameLine()
      if bigButton(T('+ Más grande', '+ Bigger'), 170) then resize(1) end
      im.Checkbox(T('Pasos finos', 'Fine steps') .. '##fine', fine)
      im.SameLine()
      if im.Button(T('Al centro de la zona', 'Centre in zone') .. '##ctr') then
        for k, v in pairs(DEFAULTS[st.zone or 'side']) do if k ~= 'w' then st[k] = v end end
        changed()
      end
      im.TextDisabled(T('La elegida sale con un marco rosa (solo mientras editas).', 'The selected one has a pink frame (only while editing).'))
    elseif st then
      -- 2. logo y zona
      im.Text(T('2. Qué logo y dónde:', '2. Which logo and where:'))
      if im.BeginCombo(T('Logo', 'Logo') .. '##logo', logoLabel(st.logo or '?')) then
        for _, n in ipairs(logos) do
          if im.Selectable1(logoLabel(n) .. '##' .. n, st.logo == n) then st.logo = n changed() end
        end
        im.EndCombo()
      end
      if im.BeginCombo(T('Zona', 'Zone') .. '##zone', zoneName(st.zone)) then
        for _, z in ipairs(ZONES) do
          if im.Selectable1(zoneName(z) .. '##' .. z, (st.zone or 'side') == z) and st.zone ~= z then
            local logo, edge = st.logo, st.edge
            for k in pairs(st) do st[k] = nil end
            st.logo, st.edge, st.zone = logo, edge, z
            for k, v in pairs(DEFAULTS[z]) do st[k] = v end
            -- aparece en el centro de la zona y encima de las demás, para que se vea
            if sel < #list then table.remove(list, sel) list[#list + 1] = st sel = #list end
            changed()
          end
        end
        im.EndCombo()
      end
      local edge = im.BoolPtr(st.edge ~= nil)
      if im.Checkbox(T('Borde blanco (para que se vea mejor)', 'White border (stands out more)') .. '##edge', edge) then
        st.edge = edge[0] and '#FFFFFF' or nil
        changed()
      end
      im.Separator()

      -- 3. mover y tamaño
      im.Text(T('3. Muévela y cambia su tamaño:', '3. Move it and change its size:'))
      local l, r, u, d = dirLabels(st)
      im.Dummy(im.ImVec2(118, 1)) im.SameLine()
      if bigButton(u) then move(0, -1) end
      if bigButton(l) then move(-1, 0) end
      im.SameLine()
      if bigButton(d) then move(0, 1) end
      im.SameLine()
      if bigButton(r) then move(1, 0) end
      if bigButton(T('- Más pequeña', '- Smaller'), 170) then resize(-1) end
      im.SameLine()
      if bigButton(T('+ Más grande', '+ Bigger'), 170) then resize(1) end
      im.Checkbox(T('Pasos finos', 'Fine steps') .. '##fine', fine)
      im.SameLine()
      if im.Button(T('Al centro de la zona', 'Centre in zone') .. '##ctr') then
        for k, v in pairs(DEFAULTS[st.zone or 'side']) do if k ~= 'w' then st[k] = v end end
        changed()
      end
      im.TextDisabled(T('La elegida sale con un marco rosa (solo mientras editas).', 'The selected one has a pink frame (only while editing).'))
    else
      im.TextWrapped(T('No hay pegatinas. Pulsa «Añadir».', 'No stickers. Press "Add".'))
    end
    im.Separator()

    -- 4. guardar
    im.Text(T('4. Cuando te guste:', '4. When you like it:'))
    if bigButton(saved and T('Guardado', 'Saved') or T('Guardar', 'Save'), 170) then save() end
    im.SameLine()
    if bigButton(T('Deshacer cambios', 'Undo changes'), 170) then load() changed() end
    if bigButton(T('Volver a las del mod', 'Back to the mod ones'), 346) then
      FS:removeFile(USER_FILE)
      load()
      changed()
      saved = true
      notify(T('Pegatinas del mod restauradas', 'Mod stickers restored'))
    end
    if msg then im.TextColored(im.ImVec4(0.4, 1, 0.4, 1), msg) end
    if not saved then im.TextColored(im.ImVec4(1, 0.75, 0.3, 1), T('Hay cambios sin guardar', 'Unsaved changes')) end
  end
  im.End()
end

function M.open()
  scanLogos()
  load()
  open = im.BoolPtr(true)
  fine = fine or im.BoolPtr(false)
  msg = nil
end

function M.onUpdate(dtReal)
  if not open then return end
  if not open[0] then
    -- cerrar: si no se guardó, el coche vuelve a las pegatinas guardadas
    open = nil
    pcall(function() livery().apply(nil) end)   -- lo guardado, a resolución completa
    return
  end
  local ok, err = pcall(draw)
  if not ok then log('E', TAG, tostring(err)) open = nil return end
  if dirty then
    wait = wait - (dtReal or 0.016)
    if wait <= 0 then dirty = false preview() end
  end
  if msg then
    msgT = msgT - (dtReal or 0.016)
    if msgT <= 0 then msg = nil end
  end
end

return M
