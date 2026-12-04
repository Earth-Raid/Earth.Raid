from datetime import date

from fastapi.testclient import TestClient

from rallymaps_api.parsers import parse_database, parse_date_range, parse_rally_page
from rallymaps_api.store import Store

DB_HTML = """<div class="database countries"><div class="box">
<h2 class="gradient" id="ctry_ES"><span class="ctry-flag es" title="Spain"></span> Spain </h2>
<ul class="ctry-es">
 <li><a href="/550-Challenge-Mallorca-2026">550 Challenge Mallorca</a> <span class="blue-txt">(3)</span></li>
 <li><a href="/Andalus%C3%ADa-Festival-Legend-2026">Andalusía Festival Legend</a> <span class="blue-txt">(3)</span></li>
</ul></div><div class="box">
<h2 class="gradient" id="ctry_AD"><span class="ctry-flag ad" title="Andorra"></span> Andorra </h2>
<ul class="ctry-ad"><li><a href="/Rally-Andorra-2026">Rally Andorra</a> <span class="blue-txt">(5)</span></li></ul>
</div></div>"""

RALLY_HTML = """<html><head><meta name="DC.title" content="Maps | Rallye Sierra Morena 2024 [TER]"></head>
<body><h1>Rallye Sierra Morena 2024</h1><ul class="rallyInfo">
<li class="two-rows-layout"><span class="left">Previous Editions</span><span class="right previous-editions">
 <a href="/Rallye-Sierra-Morena-2023" title="Rallye Sierra Morena 2023">2023</a>
 <span class="blue-txt">2024</span>
 <a href="/Rally-Sierra-Morena-2025" title="Rally Sierra Morena 2025">2025</a></span></li>
<li><span class="left">Date</span><span class="right">5. - 7. April 2024</span></li>
<li><span class="left">Time Zone</span><span class="right">UTC+2</span></li>
<li><span class="left">Country</span><span class="right">Spain</span></li>
<li><span class="left">Total Length</span><span class="right">521.58 km</span></li>
</ul><ul class="championships">
<li><a href="#">TER - Tour European Rally</a></li>
<li><a href="#">S-CER - Supercampeonato de España de Rallyes</a></li></ul></body></html>"""


def test_parse_database():
    rows = parse_database(DB_HTML)
    assert len(rows) == 3
    assert rows[1] == {"slug": "Andalusía-Festival-Legend-2026", "name": "Andalusía Festival Legend",
                       "year": 2026, "country_code": "ES", "country": "Spain", "editions": 3}
    assert rows[2]["country_code"] == "AD"


def test_dates():
    assert parse_date_range("5. - 7. April 2024") == (date(2024, 4, 5), date(2024, 4, 7))
    assert parse_date_range("30. March - 1. April 2024") == (date(2024, 3, 30), date(2024, 4, 1))
    assert parse_date_range("12. April 2024") == (date(2024, 4, 12), date(2024, 4, 12))
    assert parse_date_range("31. December 2024 - 2. January 2025") == (date(2024, 12, 31), date(2025, 1, 2))
    assert parse_date_range("") == (None, None)


def test_parse_rally():
    d = parse_rally_page(RALLY_HTML, "Rallye-Sierra-Morena-2024")
    assert d["date_start"] == "2024-04-05" and d["length_km"] == 521.58
    assert d["championships"][1] == {"code": "S-CER", "name": "Supercampeonato de España de Rallyes"}
    assert d["title_tag"] == "TER"
    assert [e["year"] for e in d["editions"]] == [2023, 2024, 2025]


def test_store_and_server(tmp_path, monkeypatch):
    s = Store(str(tmp_path / "t.db"))
    d = parse_rally_page(RALLY_HTML, "Rallye-Sierra-Morena-2024")
    s.upsert({**d, "country_code": "ES", "detail_ok": 1, "lat": 38.03, "lon": -4.93, "geo_ok": 1})
    s.upsert({"slug": "Rally-Andorra-2026", "name": "Rally Andorra", "year": 2026,
              "country_code": "AD", "country": "Andorra", "lat": 42.5, "lon": 1.55})

    import rallymaps_api.server as srv
    monkeypatch.setattr(srv, "store", s)
    c = TestClient(srv.app)
    # Granada -> Córdoba ~ 130 km
    r = c.get("/rallies/nearby", params={"lat": 37.17, "lon": -3.6, "radius_km": 200}).json()
    assert r["count"] == 1 and 100 < r["items"][0]["distance_km"] < 160
    assert c.get("/rallies", params={"country": "spain"}).json()["count"] == 1
    assert c.get("/rallies", params={"category": "S-CER"}).json()["count"] == 1
    assert c.get("/rallies", params={"year": 2026}).json()["items"][0]["slug"] == "Rally-Andorra-2026"
    assert c.get("/rallies/Rallye-Sierra-Morena-2024").json()["timezone"] == "UTC+2"
    f = c.get("/facets").json()
    assert {x["code"] for x in f["categories"]} == {"TER", "S-CER"}
