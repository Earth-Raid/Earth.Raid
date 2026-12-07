// Earth.Raid Online: el servidor (Cloudflare Worker + D1). Ver claude/plan-earth-raid-online.md (Proyecto).
// F1: /v1/health. F2: índice de rallies (cercanos, buscador, facetas) y paquetes para instalar en el juego.
// F3: clasificaciones (pilotos con apodo y clave, pasadas validadas con su traza, tablas Stock/Open).
//
// Fuentes: solo se sirven las de env.SOURCES (por defecto "earthraid", los paquetes propios del mod). rally-maps
// ('rallymaps') queda fuera hasta tener su permiso: aunque se suban datos suyos, no salen.
const VERSION = "0.7.0"

const ID_RE = /^[a-z0-9][a-z0-9._-]{0,79}$/
const MAX_BODY = 8 * 1024 * 1024
const MAX_EVENT = 1900 * 1024          // D1: 2 MB por valor
const MAX_LOGO_B64 = 700 * 1024
const NEAR_DEFAULT_KM = 150, NEAR_MAX_KM = 1000
const PAGE_DEFAULT = 50, PAGE_MAX = 200

const json = (body, status = 200, cache = 0) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": cache ? `public, max-age=${cache}` : "no-store",
    },
  })
const fail = (status, error) => json({ ok: false, error }, status)

const sources = (env) => String(env.SOURCES || "earthraid").split(",").map((s) => s.trim()).filter(Boolean)
const inList = (n) => Array(n).fill("?").join(",")
const num = (v, d) => { if (v === null || v === undefined || v === "") return d; const n = Number(v); return Number.isFinite(n) ? n : d }
const clamp = (v, a, b) => Math.min(b, Math.max(a, v))

function haversineKm(la1, lo1, la2, lo2) {
  const r = Math.PI / 180
  const h = Math.sin((la2 - la1) * r / 2) ** 2 + Math.cos(la1 * r) * Math.cos(la2 * r) * Math.sin((lo2 - lo1) * r / 2) ** 2
  return 2 * 6371.0088 * Math.asin(Math.min(1, Math.sqrt(h)))
}

// lo que ve el mod de cada rally: la ficha del paquete + de dónde sale + si se puede instalar
function summary(row, extra) {
  let entry = {}
  try { entry = JSON.parse(row.entry) } catch {}
  return { ...entry, id: row.id, source: row.source, hasPackage: !!row.has_package, ...extra }
}

async function near(env, q) {
  const lat = num(q.get("lat"), NaN), lon = num(q.get("lon"), NaN)
  if (!(Math.abs(lat) <= 90 && Math.abs(lon) <= 180)) return fail(400, "lat/lon")
  const km = clamp(num(q.get("km"), NEAR_DEFAULT_KM), 1, NEAR_MAX_KM)
  const limit = clamp(Math.floor(num(q.get("limit"), 30)), 1, PAGE_MAX)
  const src = sources(env)
  // caja aproximada (con margen para el radio del propio rally) y distancia exacta después
  const pad = km + 100
  const dLat = pad / 111.2, dLon = pad / (111.2 * Math.max(0.05, Math.cos(lat * Math.PI / 180)))
  const { results } = await env.DB.prepare(
    `SELECT * FROM rallies WHERE source IN (${inList(src.length)}) AND lat BETWEEN ? AND ? AND lon BETWEEN ? AND ?`
  ).bind(...src, lat - dLat, lat + dLat, lon - dLon, lon + dLon).all()
  const out = []
  for (const row of results) {
    const d = haversineKm(lat, lon, row.lat, row.lon)
    const edge = Math.max(0, d - (row.radius_km || 0))   // distancia a la zona del rally, no a su centro
    if (edge <= km) out.push(summary(row, { distanceKm: Math.round(d * 10) / 10, edgeKm: Math.round(edge * 10) / 10 }))
  }
  out.sort((a, b) => a.edgeKm - b.edgeKm || a.distanceKm - b.distanceKm)
  return json({ ok: true, count: out.length, rallies: out.slice(0, limit) }, 200, 300)
}

async function search(env, q) {
  const src = sources(env)
  const where = [`source IN (${inList(src.length)})`], args = [...src]
  const text = (q.get("q") || "").trim().slice(0, 64)
  if (text) { where.push("name LIKE ? ESCAPE '\\'"); args.push("%" + text.replace(/[\\%_]/g, "\\$&") + "%") }
  for (const k of ["country", "surface", "type"]) {
    const v = (q.get(k) || "").trim().toLowerCase()
    if (v) { where.push(`${k} = ?`); args.push(v) }
  }
  const year = Math.floor(num(q.get("year"), 0))
  if (year) { where.push("year = ?"); args.push(year) }
  if (q.get("playable") === "1") where.push("has_package = 1")
  const limit = clamp(Math.floor(num(q.get("limit"), PAGE_DEFAULT)), 1, PAGE_MAX)
  const offset = clamp(Math.floor(num(q.get("offset"), 0)), 0, 100000)
  const w = where.join(" AND ")
  const [{ results }, total] = await Promise.all([
    env.DB.prepare(`SELECT * FROM rallies WHERE ${w} ORDER BY year DESC, name LIMIT ? OFFSET ?`)
      .bind(...args, limit, offset).all(),
    env.DB.prepare(`SELECT COUNT(*) AS n FROM rallies WHERE ${w}`).bind(...args).first("n"),
  ])
  return json({ ok: true, total, offset, rallies: results.map((r) => summary(r)) }, 200, 300)
}

async function facets(env) {
  const src = sources(env)
  const f = {}
  for (const col of ["country", "year", "surface", "type"]) {
    const { results } = await env.DB.prepare(
      `SELECT ${col} AS v, COUNT(*) AS n FROM rallies WHERE source IN (${inList(src.length)}) AND ${col} IS NOT NULL
       GROUP BY ${col} ORDER BY ${col === "year" ? "v DESC" : "n DESC"}`
    ).bind(...src).all()
    f[col] = results.map((r) => [r.v, r.n])
  }
  return json({ ok: true, facets: f }, 200, 600)
}

async function getRally(env, id, withPackage) {
  if (!ID_RE.test(id)) return fail(400, "id")
  const src = sources(env)
  const row = await env.DB.prepare(`SELECT * FROM rallies WHERE id = ? AND source IN (${inList(src.length)})`)
    .bind(id, ...src).first()
  if (!row) return fail(404, "not found")
  if (!withPackage) return json({ ok: true, rally: summary(row) }, 200, 300)
  const pkg = await env.DB.prepare("SELECT * FROM packages WHERE id = ?").bind(id).first()
  if (!pkg) return fail(404, "no package")
  let event
  try { event = JSON.parse(pkg.event) } catch { return fail(500, "bad package") }
  return json({
    ok: true, rally: summary(row), updated: pkg.updated, event,
    logo: pkg.logo_b64 ? { name: pkg.logo_name, b64: pkg.logo_b64 } : null,
  }, 200, 3600)
}

// ---- administración (subida desde online/tools/upload_packs.py) -------------------------------------------------------

function authorized(req, env) {
  const want = env.ADMIN_TOKEN || ""
  const got = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "")
  if (want.length < 24 || got.length !== want.length) return false
  let diff = 0
  for (let i = 0; i < want.length; i++) diff |= want.charCodeAt(i) ^ got.charCodeAt(i)
  return diff === 0
}

function checkItem(it) {
  if (!it || !ID_RE.test(it.id || "")) return "id"
  if (!["earthraid", "rallymaps"].includes(it.source)) return "source"
  const e = it.entry
  if (!e || typeof e !== "object" || typeof e.name !== "string" || !e.name) return "entry.name"
  const c = e.centre
  if (!Array.isArray(c) || !(Math.abs(c[0]) <= 90) || !(Math.abs(c[1]) <= 180)) return "entry.centre"
  if (it.event !== undefined && (typeof it.event !== "object" || it.event === null || it.event.id !== it.id)) return "event.id"
  if (it.logo && (typeof it.logo.b64 !== "string" || it.logo.b64.length > MAX_LOGO_B64
      || !/^logo[\w.-]*\.(png|jpe?g)$/i.test(it.logo.name || ""))) return "logo"
  return null
}

async function adminUpsert(req, env) {
  if (Number(req.headers.get("content-length") || 0) > MAX_BODY) return fail(413, "too big")
  let body
  try { body = await req.json() } catch { return fail(400, "json") }
  const items = Array.isArray(body && body.rallies) ? body.rallies : null
  if (!items || items.length === 0 || items.length > 100) return fail(400, "rallies: 1..100")
  const now = Math.floor(Date.now() / 1000)
  const stmts = [], done = []
  for (const it of items) {
    const bad = checkItem(it)
    if (bad) return fail(400, `${it && it.id}: ${bad}`)
    const e = it.entry
    const year = Number(String(e.dates || "").slice(0, 4)) || Math.floor(num(e.year, 0)) || null
    const eventText = it.event !== undefined ? JSON.stringify(it.event) : null
    if (eventText && eventText.length > MAX_EVENT) return fail(413, `${it.id}: event too big`)
    const hasPkgSql = eventText ? "1" : "(SELECT COUNT(*) FROM packages WHERE id = ?1)"
    stmts.push(env.DB.prepare(
      `INSERT INTO rallies (id, source, name, country, year, surface, type, lat, lon, radius_km, stage_count, stage_km,
         entry, has_package, updated)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ${hasPkgSql}, ?14)
       ON CONFLICT (id) DO UPDATE SET source = ?2, name = ?3, country = ?4, year = ?5, surface = ?6, type = ?7,
         lat = ?8, lon = ?9, radius_km = ?10, stage_count = ?11, stage_km = ?12, entry = ?13,
         has_package = ${hasPkgSql}, updated = ?14`
    ).bind(it.id, it.source, e.name.slice(0, 160), (e.country || "").toLowerCase() || null, year,
      (e.surface || "").toLowerCase() || null, (e.type || "").toLowerCase() || null, e.centre[0], e.centre[1],
      num(e.radiusKm, null), num(e.stageCount, null), num(e.stageKm, null), JSON.stringify(e), now))
    if (eventText) {
      // (F3) los tramos, para validar las pasadas sin leer el paquete
      stmts.push(env.DB.prepare("DELETE FROM stages WHERE event_id = ?").bind(it.id))
      for (const st of Array.isArray(it.event.stages) ? it.event.stages : []) {
        const a = st && st.start, b = st && st.finish
        if (!st || typeof st.id !== "string" || !Array.isArray(a) || !Array.isArray(b) || !(Number(st.lengthM) > 0)) continue
        stmts.push(env.DB.prepare(
          "INSERT OR REPLACE INTO stages (event_id, stage_id, start_lat, start_lon, finish_lat, finish_lon, length_m) VALUES (?, ?, ?, ?, ?, ?, ?)"
        ).bind(it.id, st.id.slice(0, 40), +a[0], +a[1], +b[0], +b[1], +st.lengthM))
      }
      stmts.push(env.DB.prepare(
        `INSERT INTO packages (id, event, logo_name, logo_b64, bytes, updated) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
         ON CONFLICT (id) DO UPDATE SET event = ?2, logo_name = ?3, logo_b64 = ?4, bytes = ?5, updated = ?6`
      ).bind(it.id, eventText, it.logo ? it.logo.name : null, it.logo ? it.logo.b64 : null,
        eventText.length + (it.logo ? it.logo.b64.length : 0), now))
    }
    done.push(it.id)
  }
  await env.DB.batch(stmts)
  return json({ ok: true, upserted: done })
}

// lo que hay en la base por fuente (también las apagadas, p. ej. rallymaps) y un listado para revisarlas
async function adminStats(env) {
  const { results } = await env.DB.prepare(
    "SELECT source, COUNT(*) AS n, SUM(has_package) AS packages, MAX(updated) AS updated FROM rallies GROUP BY source"
  ).all()
  return json({ ok: true, served: sources(env), sources: results })
}

async function adminList(env, q) {
  const where = [], args = []
  const src = (q.get("source") || "").trim()
  if (src) { where.push("source = ?"); args.push(src) }
  const text = (q.get("q") || "").trim().slice(0, 64)
  if (text) { where.push("name LIKE ? ESCAPE '\\'"); args.push("%" + text.replace(/[\\%_]/g, "\\$&") + "%") }
  const limit = clamp(Math.floor(num(q.get("limit"), PAGE_DEFAULT)), 1, PAGE_MAX)
  const offset = clamp(Math.floor(num(q.get("offset"), 0)), 0, 1000000)
  const { results } = await env.DB.prepare(
    `SELECT * FROM rallies ${where.length ? "WHERE " + where.join(" AND ") : ""} ORDER BY updated DESC LIMIT ? OFFSET ?`
  ).bind(...args, limit, offset).all()
  return json({ ok: true, rallies: results.map((r) => summary(r)) })
}

async function adminDelete(env, id) {
  if (!ID_RE.test(id)) return fail(400, "id")
  await env.DB.batch([
    env.DB.prepare("DELETE FROM rallies WHERE id = ?").bind(id),
    env.DB.prepare("DELETE FROM packages WHERE id = ?").bind(id),
  ])
  return json({ ok: true, deleted: id })
}

// ---- F3: clasificaciones --------------------------------------------------------------------------------------------
const NICK_RE = /^[\p{L}\p{N} _.\-]{3,20}$/u
const STAGE_RE = /^[A-Za-z0-9][A-Za-z0-9._-]{0,39}(@\d{1,2}L)?$/
// (0.5.0) sesión de un evento online (BeamMP u organizado): las pasadas de la sesión, además de la tabla general
const SESSION_RE = /^[a-z0-9][a-z0-9._-]{2,63}$/
const CHECK = { maxAvgMs: 60, maxStepMs: 90, maxStepM: 400, endM: 600, minCover: 0.6, maxCover: 2.0, maxTrace: 3000 }
// (0.4.0, 5-dic) Validación automática, sin revisión manual: 'ok' (a la tabla), 'provisional' (en la tabla marcada, sin
// puesto, hasta que algo la respalde) y 'rejected' (imposible: no se publica). Una provisional se confirma sola si el mismo
// piloto repite un tiempo parecido (CONFIRM.self) o si otro piloto confirmado anda cerca (CONFIRM.others).
// Provisional por ahora: un tiempo mucho mejor que el récord confirmado cuando ya hay pilotos (OUTLIER).
const OUTLIER = { minPlayers: 3, faster: 0.15 }
const CONFIRM = { self: 0.03, others: 0.05 }

async function sha256(text) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text))
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("")
}
const randomHex = (n) => [...crypto.getRandomValues(new Uint8Array(n))].map((b) => b.toString(16).padStart(2, "0")).join("")
async function body(req, max = 1024 * 1024) {
  if (Number(req.headers.get("content-length") || 0) > max) return null
  try { const b = await req.json(); return b && typeof b === "object" ? b : null } catch { return null }
}
// (0.6.0, 6-dic) país (ISO de 2 letras, minúsculas) y dorsal (1..9999, único) del piloto
const cleanCountry = (c) => (typeof c === "string" && /^[a-z]{2}$/.test(c.toLowerCase()) ? c.toLowerCase() : null)
const cleanNumber = (n) => { const v = Number(n); return Number.isInteger(v) && v >= 1 && v <= 9999 ? v : null }
// el dorsal libre más bajo (1, 2, 3...): huecos de pilotos borrados incluidos
async function freeNumber(env) {
  const r = await env.DB.prepare(
    `SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM players WHERE number = 1) THEN 1
            ELSE (SELECT MIN(p.number + 1) FROM players p WHERE p.number IS NOT NULL
                   AND NOT EXISTS (SELECT 1 FROM players q WHERE q.number = p.number + 1)) END AS n`).first()
  return (r && r.n) || 1
}
// número pedido: libre (o ya suyo) -> ese; ocupado -> null; sin pedir -> el que tenga o uno libre
async function pickNumber(env, want, mine, me) {
  if (want != null) {
    if (want === mine) return want
    const t = await env.DB.prepare("SELECT id FROM players WHERE number = ?").bind(want).first()
    return t && t.id !== me ? null : want
  }
  return mine || await freeNumber(env)
}

function cleanNick(n) { return typeof n === "string" ? n.trim().replace(/\s+/g, " ") : "" }

async function player(env, b) {
  if (!b || typeof b.playerId !== "string" || typeof b.key !== "string" || b.key.length < 32) return null
  const p = await env.DB.prepare("SELECT * FROM players WHERE id = ?").bind(b.playerId).first()
  if (!p || p.banned) return null
  return p.key_hash === await sha256(b.key) ? p : null
}

async function register(req, env) {
  const b = await body(req, 4096)
  const nick = cleanNick(b && b.nick)
  if (!NICK_RE.test(nick)) return fail(400, "nick")
  const taken = await env.DB.prepare("SELECT 1 FROM players WHERE nick_lower = ?").bind(nick.toLowerCase()).first()
  if (taken) return fail(409, "nick taken")
  const id = "p_" + randomHex(8), key = randomHex(32)
  const country = cleanCountry(b.country)
  const number = await pickNumber(env, cleanNumber(b.number), null, id)
  if (number == null) return fail(409, "number taken")
  try {
    await env.DB.prepare("INSERT INTO players (id, nick, nick_lower, key_hash, created, country, number) VALUES (?, ?, ?, ?, ?, ?, ?)")
      .bind(id, nick, nick.toLowerCase(), await sha256(key), Math.floor(Date.now() / 1000), country, number).run()
  } catch (e) {
    if (String(e).includes("number")) return fail(409, "number taken")   // otro lo cogió a la vez
    throw e
  }
  return json({ ok: true, playerId: id, key, nick, country, number })
}

async function setNick(req, env) {
  const b = await body(req, 4096)
  const p = await player(env, b)
  if (!p) return fail(401, "unauthorized")
  const nick = cleanNick(b.nick)
  if (!NICK_RE.test(nick)) return fail(400, "nick")
  const other = await env.DB.prepare("SELECT id FROM players WHERE nick_lower = ?").bind(nick.toLowerCase()).first()
  if (other && other.id !== p.id) return fail(409, "nick taken")
  // (0.6.0) país y dorsal: los que mande; si no manda país se queda el que tenía; sin dorsal, uno libre
  const country = b.country === undefined ? p.country : cleanCountry(b.country)
  const number = await pickNumber(env, cleanNumber(b.number), p.number, p.id)
  if (number == null) return fail(409, "number taken")
  try {
    await env.DB.prepare("UPDATE players SET nick = ?, nick_lower = ?, country = ?, number = ? WHERE id = ?")
      .bind(nick, nick.toLowerCase(), country, number, p.id).run()
  } catch (e) {
    if (String(e).includes("number")) return fail(409, "number taken")
    throw e
  }
  return json({ ok: true, nick, country, number })
}

// borrar al piloto y todas sus pasadas (lo pide el propio jugador desde el juego)
async function deletePlayer(req, env) {
  const p = await player(env, await body(req, 4096))
  if (!p) return fail(401, "unauthorized")
  await env.DB.batch([env.DB.prepare("DELETE FROM runs WHERE player_id = ?").bind(p.id),
    env.DB.prepare("DELETE FROM players WHERE id = ?").bind(p.id)])
  return json({ ok: true, deleted: p.id })
}

// comprobaciones de una pasada: devuelve la lista de motivos (vacía = ok)
function checkRun(r, st) {
  const why = []
  const laps = Number((r.stageId.match(/@(\d+)L$/) || [])[1] || 1)
  const reverse = /R(@\d+L)?$/.test(r.stageId) && !st.exact
  const start = reverse ? [st.finish_lat, st.finish_lon] : [st.start_lat, st.start_lon]
  const finish = reverse ? [st.start_lat, st.start_lon] : [st.finish_lat, st.finish_lon]
  const len = st.length_m * laps
  if (Math.abs(r.time + r.penalty - r.total) > 0.05) why.push("total")
  if (len / r.time > CHECK.maxAvgMs) why.push("avg speed")
  if (r.split != null && !(r.split > 0 && r.split < r.time)) why.push("split")
  const t = r.trace
  if (!Array.isArray(t) || t.length < 2) { why.push("no trace"); return why }
  const m = (a, b) => haversineKm(a[0], a[1], b[0], b[1]) * 1000
  if (m(t[0], start) > CHECK.endM) why.push("trace start")
  if (laps === 1 && m(t[t.length - 1], finish) > CHECK.endM) why.push("trace finish")
  let dist = 0
  for (let i = 1; i < t.length; i++) {
    const d = m(t[i - 1], t[i]), dt = t[i][2] - t[i - 1][2]
    dist += d
    if (!(dt >= 0)) { why.push("trace time"); break }
    if (d > CHECK.maxStepM) { why.push("trace jump"); break }
    if (dt > 0 && d / dt > CHECK.maxStepMs) { why.push("trace speed"); break }
  }
  if (dist < len * CHECK.minCover || dist > len * CHECK.maxCover) why.push("trace length")
  const span = t[t.length - 1][2] - t[0][2]
  if (Math.abs(span - r.time) > Math.max(5, r.time * 0.05)) why.push("trace duration")
  return why
}

async function submitRun(req, env) {
  const b = await body(req, 512 * 1024)
  const p = await player(env, b)
  if (!p) return fail(401, "unauthorized")
  const r = b.run || {}
  const num = (v) => (typeof v === "number" && Number.isFinite(v) ? v : NaN)
  const run = { eventId: String(r.eventId || ""), stageId: String(r.stageId || ""), cls: r.class === "stock" ? "stock" : "open",
    time: num(r.time), penalty: num(r.penalty ?? 0), total: num(r.total), split: r.split == null ? null : num(r.split),
    trace: Array.isArray(r.trace) ? r.trace.slice(0, CHECK.maxTrace) : null,
    session: r.session == null || r.session === "" ? null : String(r.session) }
  if (run.session !== null && !SESSION_RE.test(run.session)) return fail(400, "session")
  if (!ID_RE.test(run.eventId) || !STAGE_RE.test(run.stageId)) return fail(400, "ids")
  if (!(run.time > 5 && run.time < 6 * 3600) || !(run.penalty >= 0 && run.penalty < 3600) || !(run.total > 0)) return fail(400, "times")
  if (run.trace && !run.trace.every((x) => Array.isArray(x) && x.length >= 3 && x.every((v) => typeof v === "number" && Number.isFinite(v))))
    return fail(400, "trace")
  const base = run.stageId.replace(/@\d+L$/, "")
  let st = await env.DB.prepare("SELECT * FROM stages WHERE event_id = ? AND stage_id = ?").bind(run.eventId, base).first()
  if (st) st.exact = true
  else if (base.endsWith("R")) st = await env.DB.prepare("SELECT * FROM stages WHERE event_id = ? AND stage_id = ?").bind(run.eventId, base.slice(0, -1)).first()
  if (!st) return fail(404, "unknown stage")
  const reasons = checkRun(run, st)
  let status = reasons.length ? "rejected" : "ok"
  if (status === "ok") {
    // ¿mucho mejor que el récord confirmado, con pilotos suficientes? provisional hasta que algo lo respalde
    const rec = await env.DB.prepare(
      `SELECT MIN(total) AS best, COUNT(DISTINCT player_id) AS n FROM runs WHERE event_id = ? AND stage_id = ? AND class = ?
         AND status = 'ok' AND player_id != ?`
    ).bind(run.eventId, run.stageId, run.cls, p.id).first()
    if (rec && rec.n >= OUTLIER.minPlayers && rec.best && run.total < rec.best * (1 - OUTLIER.faster)) {
      status = "provisional"; reasons.push("outlier")
    }
  }
  const res = await env.DB.prepare(
    `INSERT INTO runs (player_id, event_id, stage_id, class, vehicle, config, time, penalty, total, split, hardcore, mod_version,
       status, reasons, trace, created, session) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
  ).bind(p.id, run.eventId, run.stageId, run.cls, String(r.vehicle || "").slice(0, 80), String(r.config || "").slice(0, 120),
    run.time, run.penalty, run.total, run.split, r.hardcore ? 1 : 0, String(r.modVersion || "").slice(0, 20), status,
    reasons.join(",") || null, run.trace ? JSON.stringify(run.trace) : null, Math.floor(Date.now() / 1000), run.session).run()
  // con un tiempo nuevo, las provisionales de ese tramo pueden quedar respaldadas
  await confirmProvisional(env, run.eventId, run.stageId, run.cls)
  if (status === "provisional") {
    const now = await env.DB.prepare("SELECT status FROM runs WHERE id = ?").bind(res.meta && res.meta.last_row_id).first("status")
    if (now) status = now
  }
  let rank = null
  if (status === "ok") {
    rank = 1 + (await env.DB.prepare(
      `SELECT COUNT(*) AS n FROM (SELECT player_id, MIN(total) AS best FROM runs WHERE event_id = ? AND stage_id = ? AND class = ?
         AND status = 'ok' GROUP BY player_id) WHERE best < ? AND player_id != ?`
    ).bind(run.eventId, run.stageId, run.cls, run.total, p.id).first("n"))
  }
  return json({ ok: true, runId: res.meta && res.meta.last_row_id, status, reasons, rank })
}

// las provisionales de un tramo y clase que ya tienen respaldo pasan a 'ok'
async function confirmProvisional(env, ev, stage, cls) {
  const { results: prov } = await env.DB.prepare(
    "SELECT id, player_id, total FROM runs WHERE event_id = ? AND stage_id = ? AND class = ? AND status = 'provisional'"
  ).bind(ev, stage, cls).all()
  for (const r of prov || []) {
    const self = await env.DB.prepare(
      `SELECT COUNT(*) AS n FROM runs WHERE player_id = ? AND event_id = ? AND stage_id = ? AND class = ? AND id != ?
         AND status IN ('ok', 'provisional') AND ABS(total - ?) <= ? * ?`
    ).bind(r.player_id, ev, stage, cls, r.id, r.total, r.total, CONFIRM.self).first("n")
    const others = await env.DB.prepare(
      `SELECT COUNT(*) AS n FROM runs WHERE player_id != ? AND event_id = ? AND stage_id = ? AND class = ? AND status = 'ok'
         AND total <= ? * (1 + ?)`
    ).bind(r.player_id, ev, stage, cls, r.total, CONFIRM.others).first("n")
    if (self > 0 || others > 0) await env.DB.prepare("UPDATE runs SET status = 'ok' WHERE id = ?").bind(r.id).run()
  }
}

async function board(env, q) {
  const ev = q.get("event") || "", stage = q.get("stage") || "", cls = q.get("class") === "stock" ? "stock" : "open"
  const session = q.get("session") || ""
  if (!ID_RE.test(ev) || !STAGE_RE.test(stage) || (session && !SESSION_RE.test(session))) return fail(400, "ids")
  const limit = clamp(Math.floor(num(q.get("limit"), 50)), 1, 200)
  // (0.7.0) ventana de tiempo opcional (segundos UNIX): el reto semanal solo cuenta las pasadas de su semana
  const since = Math.floor(num(q.get("since"), 0)), until = Math.floor(num(q.get("until"), 0))
  const args = [ev, stage, cls, limit, session || null, since, until || 4e9]
  const win = "AND created >= ?6 AND created < ?7"
  const sess = "AND (?5 IS NULL OR session = ?5) " + win
  const sess2 = "AND (?5 IS NULL OR r2.session = ?5) " + win.replace(/created/g, "r2.created")
  const { results } = await env.DB.prepare(
    `SELECT p.id AS playerId, p.nick, p.country, p.number, r.total, r.time, r.penalty, r.vehicle, r.hardcore, r.created, r.status
       FROM runs r JOIN players p ON p.id = r.player_id
      WHERE r.id IN (SELECT (SELECT id FROM runs r2 WHERE r2.player_id = b.player_id AND r2.event_id = ?1 AND r2.stage_id = ?2
                             AND r2.class = ?3 AND r2.status IN ('ok', 'provisional') ${sess2} ORDER BY r2.total, r2.created LIMIT 1)
                       FROM (SELECT DISTINCT player_id FROM runs WHERE event_id = ?1 AND stage_id = ?2 AND class = ?3
                               AND status IN ('ok', 'provisional') ${sess}) b)
        AND p.banned = 0
      ORDER BY r.total, r.created LIMIT ?4`
  ).bind(...args).all()
  // (0.4.0) las provisionales salen en su sitio, marcadas y sin puesto: los puestos son solo de las confirmadas
  let n = 0
  const rows = results.map((x) => {
    const prov = x.status === "provisional"
    if (!prov) n++
    const { status, ...rest } = x
    return { rank: prov ? null : n, provisional: prov, ...rest }
  })
  // (0.5.0) los tramos del evento con tiempos en esta clase (también invertidos «R» y circuitos «@NL»), para el selector
  const vargs = [ev, cls, session || null, since, until || 4e9]
  const { results: vr } = await env.DB.prepare(
    `SELECT stage_id AS stageId, COUNT(DISTINCT player_id) AS players FROM runs WHERE event_id = ?1 AND class = ?2
       AND status IN ('ok', 'provisional') AND (?3 IS NULL OR session = ?3) AND created >= ?4 AND created < ?5
       GROUP BY stage_id ORDER BY stage_id`
  ).bind(...vargs).all()
  return json({ ok: true, event: ev, stage, class: cls, session: session || null, rows, stages: vr }, 200, 30)
}

// ---- (0.7.0, 7-dic) informes de fallo desde el juego (botón «Informe») ----
// Se guardan con prioridad automática (1 alta, 2 media, 3 baja) y se agrupan por firma: la primera línea de error de
// Earth.Raid del registro (sin números), o el texto si no hay error. Así los repetidos suben `count`, no la lista.
// Límite: 20 informes al día por IP (huella), 4 KB de descripción y 60 KB de informe.
const REPORT = { maxText: 4000, maxReport: 60000, perDay: 20 }
const HIGH_RE = /(no (carga|funciona|arranca|puedo)|se (congela|cuelga|bloquea|cierra)|crash|freeze|stuck|broken|doesn'?t (work|load)|can'?t|cannot|error)/i
const LOW_RE = /(sugerencia|idea|estar[ií]a bien|me gustar[ií]a|propuesta|suggest|would be nice|feature request|wish)/i
function reportSignature(text, report) {
  const lines = String(report || "").split("\n")
  const err = lines.find((l) => /\|E\|/.test(l) && /earthRaid/i.test(l))
  const base = err ? err.replace(/^[\d.]+\|/, "").replace(/\d+(\.\d+)?/g, "#").slice(0, 200) : String(text || "").toLowerCase().replace(/\s+/g, " ").slice(0, 120)
  return { sig: base, hasError: !!err }
}
async function submitReport(req, env) {
  const b = await body(req, 128 * 1024)
  if (!b) return fail(400, "json")
  const text = String(b.text || "").trim().slice(0, REPORT.maxText)
  const report = String(b.report || "").slice(0, REPORT.maxReport)
  if (!text && !report) return fail(400, "empty")
  const now = Math.floor(Date.now() / 1000)
  const ip = req.headers.get("cf-connecting-ip") || "?"
  const ipHash = await sha256("report:" + ip)
  const { n } = await env.DB.prepare("SELECT COUNT(*) AS n FROM reports WHERE ip_hash = ? AND created > ?").bind(ipHash, now - 86400).first()
  if (n >= REPORT.perDay) return fail(429, "too many reports")
  let nick = null, playerId = null
  if (typeof b.playerId === "string" && /^p_[0-9a-f]{16}$/.test(b.playerId)) {
    const p = await env.DB.prepare("SELECT id, nick FROM players WHERE id = ?").bind(b.playerId).first()
    if (p) { playerId = p.id; nick = p.nick }
  }
  const { sig, hasError } = reportSignature(text, report)
  const priority = hasError || HIGH_RE.test(text) ? 1 : LOW_RE.test(text) ? 3 : 2
  const version = String(b.version || "").slice(0, 20)
  const same = await env.DB.prepare("SELECT id, priority FROM reports WHERE signature = ? AND status IN ('new', 'triaged') ORDER BY id LIMIT 1").bind(sig).first()
  if (same) {
    await env.DB.prepare("UPDATE reports SET count = count + 1, last = ?, priority = MIN(priority, ?) WHERE id = ?").bind(now, priority, same.id).run()
    await env.DB.prepare("INSERT INTO report_items (report_id, created, player_id, nick, version, text, report) VALUES (?, ?, ?, ?, ?, ?, ?)")
      .bind(same.id, now, playerId, nick, version, text, report).run()
    return json({ ok: true, id: same.id, duplicate: true, priority: Math.min(priority, same.priority) })
  }
  const r = await env.DB.prepare(
    `INSERT INTO reports (created, last, count, priority, status, signature, title, ip_hash) VALUES (?, ?, 1, ?, 'new', ?, ?, ?) RETURNING id`
  ).bind(now, now, priority, sig, (text || sig).split("\n")[0].slice(0, 140), ipHash).first()
  await env.DB.prepare("INSERT INTO report_items (report_id, created, player_id, nick, version, text, report) VALUES (?, ?, ?, ?, ?, ?, ?)")
    .bind(r.id, now, playerId, nick, version, text, report).run()
  return json({ ok: true, id: r.id, duplicate: false, priority })
}

// ---- (0.7.0, 7-dic) fantasma: la traza del mejor tiempo confirmado de un tramo (para correr contra él) ----
async function ghost(env, q) {
  const ev = q.get("event") || "", stage = q.get("stage") || "", cls = q.get("class") === "stock" ? "stock" : "open"
  if (!ID_RE.test(ev) || !STAGE_RE.test(stage)) return fail(400, "ids")
  const since = Math.floor(num(q.get("since"), 0)), until = Math.floor(num(q.get("until"), 0)) || 4e9
  const r = await env.DB.prepare(
    `SELECT p.nick, p.country, p.number, r.total, r.time, r.vehicle, r.config, r.trace FROM runs r JOIN players p ON p.id = r.player_id
      WHERE r.event_id = ? AND r.stage_id = ? AND r.class = ? AND r.status = 'ok' AND r.trace IS NOT NULL AND p.banned = 0
        AND r.created >= ? AND r.created < ? AND (r.session IS NULL)
      ORDER BY r.total, r.created LIMIT 1`
  ).bind(ev, stage, cls, since, until).first()
  if (!r) return json({ ok: true, found: false }, 200, 60)
  let trace = null
  try { trace = JSON.parse(r.trace) } catch { trace = null }
  if (!Array.isArray(trace) || trace.length < 2) return json({ ok: true, found: false }, 200, 60)
  const { trace: _t, ...rest } = r
  return json({ ok: true, found: true, ...rest, trace }, 200, 60)
}

// ---- (0.7.0, 7-dic) reto semanal ----
// Cada semana (lunes 00:00 UTC a lunes siguiente) un tramo de los rallies que trae el mod (fuente earthraid), de 3 a
// 20 km. Se elige al pedirlo la primera vez y se guarda en `challenges`, así no cambia a mitad de semana aunque cambie
// el catálogo. La tabla es la normal del tramo, con solo las pasadas de esa semana.
const CHALLENGE = { minM: 3000, maxM: 20000, source: "earthraid" }
const CHALLENGE_SKIP = { "imp-rally-islas-canarias": ["ss01"], "imp-rallye-cristian-lopez-2026": ["ss01"] }   // earthRaid/disabled.json
function weekOf(nowS) {
  const d = new Date(nowS * 1000)
  const monday = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - ((d.getUTCDay() + 6) % 7)) / 1000
  const th = new Date((monday + 3 * 86400) * 1000)            // el jueves de la semana da el año ISO
  const jan4 = Date.UTC(th.getUTCFullYear(), 0, 4) / 1000
  const wk = 1 + Math.round((monday - (jan4 - ((new Date(jan4 * 1000).getUTCDay() + 6) % 7) * 86400)) / 604800)
  return { key: `${th.getUTCFullYear()}-W${String(wk).padStart(2, "0")}`, start: monday, end: monday + 7 * 86400 }
}
async function challenge(env, q) {
  const now = Math.floor(Date.now() / 1000)
  const w = weekOf(now)
  let c = await env.DB.prepare("SELECT * FROM challenges WHERE week = ?").bind(w.key).first()
  if (!c) {
    const { results } = await env.DB.prepare(
      `SELECT s.event_id, s.stage_id, s.length_m FROM stages s JOIN rallies r ON r.id = s.event_id
        WHERE r.source = ? AND s.length_m BETWEEN ? AND ? ORDER BY s.event_id, s.stage_id`
    ).bind(CHALLENGE.source, CHALLENGE.minM, CHALLENGE.maxM).all()
    // sin repetir los de las últimas 8 semanas mientras haya otros
    const { results: last } = await env.DB.prepare("SELECT event_id, stage_id FROM challenges ORDER BY week DESC LIMIT 8").all()
    const used = new Set(last.map((x) => x.event_id + "/" + x.stage_id))
    let pool = results.filter((x) => !(CHALLENGE_SKIP[x.event_id] || []).includes(x.stage_id))
    if (pool.filter((x) => !used.has(x.event_id + "/" + x.stage_id)).length) pool = pool.filter((x) => !used.has(x.event_id + "/" + x.stage_id))
    if (!pool.length) return fail(404, "no stages")
    const h = Array.from(w.key).reduce((a, ch) => (a * 31 + ch.charCodeAt(0)) >>> 0, 7)
    const pick = pool[h % pool.length]
    await env.DB.prepare("INSERT OR IGNORE INTO challenges (week, event_id, stage_id, created) VALUES (?, ?, ?, ?)")
      .bind(w.key, pick.event_id, pick.stage_id, now).run()
    c = await env.DB.prepare("SELECT * FROM challenges WHERE week = ?").bind(w.key).first()
  }
  const st = await env.DB.prepare("SELECT length_m FROM stages WHERE event_id = ? AND stage_id = ?").bind(c.event_id, c.stage_id).first()
  const r = await env.DB.prepare("SELECT name FROM rallies WHERE id = ?").bind(c.event_id).first()
  const bq = new URLSearchParams({ event: c.event_id, stage: c.stage_id, class: q.get("class") || "open", limit: q.get("limit") || "10",
    since: String(w.start), until: String(w.end) })
  const b = await (await board(env, bq)).json()
  return json({ ok: true, week: w.key, start: w.start, end: w.end, now, event: c.event_id, stage: c.stage_id,
    eventName: r && r.name, lengthM: st && st.length_m, class: b.class, rows: b.rows || [] }, 200, 60)
}

async function adminRuns(env, q) {
  const status = q.get("status") || "provisional"
  const { results } = await env.DB.prepare(
    `SELECT r.id, r.player_id, p.nick, r.event_id, r.stage_id, r.class, r.vehicle, r.total, r.status, r.reasons, r.created
       FROM runs r LEFT JOIN players p ON p.id = r.player_id WHERE r.status = ? ORDER BY r.created DESC LIMIT 200`
  ).bind(status).all()
  return json({ ok: true, runs: results })
}

async function adminRunStatus(req, env, id) {
  const b = await body(req, 4096)
  if (!b || !["ok", "provisional", "rejected", "hidden"].includes(b.status)) return fail(400, "status")
  await env.DB.prepare("UPDATE runs SET status = ? WHERE id = ?").bind(b.status, Number(id)).run()
  return json({ ok: true, id: Number(id), status: b.status })
}

// salida de emergencia (trampas descaradas): bloquear o desbloquear un piloto; sus pasadas dejan de salir en las tablas
async function adminPlayer(req, env, id) {
  const b = await body(req, 4096)
  if (!b || typeof b.banned !== "boolean") return fail(400, "banned")
  const r = await env.DB.prepare("UPDATE players SET banned = ? WHERE id = ?").bind(b.banned ? 1 : 0, id).run()
  return json({ ok: true, id, banned: b.banned, changed: r.meta && r.meta.changes })
}

// ---- rutas ------------------------------------------------------------------------------------------------------------

export default {
  async fetch(req, env) {
    const url = new URL(req.url)
    const path = url.pathname.replace(/\/+$/, "") || "/"
    const m = req.method
    if (m === "GET" && path === "/v1/health") {
      let db = null
      if (env.DB) { try { await env.DB.prepare("SELECT 1").first(); db = true } catch { db = false } }
      return json({ ok: true, service: "earth-raid-online", version: VERSION, db, sources: sources(env) })
    }
    if (!env.DB) return fail(503, "no database")
    try {
      if (m === "GET") {
        if (path === "/v1/rallies/near") return await near(env, url.searchParams)
        if (path === "/v1/rallies/search") return await search(env, url.searchParams)
        if (path === "/v1/rallies/facets") return await facets(env)
        const r = path.match(/^\/v1\/rally\/([^/]+)(\/package)?$/)
        if (r) return await getRally(env, decodeURIComponent(r[1]), !!r[2])
        if (path === "/v1/board") return await board(env, url.searchParams)
        if (path === "/v1/challenge") return await challenge(env, url.searchParams)
        if (path === "/v1/ghost") return await ghost(env, url.searchParams)
      }
      if (m === "POST") {
        if (path === "/v1/player/register") return await register(req, env)
        if (path === "/v1/player/nick") return await setNick(req, env)
        if (path === "/v1/player/delete") return await deletePlayer(req, env)
        if (path === "/v1/run") return await submitRun(req, env)
        if (path === "/v1/report") return await submitReport(req, env)
      }
      if (path.startsWith("/v1/admin/")) {
        if (!authorized(req, env)) return fail(401, "unauthorized")
        if (m === "POST" && path === "/v1/admin/rallies") return await adminUpsert(req, env)
        if (m === "GET" && path === "/v1/admin/rallies") return await adminList(env, url.searchParams)
        if (m === "GET" && path === "/v1/admin/stats") return await adminStats(env)
        if (m === "GET" && path === "/v1/admin/runs") return await adminRuns(env, url.searchParams)
        const ap = path.match(/^\/v1\/admin\/player\/(p_[0-9a-f]{8,32})$/)
        if (m === "POST" && ap) return await adminPlayer(req, env, ap[1])
        const rs = path.match(/^\/v1\/admin\/run\/(\d+)$/)
        if (m === "POST" && rs) return await adminRunStatus(req, env, rs[1])
        const d = path.match(/^\/v1\/admin\/rally\/([^/]+)$/)
        if (m === "DELETE" && d) return await adminDelete(env, decodeURIComponent(d[1]))
      }
    } catch (e) {
      console.error(e)
      return fail(500, "server error")
    }
    return fail(404, "not found")
  },
}
