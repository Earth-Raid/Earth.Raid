-- Vigilante de rendimiento (14-dic, el usuario: «evita que puedan pasar este tipo de cosas, no podemos permitirnos estos
-- fallos de optimización»). Un barrido del bosque costaba 36–68 ms cada 2–3 s (un tirón de 100–230 ms cada 2,3 s en marcha)
-- y nadie lo vio hasta que el usuario lo notó conduciendo. Aquí se cronometra cada función pública de los módulos del mod
-- mientras hay tramo; la que pasa de BUDGET_MS en una llamada sale en el registro con su nombre, y al acabar el tramo sale
-- el resumen. `dbg.perf()` / `perf.report()` da la tabla en cualquier momento. La auditoría de pistas lo mira en cada pasada.
-- MARK:perf-watch
local M = {}
local TAG = 'earthRaid.perf'

M.ENABLED = true
M.BUDGET_MS = 12          -- una llamada por encima de esto, en marcha, es un fallo de rendimiento
M.LOG_GAP_S = 8           -- como mucho un aviso por función cada esto
M.SKIP = { perf = true, main = true, geo = true, startclock = true, loader = true, vhud = true, dbg = true, audit = true, settings = true,
  catalog = true, importer = true, report = true, stickerEditor = true, livery = true }
-- (cargas que se hacen con el coche parado: no cuentan)
M.SKIP_FN = { ['main.uiPlay'] = true, ['main.onExtensionLoaded'] = true, ['stage.start'] = true, ['stage.mount'] = true }

local stats = {}            -- [nombre] = { t, c, mx, over }
local wrapped = setmetatable({}, { __mode = 'k' })
local reg = {}               -- { mod, k, orig, w, e }: para soltar las funciones pequeñas que se llaman miles de veces
local serial = 0            -- sube con cada aviso: la función de fuera no repite el aviso de la de dentro
local active = false        -- hay tramo (se mira cada medio segundo, no en cada llamada)
local moving = false

local function finish(name, e, t, s0, ...)
  local ms = t:stop()
  e.t, e.c = e.t + ms, e.c + 1
  if ms > e.mx then e.mx = ms end
  if ms > M.BUDGET_MS and active then
    e.over = e.over + 1
    if serial == s0 then
      serial = serial + 1
      local now = os.clock()
      if moving and now - (e.last or -1e9) > M.LOG_GAP_S then
        e.last = now
        log('W', TAG, ('slow: %s took %.0f ms (budget %d ms; %d times so far, worst %.0f ms)'):format(name, ms, M.BUDGET_MS, e.over, e.mx))
      end
    end
  end
  return ...
end

function M.install()
  if not M.ENABLED then return 0 end
  local n = 0
  for path, mod in pairs(package.loaded) do
    local m = type(path) == 'string' and path:match('^earthRaid/([%w_]+)$')
    if m and type(mod) == 'table' and not M.SKIP[m] then
      for k, f in pairs(mod) do
        local name = m .. '.' .. tostring(k)
        if type(f) == 'function' and not wrapped[f] and not M.SKIP_FN[name] then
          local e = stats[name] or { t = 0, c = 0, mx = 0, over = 0 }
          stats[name] = e
          local w = function(...) return finish(name, e, hptimer(), serial, f(...)) end
          wrapped[w] = true
          mod[k] = w
          reg[#reg + 1] = { mod = mod, k = k, orig = f, w = w, e = e }
          n = n + 1
        end
      end
    end
  end
  return n
end

local acc, accI = 0, 0
function M.update(dt)
  if not M.ENABLED then return end
  acc, accI = acc + (dt or 0), accI + (dt or 0)
  if acc >= 0.5 then
    acc = 0
    local st = package.loaded['earthRaid/stage']
    local S = st and st.state and st.state()
    local ph = S and S.phase
    local was = active
    active = (ph == 'running' or ph == 'tc' or ph == 'approach' or ph == 'link' or ph == 'countdown') and true or false
    local v = be and be:getPlayerVehicle(0)
    moving = v and v:getVelocity():length() > 3 or false
    if was and not active then M.summary() end
  end
  if accI >= 10 then
    accI = 0
    -- las que se llaman muchísimo y nunca tardan (geo, alturas...) se sueltan: cronometrarlas costaría más que ellas
    for i = #reg, 1, -1 do
      local r = reg[i]
      if r.e.c > 5000 and r.e.mx < 2 then
        if r.mod[r.k] == r.w then r.mod[r.k] = r.orig end
        wrapped[r.orig] = true
        table.remove(reg, i)
      end
    end
    M.install()
  end
end

-- las n peores, por veces fuera de presupuesto y luego por la peor llamada
function M.report(n)
  local t = {}
  for name, e in pairs(stats) do if e.c > 0 then t[#t + 1] = { name = name, over = e.over, mx = e.mx, total = e.t, calls = e.c } end end
  table.sort(t, function(a, b) if a.over ~= b.over then return a.over > b.over end return a.mx > b.mx end)
  local out = {}
  for i = 1, math.min(n or 12, #t) do out[i] = t[i] end
  return out
end

function M.text(n)
  local o = {}
  for _, r in ipairs(M.report(n)) do
    o[#o + 1] = ('%-30s over %d  worst %.0f ms  total %.0f ms  calls %d'):format(r.name, r.over, r.mx, r.total, r.calls)
  end
  return table.concat(o, '\n')
end

function M.summary()
  local bad = {}
  for _, r in ipairs(M.report(40)) do if r.over > 0 then bad[#bad + 1] = ('%s ×%d (worst %.0f ms)'):format(r.name, r.over, r.mx) end end
  if #bad > 0 then log('W', TAG, 'stage over: functions over ' .. M.BUDGET_MS .. ' ms: ' .. table.concat(bad, ', '))
  else log('I', TAG, 'stage over: no mod function over ' .. M.BUDGET_MS .. ' ms') end
end

function M.reset() for _, e in pairs(stats) do e.t, e.c, e.mx, e.over = 0, 0, 0, 0 end end

return M
