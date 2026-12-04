# Peticiones de rally-maps.com (capturadas el 01-12-2026)

## 1. Búsqueda — JSON  ✅ la única API REST real
```
POST https://www.rally-maps.com/rm2/rest/geodata/search/rally
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
X-Requested-With: XMLHttpRequest
Accept: application/json

query=Rallye+Sierra
```
Respuesta (lista, **máx. 50**, ordenada por `rank`):
```json
{"id":12233,"text":"Rallye Sierra Morena 2024","rallytype":"RY","rank":1.22,
 "databaseLink":"/Rallye-Sierra-Morena-2024","year":2024,
 "ssname":null,"ssid":null,"sstype":null,"stageType":null,
 "bounds":{"bbox":[-5.10639,37.869842,-4.762837,38.19916]}}
```
- `bbox` = `[minLon, minLat, maxLon, maxLat]` → de aquí salen las coordenadas.
- Si `ssname` no es null, el resultado es un **tramo** (`stageType`: SS, CEREMONIALSTART…).
- Busca por nombre, año ("2026"), lugar ("Cordoba")… no admite filtros por país/categoría.

## 2. Base de datos — HTML
`GET /database` → todos los rallies (≈6000, última edición) agrupados por país:
```html
<h2 id="ctry_ES"><span class="ctry-flag es" title="Spain"></span> Spain</h2>
<ul class="ctry-es"><li><a href="/Rally-X-2026">Rally X</a><span class="blue-txt">(3)</span></li>
```
`(3)` = nº de ediciones.

## 3. Ficha de rally — HTML
`GET /{slug}` (p. ej. `/Rallye-Sierra-Morena-2024`)
- `ul.rallyInfo > li > .left / .right` → Date, Time Zone, Country, Total Length, www, Host, Previous Editions.
- `ul.championships li` → categorías: `"S-CER - Supercampeonato de España de Rallyes"`.
- `meta[name=DC.title]` → etiqueta principal entre corchetes: `[TER]`.

## Lo que NO es útil
- `/map`: los marcadores van **ofuscados** dentro del HTML y Leaflet sólo expone coordenadas sin nombre. No hay XHR al hacer zoom.
- `/rm2/libs/mateed*`: analítica (Matomo), ignorar.

## Protección
La primera carga pasa por un WAF (SafeLine, `waf.chaitin.com`) que responde **HTTP 468** con una comprobación JS. Un navegador normal la supera solo. Si tu cliente HTTP recibe 468, usa `--browser` (Playwright con ventana) y pasa la comprobación tú mismo; no intentes saltártela.
