"""Caché SQLite: evita volver a pedir a rally-maps.com lo que ya tenemos."""
from __future__ import annotations

import json
import math
import sqlite3

SCHEMA = """
CREATE TABLE IF NOT EXISTS rally (
  slug TEXT PRIMARY KEY, name TEXT, year INTEGER,
  country_code TEXT, country TEXT, editions INTEGER,
  date_start TEXT, date_end TEXT, length_km REAL, timezone TEXT,
  website TEXT, title_tag TEXT, championships TEXT,
  rm_id INTEGER, lat REAL, lon REAL, bbox TEXT,
  detail_ok INTEGER DEFAULT 0, geo_ok INTEGER DEFAULT 0
);
CREATE INDEX IF NOT EXISTS ix_country ON rally(country_code);
CREATE INDEX IF NOT EXISTS ix_year ON rally(year);
"""

COLS = ["slug", "name", "year", "country_code", "country", "editions", "date_start",
        "date_end", "length_km", "timezone", "website", "title_tag", "championships",
        "rm_id", "lat", "lon", "bbox", "detail_ok", "geo_ok"]


def haversine_km(lat1, lon1, lat2, lon2):
    p = math.pi / 180
    a = (math.sin((lat2 - lat1) * p / 2) ** 2 + math.cos(lat1 * p) * math.cos(lat2 * p)
         * math.sin((lon2 - lon1) * p / 2) ** 2)
    return 12742 * math.asin(math.sqrt(a))


class Store:
    def __init__(self, path: str = "rallymaps.db"):
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.db.executescript(SCHEMA)

    def upsert(self, row: dict):
        row = {k: v for k, v in row.items() if k in COLS}
        if isinstance(row.get("editions"), list):  # ficha -> nº de ediciones
            row["editions"] = len(row["editions"])
        if isinstance(row.get("championships"), list):
            row["championships"] = json.dumps(row["championships"], ensure_ascii=False)
        if isinstance(row.get("bbox"), list):
            row["bbox"] = json.dumps(row["bbox"])
        keys = list(row)
        sets = ",".join(f"{k}=excluded.{k}" for k in keys if k != "slug")
        self.db.execute(
            f"INSERT INTO rally ({','.join(keys)}) VALUES ({','.join('?' * len(keys))}) "
            f"ON CONFLICT(slug) DO UPDATE SET {sets}", [row[k] for k in keys])
        self.db.commit()

    def get(self, slug: str) -> dict | None:
        r = self.db.execute("SELECT * FROM rally WHERE slug=? COLLATE NOCASE", (slug,)).fetchone()
        return self._row(r) if r else None

    def pending(self, countries=None, need="detail_ok", years=None) -> list[dict]:
        q, args = f"SELECT * FROM rally WHERE {need}=0", []
        if countries:
            q += f" AND country_code IN ({','.join('?' * len(countries))})"
            args += [c.upper() for c in countries]
        if years:
            q += f" AND year IN ({','.join('?' * len(years))})"
            args += list(years)
        return [self._row(r) for r in self.db.execute(q, args)]

    def query(self, country=None, year=None, category=None, q=None,
              upcoming=False, today=None, limit=200, offset=0) -> list[dict]:
        sql, args = "SELECT * FROM rally WHERE 1=1", []
        if country:
            sql += " AND (country_code=? COLLATE NOCASE OR country=? COLLATE NOCASE)"
            args += [country, country]
        if year:
            sql += " AND year=?"
            args.append(year)
        if category:
            sql += " AND (championships LIKE ? OR title_tag LIKE ?)"
            args += [f"%{category}%", f"%{category}%"]
        if q:
            sql += " AND name LIKE ?"
            args.append(f"%{q}%")
        if upcoming and today:
            sql += " AND date_end >= ?"
            args.append(today)
        sql += " ORDER BY date_start IS NULL, date_start, name LIMIT ? OFFSET ?"
        args += [limit, offset]
        return [self._row(r) for r in self.db.execute(sql, args)]

    def nearby(self, lat, lon, radius_km=150, **filters) -> list[dict]:
        rows = self.query(limit=100000, **filters)
        out = []
        for r in rows:
            if r["lat"] is None:
                continue
            d = haversine_km(lat, lon, r["lat"], r["lon"])
            if d <= radius_km:
                out.append({**r, "distance_km": round(d, 1)})
        return sorted(out, key=lambda r: r["distance_km"])

    def facets(self) -> dict:
        countries = [dict(r) for r in self.db.execute(
            "SELECT country_code, country, COUNT(*) n FROM rally GROUP BY 1,2 ORDER BY 2")]
        years = [r[0] for r in self.db.execute(
            "SELECT DISTINCT year FROM rally WHERE year IS NOT NULL ORDER BY 1 DESC")]
        cats: dict[str, dict] = {}
        for (c,) in self.db.execute("SELECT championships FROM rally WHERE championships IS NOT NULL"):
            for ch in json.loads(c):
                e = cats.setdefault(ch["code"], {"code": ch["code"], "name": ch["name"], "n": 0})
                e["n"] += 1
        return {"countries": countries, "years": years,
                "categories": sorted(cats.values(), key=lambda x: -x["n"])}

    @staticmethod
    def _row(r) -> dict:
        d = dict(r)
        for k in ("championships", "bbox"):
            if d.get(k):
                d[k] = json.loads(d[k])
        d["url"] = "https://www.rally-maps.com/" + d["slug"]
        return d
