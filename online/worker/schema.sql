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

-- ===== F3: clasificaciones (4-dic-2026). Ver PRIVACY.md del companion. =====
-- Los tramos de cada evento del servidor, para validar las pasadas sin leer el paquete entero.
CREATE TABLE IF NOT EXISTS stages (
  event_id   TEXT NOT NULL,
  stage_id   TEXT NOT NULL,          -- id del tramo en el sentido del archivo (el inverso es stage_id + 'R')
  start_lat  REAL NOT NULL, start_lon REAL NOT NULL,
  finish_lat REAL NOT NULL, finish_lon REAL NOT NULL,
  length_m   REAL NOT NULL,
  PRIMARY KEY (event_id, stage_id)
);

-- Pilotos: un apodo y la huella (sha-256) de una clave al azar que solo guarda el companion del jugador.
CREATE TABLE IF NOT EXISTS players (
  id         TEXT PRIMARY KEY,       -- público, al azar
  nick       TEXT NOT NULL,
  nick_lower TEXT NOT NULL UNIQUE,
  key_hash   TEXT NOT NULL,
  banned     INTEGER NOT NULL DEFAULT 0,
  created    INTEGER NOT NULL,
  country    TEXT,                   -- (0.6.0) ISO de 2 letras, minúsculas (bandera en la clasificación)
  number     INTEGER                 -- (0.6.0) dorsal, único (índice players_number)
);
-- Tablas creadas antes del 6-dic: ALTER TABLE players ADD COLUMN country TEXT; ALTER TABLE players ADD COLUMN number INTEGER;
CREATE UNIQUE INDEX IF NOT EXISTS players_number ON players (number);

-- Pasadas. status: ok (cuenta) | suspect (no sale en la tabla hasta revisarla) | hidden (retirada a mano)
CREATE TABLE IF NOT EXISTS runs (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  player_id   TEXT NOT NULL,
  event_id    TEXT NOT NULL,
  stage_id    TEXT NOT NULL,         -- tal cual lo guarda el mod: ss01, ss01R, ss05@3L
  class       TEXT NOT NULL,         -- stock | open
  vehicle     TEXT,
  config      TEXT,
  time        REAL NOT NULL,
  penalty     REAL NOT NULL,
  total       REAL NOT NULL,
  split       REAL,
  hardcore    INTEGER NOT NULL DEFAULT 0,
  mod_version TEXT,
  status      TEXT NOT NULL,
  reasons     TEXT,
  trace       TEXT,                  -- JSON [[lat, lon, t], ...] cada ~50 m, solo dentro del tramo
  created     INTEGER NOT NULL,
  session     TEXT                   -- (0.5.0) sesión de un evento online; NULL = pasada libre
);
CREATE INDEX IF NOT EXISTS runs_board ON runs (event_id, stage_id, class, status, total);
CREATE INDEX IF NOT EXISTS runs_player ON runs (player_id, created);

-- (0.5.0) en una base ya creada: ALTER TABLE runs ADD COLUMN session TEXT;
CREATE INDEX IF NOT EXISTS runs_session ON runs (event_id, session, stage_id, class);

-- (0.7.0, 7-dic) Reto semanal: el tramo de cada semana ISO (2026-W50), elegido la primera vez que se pide.
CREATE TABLE IF NOT EXISTS challenges (
  week     TEXT PRIMARY KEY,
  event_id TEXT NOT NULL,
  stage_id TEXT NOT NULL,
  created  INTEGER NOT NULL
);

-- (0.7.0, 7-dic) Informes de fallo del botón «Informe» del juego: uno por firma (los repetidos suben count) y sus envíos.
-- priority: 1 alta, 2 media, 3 baja. status: new | triaged | fixed | wontfix (fixed_in = versión que lo arregla).
CREATE TABLE IF NOT EXISTS reports (
  id        INTEGER PRIMARY KEY AUTOINCREMENT,
  created   INTEGER NOT NULL,
  last      INTEGER NOT NULL,
  count     INTEGER NOT NULL DEFAULT 1,
  priority  INTEGER NOT NULL DEFAULT 2,
  status    TEXT NOT NULL DEFAULT 'new',
  signature TEXT NOT NULL,
  title     TEXT,
  ip_hash   TEXT,
  fixed_in  TEXT,
  notes     TEXT
);
CREATE INDEX IF NOT EXISTS reports_open ON reports (status, priority, last);
CREATE TABLE IF NOT EXISTS report_items (
  id        INTEGER PRIMARY KEY AUTOINCREMENT,
  report_id INTEGER NOT NULL,
  created   INTEGER NOT NULL,
  player_id TEXT,
  nick      TEXT,
  version   TEXT,
  text      TEXT,
  report    TEXT
);
