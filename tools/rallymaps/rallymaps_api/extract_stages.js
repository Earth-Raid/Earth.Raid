() => {
  // Extrae los tramos ya descifrados del mapa Leaflet de una ficha de rally-maps.com.
  // Devuelve datos planos: [{name, geoms:[{type:'line'|'point'|'polygon', label, coords:[[lon,lat],...]}]}]
  let map = null;
  (window.geos || []).some(g => {
    const m = g && g.geometry && g.geometry.mapObject;
    if (m && m._map) { map = m._map; return true; }
    return false;
  });
  if (!map) return null;
  const st = new Map();
  const vis = l => { if (l._stage) st.set(l._stage.id, l._stage); if (l.eachLayer) l.eachLayer(vis); };
  map.eachLayer(vis);
  const r6 = n => Math.round(n * 1e6) / 1e6;
  return Array.from(st.values()).map(s => ({
    id: s.id,
    name: s.fullName,
    geoms: (s.geometries || []).map(g => {
      const t = g.geometry.type, mo = g.geometry.mapObject, c = g.geometry.coordinates;
      if (t === 'Point') {
        return { type: 'point', label: typeof g.tooltip === 'string' ? g.tooltip : s.fullName,
                 coords: [[r6(c[0]), r6(c[1])]] };
      }
      if (/LineString/.test(t)) {  // incluye SplineLineString: usamos la curva ya renderizada
        let ll = mo && mo._latlngs && mo._latlngs.length ? mo._latlngs : c.map(p => ({ lat: p[1], lng: p[0] }));
        if (Array.isArray(ll[0])) ll = [].concat.apply([], ll);
        return { type: 'line', label: s.fullName, coords: ll.map(p => [r6(p.lng), r6(p.lat)]) };
      }
      if (t === 'Polygon') {
        return { type: 'polygon', label: s.fullName, coords: c[0].map(p => [r6(p[0]), r6(p[1])]) };
      }
      return null;
    }).filter(Boolean),
  }));
}
