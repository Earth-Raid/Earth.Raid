import io
import json
import zipfile
from xml.etree import ElementTree as ET

from fastapi.testclient import TestClient

from rallymaps_api.parsers import parse_rally_page
from tests.test_api import RALLY_HTML

from rallymaps_api import kmz
from rallymaps_api.event import build_event
from rallymaps_api.kmz import NoStages, build_gpx, build_kml, build_kmz, summary

# Muestra real (recortada) extraída de /Rallye-Sierra-Morena-2024 el 01-12-2026
STAGES = [
    {"id": 175846, "name": "Shakedown (CO-3314)", "geoms": [
        {"type": "point", "label": "Spectator Area", "coords": [[-4.863832, 37.889598]]},
        {"type": "point", "label": "Finish: Shakedown (CO-3314)", "coords": [[-4.870693, 37.901408]]},
        {"type": "point", "label": "Start: Shakedown (CO-3314)", "coords": [[-4.86202, 37.8903]]},
        {"type": "line", "label": "Shakedown (CO-3314)", "coords": [
            [-4.86202, 37.8903], [-4.86203, 37.8903], [-4.86215, 37.89038], [-4.86229, 37.89045]]}]},
    {"id": 175840, "name": "Regrouping (El Vacar)", "geoms": [
        {"type": "polygon", "label": "Regrouping (El Vacar)", "coords": [
            [-4.854974, 38.079412], [-4.85475, 38.079147], [-4.854601, 38.079085], [-4.854573, 38.079059]]}]},
    {"id": 1, "name": "SS 2+6 - Villaviciosa & <test>", "geoms": [
        {"type": "line", "label": "SS 2+6 - Villaviciosa & <test>", "coords": [[-5.0, 38.0], [-5.01, 38.01]]}]},
]


def test_kml_default_options():
    kml, n = build_kml(STAGES, "Rallye Sierra Morena 2024")
    ET.fromstring(kml.encode())  # XML válido (incluido el escape de & y <)
    assert n == {"tracks": 2, "points": 2, "zones": 1}  # sin zonas de público
    assert kml.index("SS 2+6") < kml.index("Shakedown")  # ordenado por nº de tramo


def test_options():
    assert build_kml(STAGES, "t", spectators=True)[1]["points"] == 3
    assert build_kml(STAGES, "t", zones=False)[1] == {"tracks": 2, "points": 2, "zones": 0}


def test_kmz_is_zip_with_doc_kml():
    data, n = build_kmz(STAGES, "t")
    z = zipfile.ZipFile(io.BytesIO(data))
    assert z.namelist() == ["doc.kml"]
    ET.fromstring(z.read("doc.kml"))
    assert n["tracks"] == 2


def test_gpx():
    gpx, n = build_gpx(STAGES, "t")
    root = ET.fromstring(gpx.encode())
    ns = {"g": "http://www.topografix.com/GPX/1/1"}
    assert len(root.findall("g:trk", ns)) == 2 and len(root.findall("g:wpt", ns)) == 3


def test_summary():
    s = summary(STAGES)
    assert s[0]["name"].startswith("SS 2+6")
    assert next(x for x in s if x["id"] == 175840)["kind"] == "zone"
    assert next(x for x in s if x["id"] == 175846)["start"] == [-4.86202, 37.8903]


class FakeFetcher:
    def __init__(self, logo=None):
        self.logo = logo

    async def bundle(self, slug, refresh=False):
        if slug == "Rally-Futuro-2027":
            raise NoStages("sin tramos")
        meta = parse_rally_page(RALLY_HTML, "Rallye-Sierra-Morena-2024")
        return {"stages": STAGES, "meta": meta, "logo": self.logo}

    async def stages(self, slug, refresh=False):
        return (await self.bundle(slug, refresh))["stages"]

    async def close(self):
        pass


def test_endpoints(tmp_path, monkeypatch):
    import rallymaps_api.server as srv
    logo = tmp_path / "x.logo.jpg"
    logo.write_bytes(b"\xff\xd8fake")
    monkeypatch.setattr(srv, "fetcher", FakeFetcher(logo))
    monkeypatch.setattr(srv, "EXPORT_DIR", str(tmp_path / "out"))
    c = TestClient(srv.app)

    r = c.get("/rallies/Rallye-Sierra-Morena-2024/download")
    assert r.status_code == 200 and r.headers["x-tracks"] == "2"
    assert 'filename="Rallye-Sierra-Morena-2024.kmz"' in r.headers["content-disposition"]
    zipfile.ZipFile(io.BytesIO(r.content)).read("doc.kml")

    assert c.get("/rallies/Rallye-Sierra-Morena-2024/download?format=gpx").text.startswith("<?xml")
    assert c.get("/rallies/Rallye-Sierra-Morena-2024/download?format=pdf").status_code == 400
    assert c.get("/rallies/Rally-Futuro-2027/download").status_code == 404
    assert len(c.get("/rallies/Rallye-Sierra-Morena-2024/stages").json()["items"]) == 3

    assert srv.safe_name("../../evil") == "_evil"  # el nombre se sanea: no sale de la carpeta
    e = c.post("/rallies/Rallye-Sierra-Morena-2024/export?spectators=true").json()
    assert e["points"] == 3
    assert e["files"] == ["Rallye-Sierra-Morena-2024.kmz", "event.json", "logo.jpg"]
    ev = json.loads((tmp_path / "out" / "Rallye-Sierra-Morena-2024" / "event.json").read_text("utf-8"))
    assert ev["name"] == "Rallye Sierra Morena 2024" and ev["championship"] == "TER, S-CER"
    assert c.get("/rallies/Rallye-Sierra-Morena-2024/event").json()["dates"].startswith("2024-04-05/")


def test_event_fields(monkeypatch, tmp_path):
    meta = parse_rally_page(RALLY_HTML, "Rallye-Sierra-Morena-2024")
    meta["tags"] = ["Córdoba", "Tramo de Tierra"]
    ev = build_event(meta, STAGES, {"name": "Rallye Sierra Morena", "year": 2024, "country_code": "ES"})
    assert ev["country"] == "es" and ev["surface"] == "gravel" and ev["type"] == "rally"
    assert ev["short"] == "Rallye Sierra Morena" and ev["source"].startswith("rally-maps.com")
    assert ev["description"].startswith("1 tramo cronometrado (2 pasadas)")
    assert "city" not in ev  # vacíos no se escriben
    keys = tmp_path / "k.json"
    keys.write_text('{"name": "nombre", "dataSource": null}')
    monkeypatch.setenv("RALLYMAPS_EVENT_KEYS", str(keys))
    ev = build_event(meta, STAGES)
    assert "nombre" in ev and "name" not in ev and "source" not in ev
