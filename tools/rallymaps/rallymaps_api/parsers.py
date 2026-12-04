"""Parsers para el HTML de rally-maps.com (estructura observada en dic-2026)."""
from __future__ import annotations

import re
from datetime import date
from urllib.parse import unquote

from bs4 import BeautifulSoup

MONTHS = {m: i for i, m in enumerate(
    ["january", "february", "march", "april", "may", "june", "july",
     "august", "september", "october", "november", "december"], start=1)}

SLUG_YEAR = re.compile(r"-(\d{4})$")


def slug_year(slug: str) -> int | None:
    m = SLUG_YEAR.search(slug)
    return int(m.group(1)) if m else None


def parse_database(html: str) -> list[dict]:
    """/database -> una fila por rally (última edición) agrupada por país.

    <div class="box"><h2 id="ctry_ES"><span class="ctry-flag es" title="Spain"></span> Spain</h2>
      <ul class="ctry-es"><li><a href="/Rally-X-2026">Rally X</a><span class="blue-txt">(3)</span></li>...
    """
    soup = BeautifulSoup(html, "lxml")
    out: list[dict] = []
    for ul in soup.select('ul[class^="ctry-"]'):
        code = ul["class"][0].removeprefix("ctry-").upper()
        h2 = ul.find_previous_sibling("h2")
        country = h2.get_text(" ", strip=True) if h2 else code
        for li in ul.find_all("li", recursive=False):
            a = li.find("a")
            if not a or not a.get("href"):
                continue
            slug = unquote(a["href"].lstrip("/"))
            cnt = li.select_one(".blue-txt")
            editions = int(re.sub(r"\D", "", cnt.get_text()) or 0) if cnt else None
            out.append({
                "slug": slug,
                "name": a.get_text(strip=True),
                "year": slug_year(slug),
                "country_code": code,
                "country": country,
                "editions": editions,
            })
    return out


def parse_date_range(text: str) -> tuple[date | None, date | None]:
    """'5. - 7. April 2024' | '30. March - 1. April 2024' | '12. April 2024'
    | '31. December 2024 - 2. January 2025'."""
    t = " ".join(text.replace("–", "-").split())
    parts = [p.strip() for p in t.split(" - ")]
    pat = re.compile(r"(\d{1,2})\.?\s*(?:([A-Za-z]+))?\s*(\d{4})?")

    def tok(p):
        m = pat.fullmatch(p) or pat.match(p)
        if not m:
            return None, None, None
        d, mon, y = m.groups()
        return int(d), MONTHS.get((mon or "").lower()), int(y) if y else None

    try:
        if len(parts) == 1:
            d, mo, y = tok(parts[0])
            return (date(y, mo, d),) * 2 if all((d, mo, y)) else (None, None)
        d1, m1, y1 = tok(parts[0])
        d2, m2, y2 = tok(parts[-1])
        m1, y1 = m1 or m2, y1 or y2
        if not all((d1, m1, y1, d2, m2, y2)):
            return None, None
        return date(y1, m1, d1), date(y2, m2, d2)
    except ValueError:
        return None, None


def parse_rally_page(html: str, slug: str) -> dict:
    soup = BeautifulSoup(html, "lxml")
    info: dict[str, str] = {}
    editions: list[dict] = []
    for li in soup.select("ul.rallyInfo > li"):
        left, right = li.select_one(".left"), li.select_one(".right")
        if not left or not right:
            continue
        key = left.get_text(" ", strip=True)
        if "previous-editions" in (right.get("class") or []):
            for a in right.find_all("a"):
                s = unquote(a["href"].lstrip("/"))
                editions.append({"slug": s, "year": slug_year(s), "name": a.get("title")})
            editions.append({"slug": slug, "year": slug_year(slug), "name": None})
            continue
        info[key] = right.get_text(" ", strip=True)

    champs = []
    for a in soup.select("ul.championships li"):
        txt = a.get_text(" ", strip=True)
        code, _, name = txt.partition(" - ")
        champs.append({"code": code.strip(), "name": (name or code).strip()})

    title = soup.select_one('meta[name="DC.title"]')
    tag = re.search(r"\[([^\]]+)\]", title["content"]) if title else None
    name = soup.select_one("h1")

    start, end = parse_date_range(info.get("Date", ""))
    length = re.search(r"([\d.,]+)\s*km", info.get("Total Length", ""))
    return {
        "slug": slug,
        "name": name.get_text(" ", strip=True) if name else None,
        "year": slug_year(slug),
        "country": info.get("Country"),
        "date_text": info.get("Date"),
        "date_start": start.isoformat() if start else None,
        "date_end": end.isoformat() if end else None,
        "timezone": info.get("Time Zone"),
        "length_km": float(length.group(1).replace(",", "")) if length else None,
        "website": info.get("www"),
        "host": info.get("Host"),
        "title_tag": tag.group(1) if tag else None,
        "tags": [t.strip() for t in info.get("Tags", "").split(",") if t.strip()],
        "image": (soup.select_one('meta[property="og:image"]') or {}).get("content"),
        "championships": champs,
        "editions": sorted(editions, key=lambda e: e["year"] or 0),
    }
