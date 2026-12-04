-- Earth.Raid Online, D1 (F2: índice de rallies y paquetes). Aplicar con:
--   npx wrangler d1 execute earth-raid-online --remote --file=schema.sql
-- Idempotente: se puede volver a ejecutar.

-- Una fila por evento: la ficha tal cual la lee el catálogo del mod (entrada de index.json de un paquete) más columnas
-- para filtrar. source: 'earthraid' (paquetes propios) | 'rallymaps' (apagado hasta tener permiso de rally-maps).
CREATE TABLE IF NOT EXISTS rallies (
  id          TEXT PRIMARY KEY,
  source      TEXT NOT NULL,
  name        TEXT NOT NULL,
  country     TEXT,              -- código ISO de 2 letras, minúsculas
  year        INTEGER,
  surface     TEXT,              -- asphalt | gravel | snow | mixed | ...
  type        TEXT,              -- rally | raid | dakar | circuit | ...
  lat         REAL NOT NULL,
  lon         REAL NOT NULL,
  radius_km   REAL,
  stage_count INTEGER,
  stage_km    REAL,
  entry       TEXT NOT NULL,     -- JSON: la entrada del index.json del paquete
  has_package INTEGER NOT NULL DEFAULT 0,
  updated     INTEGER NOT NULL   -- epoch s
);
CREATE INDEX IF NOT EXISTS rallies_lat ON rallies (lat);
CREATE INDEX IF NOT EXISTS rallies_country ON rallies (country, year);

-- El evento completo (events/<id>.json) y su logo, para instalarlo como paquete en el juego.
CREATE TABLE IF NOT EXISTS packages (
  id        TEXT PRIMARY KEY,
  event     TEXT NOT NULL,       -- JSON del evento
  logo_name TEXT,
  logo_b64  TEXT,
  bytes     INTEGER NOT NULL,
  updated   INTEGER NOT NULL
);
