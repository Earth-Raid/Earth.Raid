// Earth.Raid Online: el servidor (Cloudflare Worker + D1 + R2). Fase F1: solo /v1/health.
// F2 añadirá el índice de rally-maps y los KMZ (R2); F3 el leaderboard (D1). Ver claude/plan-earth-raid-online.md.
export const VERSION = "0.1.0"

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json; charset=utf-8" } })

export default {
  async fetch(req, env) {
    const path = new URL(req.url).pathname
    if (req.method === "GET" && path === "/v1/health") {
      let db = null
      if (env.DB) {
        try { await env.DB.prepare("SELECT 1").first(); db = true } catch { db = false }
      }
      return json({ ok: true, service: "earth-raid-online", version: VERSION, db })
    }
    return json({ ok: false, error: "not found" }, 404)
  },
}
