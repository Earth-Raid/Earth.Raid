#!/usr/bin/env python3
"""Earth.Raid Online: el companion que conecta el mod Earth.Raid con su servidor online.

Por qué existe: el Lua de BeamNG.drive no puede salir a internet (sus sockets solo llegan a este PC, a la red local y a
unos pocos hosts de BeamNG/OSM; sin HTTPS) y el menú (CEF) tampoco. Sondas en 0.40.6, 4-dic-2026. Así que el mod habla
con este programa en 127.0.0.1:PORT y este programa habla con el servidor (Cloudflare Worker) por HTTPS.

Protocolo con el mod: una línea JSON por petición y otra por respuesta, {"id": n, "op": "...", ...} -> {"id": n, "ok":
true|false, ...}. Cada petición se atiende en su hilo, así una respuesta lenta del servidor no frena a las demás.

Fase F1 (4-dic-2026): hello y ping.
Fase F2 (4-dic-2026): rallies.near, rallies.search, rallies.facets, rally.get y rally.package (el evento completo para
instalarlo como paquete en el juego). Las consultas se guardan 5 minutos en memoria y los paquetes en disco (--data), así
un paquete ya bajado se puede reinstalar sin conexión. F3 (leaderboard) se añadirá aquí.

Solo biblioteca estándar: lo ejecuta el Python de BeamNG.Earth como add-on de tipo "companion".
Idea del companion basada en Earth Rally de DeRamp (MIT): https://github.com/DeRamp/BeamNG.Earth.Rally
"""
import argparse
import json
import logging
import os
import socket
import socketserver
import ssl
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

VERSION = "0.2.1"
PROTO = 1
PORT = 47830
DEFAULT_SERVER = os.environ.get("EARTH_RAID_ONLINE", "https://earth-raid-online.beamng-earth-raid.workers.dev")
LINE_MAX = 4 * 1024 * 1024
HEALTH_EVERY_S = 60
HTTP_TIMEOUT_S = 15
QUERY_CACHE_S = 300
ID_OK = set("abcdefghijklmnopqrstuvwxyz0123456789._-")

log = logging.getLogger("earth_raid_online")


class Server:
    """El servidor online: su dirección y si responde (/v1/health, comprobado cada minuto en segundo plano)."""

    def __init__(self, url):
        self.url = (url or "").rstrip("/")
        self.ok = None          # None: sin comprobar / sin dirección; True / False
        self.version = None
        self.error = None if self.url else "no server address"
        self.checked_at = 0.0
        self.lock = threading.Lock()
        self.ctx = ssl.create_default_context()

    def get(self, path):
        req = urllib.request.Request(self.url + path, headers={"User-Agent": "EarthRaidOnline/" + VERSION})
        with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT_S, context=self.ctx) as r:
            return json.loads(r.read().decode("utf-8"))

    def api(self, path, params=None):
        """GET al servidor. Devuelve su JSON (también en 4xx, que traen {"ok": false, "error"}); errores de red como
        {"ok": false, "error", "offline": true}."""
        if not self.url:
            return {"ok": False, "error": "no server address", "offline": True}
        q = {k: v for k, v in (params or {}).items() if v not in (None, "", False)}
        if q:
            path += "?" + urllib.parse.urlencode({k: (1 if v is True else v) for k, v in q.items()})
        try:
            return self.get(path)
        except urllib.error.HTTPError as e:
            try:
                return json.loads(e.read().decode("utf-8"))
            except (OSError, ValueError):
                return {"ok": False, "error": "HTTP %d" % e.code}
        except (urllib.error.URLError, OSError, ValueError) as e:
            return {"ok": False, "error": str(getattr(e, "reason", e)), "offline": True}

    def check(self):
        if not self.url:
            return
        try:
            data = self.get("/v1/health")
            ok, version, error = bool(data.get("ok")), data.get("version"), None
        except urllib.error.HTTPError as e:
            ok, version, error = False, None, "HTTP %d" % e.code
        except urllib.error.URLError as e:
            reason = e.reason
            if isinstance(reason, ssl.SSLCertVerificationError):
                error = "certificate check failed (is the PC's date and time right?)"
            else:
                error = str(reason)
            ok, version = False, None
        except (OSError, ValueError) as e:
            ok, version, error = False, None, str(e)
        with self.lock:
            self.ok, self.version, self.error, self.checked_at = ok, version, error, time.time()
        if not ok:
            log.warning("server %s: %s", self.url, error)

    def loop(self):
        while True:
            self.check()
            time.sleep(HEALTH_EVERY_S)

    def state(self):
        with self.lock:
            return {"server": self.url or None, "serverOk": self.ok, "serverVersion": self.version,
                    "serverError": self.error}


class Companion:
    OPS = {"hello": "hello", "ping": "ping", "rallies.near": "near", "rallies.search": "search",
           "rallies.facets": "facets", "rally.get": "rally_get", "rally.package": "rally_package"}

    def __init__(self, server, data_dir):
        self.server = server
        self.data_dir = data_dir
        self.pkg_dir = os.path.join(data_dir, "packages")
        os.makedirs(self.pkg_dir, exist_ok=True)
        self.started = time.time()
        self.cache = {}          # (path, params) -> (t, respuesta)
        self.cache_lock = threading.Lock()

    def query(self, path, params):
        key = (path, json.dumps(params, sort_keys=True))
        now = time.time()
        with self.cache_lock:
            hit = self.cache.get(key)
            if hit and now - hit[0] < QUERY_CACHE_S:
                return hit[1]
        r = self.server.api(path, params)
        if r.get("ok"):
            with self.cache_lock:
                if len(self.cache) > 200:
                    self.cache.clear()
                self.cache[key] = (now, r)
        return r

    @staticmethod
    def rally_id(req):
        i = str(req.get("rally") or "")          # ("id" es el número de la petición)
        if not i or len(i) > 80 or not set(i) <= ID_OK:
            raise ValueError("bad rally id")
        return i

    def near(self, req):
        # la posición sale redondeada a 0,1° (~10 km): basta para «cercanos» y no dice dónde está el jugador
        p = {k: req.get(k) for k in ("km", "limit")}
        p["lat"], p["lon"] = round(float(req["lat"]), 1), round(float(req["lon"]), 1)
        return self.query("/v1/rallies/near", p)

    def search(self, req):
        keys = ("q", "country", "year", "surface", "type", "playable", "limit", "offset")
        return self.query("/v1/rallies/search", {k: req.get(k) for k in keys})

    def facets(self, req):
        return self.query("/v1/rallies/facets", {})

    def rally_get(self, req):
        return self.query("/v1/rally/" + self.rally_id(req), {})

    def rally_package(self, req):
        """El evento completo. Del servidor si responde (y se guarda); si no, la última copia guardada."""
        rid = self.rally_id(req)
        path = os.path.join(self.pkg_dir, rid + ".json")
        r = self.server.api("/v1/rally/" + rid + "/package")
        if r.get("ok"):
            tmp = path + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(r, f, ensure_ascii=False)
            os.replace(tmp, path)
            return r
        if r.get("offline") and os.path.isfile(path):
            with open(path, encoding="utf-8") as f:
                cached = json.load(f)
            cached["cached"] = True
            return cached
        return r

    def hello(self, req):
        out = {"ok": True, "version": VERSION, "proto": PROTO, "uptime": int(time.time() - self.started)}
        out.update(self.server.state())
        if req.get("mod"):
            log.info("hello from Earth.Raid %s", req.get("mod"))
        return out

    def ping(self, req):
        return {"ok": True, "t": time.time()}

    def handle(self, req):
        op = req.get("op") if isinstance(req, dict) else None
        if op not in self.OPS:
            return {"ok": False, "error": "unknown op %r" % (op,)}
        try:
            return dict(getattr(self, self.OPS[op])(req))   # (copia: la caché no debe recibir el id)
        except Exception as e:  # (una operación rota no tumba el companion)
            log.exception("op %s failed", op)
            return {"ok": False, "error": str(e)}


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        comp = self.server.companion
        wlock = threading.Lock()

        def answer(req):
            out = comp.handle(req)
            out["id"] = req.get("id") if isinstance(req, dict) else None
            # ensure_ascii=False: el jsonDecode del juego no entiende los escapes \\uXXXX (tildes, ñ, å, –)
            line = (json.dumps(out, ensure_ascii=False) + "\n").encode("utf-8")
            with wlock:
                try:
                    self.wfile.write(line)
                    self.wfile.flush()
                except (OSError, ValueError):   # (el mod cerró mientras iba la respuesta)
                    pass

        while True:
            try:
                line = self.rfile.readline(LINE_MAX + 1)
            except OSError:
                return
            if not line:
                return
            if len(line) > LINE_MAX:
                answer({"op": None})
                return
            try:
                req = json.loads(line.decode("utf-8"))
            except ValueError:
                continue
            threading.Thread(target=answer, args=(req,), daemon=True).start()


class TCPServer(socketserver.ThreadingTCPServer):
    daemon_threads = True
    # sin SO_REUSEADDR: en Windows dejaría a un segundo companion compartir el puerto
    allow_reuse_address = sys.platform != "win32"


def main(argv=None):
    ap = argparse.ArgumentParser(description="Earth.Raid Online companion")
    ap.add_argument("--port", type=int, default=PORT)
    ap.add_argument("--server", default=DEFAULT_SERVER, help="server address (https://...)")
    ap.add_argument("--data", default=os.path.join(os.path.expanduser("~"), ".earth_raid_online"))
    ap.add_argument("--verbose", action="store_true")
    a = ap.parse_args(argv)
    logging.basicConfig(level=logging.DEBUG if a.verbose else logging.INFO,
                        format="%(asctime)s %(levelname)s %(message)s")
    os.makedirs(a.data, exist_ok=True)
    server = Server(a.server)
    threading.Thread(target=server.loop, daemon=True).start()
    try:
        tcp = TCPServer(("127.0.0.1", a.port), Handler)
    except OSError as e:
        log.error("port %d busy (is Earth.Raid Online already running?): %s", a.port, e)
        return 2
    tcp.companion = Companion(server, a.data)
    log.info("Earth.Raid Online %s on 127.0.0.1:%d, server %s", VERSION, a.port, server.url or "(none)")
    try:
        tcp.serve_forever(poll_interval=0.5)
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
