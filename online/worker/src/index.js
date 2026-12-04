// Earth.Raid Online: el servidor (Cloudflare Worker + D1). Ver claude/plan-earth-raid-online.md (Proyecto).
// F1: /v1/health. F2: índice de rallies (cercanos, buscador, facetas) y paquetes para instalar en el juego.
// F3 (leaderboard) irá en este mismo Worker.
//
// Fuentes: solo se sirven las de env.SOURCES (por defecto "earthraid", los paquetes propios del mod). rally-maps
// ('rallymaps') queda fuera hasta tener su permiso: aunque se suban datos suyos, no salen.
const VERSION = "0.2.0"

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
      }
      if (path.startsWith("/v1/admin/")) {
        if (!authorized(req, env)) return fail(401, "unauthorized")
        if (m === "POST" && path === "/v1/admin/rallies") return await adminUpsert(req, env)
        if (m === "GET" && path === "/v1/admin/rallies") return await adminList(env, url.searchParams)
        if (m === "GET" && path === "/v1/admin/stats") return await adminStats(env)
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
