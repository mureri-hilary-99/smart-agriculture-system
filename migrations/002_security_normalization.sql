-- =====================================================================
-- Smart Agriculture — Migration 002: Security + Normalization Upgrade
-- =====================================================================
-- PURPOSE
--   Upgrades the database created by schema.sql (v1) in place. It does NOT
--   replace or rewrite schema.sql — it adds tables/columns, migrates data,
--   then removes the superseded columns/tables.
--
-- APPLY ORDER
--   1. schema.sql                 (creates the v1 database)
--   2. migrations/002_security_normalization.sql   (this file)
--
-- REQUIREMENTS
--   * MySQL 8.0.16+ (enforced CHECK constraints; REGEXP_LIKE and JSON_TABLE
--     are available from 8.0.4). No functional key parts are used.
--   * Run ONCE against a populated or empty v1 database. Not re-runnable:
--     take a full backup before executing.
--   * Set the strict sql_mode below in my.cnf too (not just this session) so
--     every application connection inherits it.
--   * Statements are ordered so foreign keys are dropped before their
--     referenced columns/tables.
--
-- WHAT IT FIXES (see the recommendations this migration implements)
--   Phase 1 — security: lockout fields, consent/retention, audit snapshots,
--             append-only audit trail, device key revocation/rotation,
--             typed app settings, strict SQL mode.
--   Phase 2 — normalization: ENUMs replaced with lookup tables + FKs,
--             crop FK, normalized recommendation alternatives, county lookup,
--             model_versions registry, quality-flag junction, raw payload store.
--   Phase 3 — accuracy: unambiguous column names, range CHECKs, model-ready
--             flag, dedupe lock guidance, removed duplicate rainfall column.
--   Phase 4 — operational: least-privilege grants template, verification.
-- =====================================================================

USE crop_recommendation;
SET SESSION sql_mode = 'STRICT_TRANS_TABLES,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';


-- =====================================================================
-- PHASE 1a — Lookup tables (created first so FKs can be added safely)
-- =====================================================================

CREATE TABLE IF NOT EXISTS roles (
    code  VARCHAR(30)  NOT NULL PRIMARY KEY,
    label VARCHAR(100) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO roles (code, label) VALUES
    ('farmer', 'Farmer'),
    ('extension_officer', 'Extension Officer'),
    ('admin', 'Administrator')
ON DUPLICATE KEY UPDATE label = VALUES(label);

CREATE TABLE IF NOT EXISTS counties (
    id   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS device_types (
    code  VARCHAR(30)  NOT NULL PRIMARY KEY,
    label VARCHAR(100) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO device_types (code, label) VALUES
    ('esp32', 'ESP32 sensor node'),
    ('simulator', 'Simulated node'),
    ('other', 'Other device')
ON DUPLICATE KEY UPDATE label = VALUES(label);

CREATE TABLE IF NOT EXISTS device_statuses (
    code  VARCHAR(30)  NOT NULL PRIMARY KEY,
    label VARCHAR(100) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO device_statuses (code, label) VALUES
    ('active', 'Active'),
    ('inactive', 'Inactive'),
    ('maintenance', 'Under maintenance')
ON DUPLICATE KEY UPDATE label = VALUES(label);

CREATE TABLE IF NOT EXISTS reading_sources (
    code  VARCHAR(30)  NOT NULL PRIMARY KEY,
    label VARCHAR(100) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO reading_sources (code, label) VALUES
    ('sensor', 'IoT sensor'),
    ('manual', 'Manual entry'),
    ('provider', 'External weather provider'),
    ('cache', 'Cached provider value')
ON DUPLICATE KEY UPDATE label = VALUES(label);

CREATE TABLE IF NOT EXISTS ingestion_statuses (
    code  VARCHAR(30)  NOT NULL PRIMARY KEY,
    label VARCHAR(100) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO ingestion_statuses (code, label) VALUES
    ('received', 'Received, awaiting processing'),
    ('processed', 'Processed'),
    ('migrated', 'Migrated from v1 payload'),
    ('failed', 'Processing failed')
ON DUPLICATE KEY UPDATE label = VALUES(label);

CREATE TABLE IF NOT EXISTS recommendation_statuses (
    code  VARCHAR(30)  NOT NULL PRIMARY KEY,
    label VARCHAR(100) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO recommendation_statuses (code, label) VALUES
    ('ok', 'Reliable recommendation'),
    ('low_confidence', 'Below confidence threshold')
ON DUPLICATE KEY UPDATE label = VALUES(label);

CREATE TABLE IF NOT EXISTS quality_flags (
    code        VARCHAR(100) NOT NULL PRIMARY KEY,
    description VARCHAR(255) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS entity_types (
    code  VARCHAR(100) NOT NULL PRIMARY KEY,
    label VARCHAR(100) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS measurement_parameters (
    code VARCHAR(50) NOT NULL PRIMARY KEY,
    label VARCHAR(100) NOT NULL,
    unit VARCHAR(30) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO measurement_parameters (code, label, unit) VALUES
    ('ph', 'Soil pH', 'pH'),
    ('temperature', 'Air temperature', 'deg C'),
    ('humidity', 'Relative humidity', '%'),
    ('rainfall', 'Rainfall', 'mm'),
    ('n', 'Nitrogen', 'dataset-scaled'),
    ('p', 'Phosphorus', 'dataset-scaled'),
    ('k', 'Potassium', 'dataset-scaled')
ON DUPLICATE KEY UPDATE label = VALUES(label), unit = VALUES(unit);


-- =====================================================================
-- PHASE 1b — Security columns on existing tables
-- =====================================================================

-- Users: lockout, consent/retention, FK-ready role and county.
ALTER TABLE users
    ADD COLUMN role_code           VARCHAR(30)  NOT NULL DEFAULT 'farmer' AFTER role,
    ADD COLUMN county_id           INT UNSIGNED NULL AFTER county,
    ADD COLUMN failed_logins       SMALLINT UNSIGNED NOT NULL DEFAULT 0,
    ADD COLUMN locked_until        DATETIME     NULL,
    ADD COLUMN consent_at          DATETIME     NULL,
    ADD COLUMN data_retention_until DATE        NULL;

UPDATE users SET role_code = role;

-- Counties harvested from existing free-text values.
INSERT INTO counties (name)
    SELECT DISTINCT county FROM users WHERE county IS NOT NULL
ON DUPLICATE KEY UPDATE name = VALUES(name);
INSERT INTO counties (name)
    SELECT DISTINCT county FROM farms WHERE county IS NOT NULL
ON DUPLICATE KEY UPDATE name = VALUES(name);

UPDATE users u LEFT JOIN counties c ON c.name = u.county
   SET u.county_id = c.id
 WHERE u.county IS NOT NULL;

ALTER TABLE users
    ADD CONSTRAINT fk_users_role   FOREIGN KEY (role_code)  REFERENCES roles(code),
    ADD CONSTRAINT fk_users_county FOREIGN KEY (county_id)  REFERENCES counties(id) ON DELETE SET NULL,
    ADD KEY idx_users_role_code (role_code),
    ADD CONSTRAINT chk_users_email CHECK (
        REGEXP_LIKE(email, '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$')
    ),
    DROP COLUMN role,
    DROP COLUMN county;

-- Farms: county lookup.
ALTER TABLE farms ADD COLUMN county_id INT UNSIGNED NULL AFTER county;
UPDATE farms f LEFT JOIN counties c ON c.name = f.county
   SET f.county_id = c.id
 WHERE f.county IS NOT NULL;
ALTER TABLE farms
    ADD CONSTRAINT fk_farms_county FOREIGN KEY (county_id) REFERENCES counties(id) ON DELETE SET NULL,
    DROP COLUMN county;

-- Devices: revocation/rotation + FK-ready type and status.
ALTER TABLE devices
    ADD COLUMN type_code       VARCHAR(30) NOT NULL DEFAULT 'esp32' AFTER type,
    ADD COLUMN status_code     VARCHAR(30) NOT NULL DEFAULT 'active' AFTER status,
    ADD COLUMN revoked_at      DATETIME NULL,
    ADD COLUMN rotated_from_id INT UNSIGNED NULL;
UPDATE devices SET type_code = type, status_code = status;
ALTER TABLE devices
    ADD CONSTRAINT fk_devices_type   FOREIGN KEY (type_code)   REFERENCES device_types(code),
    ADD CONSTRAINT fk_devices_status FOREIGN KEY (status_code) REFERENCES device_statuses(code),
    ADD CONSTRAINT fk_devices_rotated FOREIGN KEY (rotated_from_id) REFERENCES devices(id) ON DELETE SET NULL,
    ADD KEY idx_devices_status (status_code),
    DROP COLUMN type,
    DROP COLUMN status;

-- Recommendations: FK-ready status, crop and model version columns. These
-- must exist before the data-migration section below can populate them.
ALTER TABLE recommendations
    ADD COLUMN status_code      VARCHAR(30) NOT NULL DEFAULT 'ok' AFTER status,
    ADD COLUMN crop_id          INT UNSIGNED NULL AFTER recommended_crop,
    ADD COLUMN model_version_id INT UNSIGNED NULL AFTER model_version;

-- Audit trail: snapshot the actor, control entity types, make it append-only
-- at the grant level (see Phase 4) and prevent actor deletion from erasing it.
ALTER TABLE audit_logs
    ADD COLUMN actor_email      VARCHAR(255) NULL,
    ADD COLUMN actor_role       VARCHAR(30)  NULL,
    ADD COLUMN entity_type_code VARCHAR(100) NULL;

UPDATE audit_logs al LEFT JOIN users u ON u.id = al.actor_user_id
   SET al.actor_email = u.email,
       al.actor_role  = u.role_code
 WHERE al.actor_user_id IS NOT NULL;

-- Seed the known entity types explicitly so new audit inserts cannot fail
-- when a table has no historical rows yet.
INSERT INTO entity_types (code, label) VALUES
    ('users', 'Users'),
    ('farms', 'Farms'),
    ('devices', 'Devices'),
    ('crops', 'Crops'),
    ('soil_readings', 'Soil readings'),
    ('weather_readings', 'Weather readings'),
    ('recommendations', 'Recommendations')
ON DUPLICATE KEY UPDATE label = VALUES(label);

-- Preserve any additional legacy values that are not in the seed list.
INSERT INTO entity_types (code, label)
    SELECT DISTINCT entity, entity FROM audit_logs WHERE entity IS NOT NULL
ON DUPLICATE KEY UPDATE label = VALUES(label);

UPDATE audit_logs SET entity_type_code = entity;

ALTER TABLE audit_logs
    DROP FOREIGN KEY fk_audit_actor,
    ADD CONSTRAINT fk_audit_actor FOREIGN KEY (actor_user_id) REFERENCES users(id) ON DELETE RESTRICT,
    ADD CONSTRAINT fk_audit_entity_type FOREIGN KEY (entity_type_code) REFERENCES entity_types(code) ON DELETE SET NULL,
    ADD KEY idx_audit_entity (entity_type_code, entity_id),
    DROP COLUMN entity;


-- =====================================================================
-- PHASE 1c / 2 — New normalized tables
-- =====================================================================

-- Typed settings replacing the untyped EAV system_params table.
CREATE TABLE IF NOT EXISTS app_settings (
    id                        TINYINT UNSIGNED NOT NULL DEFAULT 1,
    min_confidence            DECIMAL(5,4)     NOT NULL DEFAULT 0.6000,
    sensor_sample_interval_min SMALLINT UNSIGNED NOT NULL DEFAULT 10,
    weather_cache_ttl_min     SMALLINT UNSIGNED NOT NULL DEFAULT 30,
    stale_weather_after_min   SMALLINT UNSIGNED NOT NULL DEFAULT 120,
    updated_at                TIMESTAMP        NOT NULL DEFAULT CURRENT_TIMESTAMP
                              ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    CONSTRAINT chk_app_settings_singleton CHECK (id = 1),
    CONSTRAINT chk_app_settings_confidence CHECK (min_confidence BETWEEN 0 AND 1)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
  COMMENT='Typed singleton settings; replaces system_params EAV table';

INSERT INTO app_settings (
    id, min_confidence, sensor_sample_interval_min, weather_cache_ttl_min, stale_weather_after_min
)
SELECT
    1,
    COALESCE((SELECT CAST(JSON_EXTRACT(`value`, '$.value') AS DECIMAL(5,4))
              FROM system_params WHERE `key` = 'min_confidence'), 0.6000),
    COALESCE((SELECT CAST(JSON_EXTRACT(`value`, '$.value') AS UNSIGNED)
              FROM system_params WHERE `key` = 'sensor_sample_interval_min'), 10),
    COALESCE((SELECT CAST(JSON_EXTRACT(`value`, '$.value') AS UNSIGNED)
              FROM system_params WHERE `key` = 'weather_cache_ttl_min'), 30),
    COALESCE((SELECT CAST(JSON_EXTRACT(`value`, '$.value') AS UNSIGNED)
              FROM system_params WHERE `key` = 'stale_weather_after_min'), 120)
ON DUPLICATE KEY UPDATE id = id;

-- Raw ingestion payloads: single place for provider/debug data.
CREATE TABLE IF NOT EXISTS raw_ingestions (
    id               BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    legacy_weather_id BIGINT UNSIGNED NULL COMMENT 'Temporary link used only during migration',
    device_id        INT UNSIGNED    NULL,
    received_at      DATETIME        NOT NULL,
    payload          JSON            NOT NULL,
    status_code      VARCHAR(30)     NOT NULL DEFAULT 'received',
    processed_at     DATETIME        NULL,
    created_at       TIMESTAMP       NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY uq_raw_legacy_weather (legacy_weather_id),
    KEY idx_raw_received (received_at),
    CONSTRAINT fk_raw_status FOREIGN KEY (status_code) REFERENCES ingestion_statuses(code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
  COMMENT='Raw ESP32/provider payloads for replay, audit and debugging';

-- Model registry: version is a real entity, not a free-text string.
CREATE TABLE IF NOT EXISTS model_versions (
    id            INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    version       VARCHAR(50) NOT NULL UNIQUE,
    algorithm     VARCHAR(50) NULL,
    features      JSON        NULL,
    classes       JSON        NULL,
    test_accuracy DECIMAL(5,4) NULL,
    trained_at    DATETIME    NULL,
    notes         TEXT        NULL,
    created_at    TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Normalized top-3 alternatives (replaces the JSON array).
CREATE TABLE IF NOT EXISTS recommendation_alternatives (
    recommendation_id BIGINT UNSIGNED NOT NULL,
    `rank`            TINYINT UNSIGNED NOT NULL,
    crop_id           INT UNSIGNED    NOT NULL,
    confidence        DECIMAL(5,4)    NOT NULL,
    PRIMARY KEY (recommendation_id, `rank`),
    CONSTRAINT fk_alt_recommendation FOREIGN KEY (recommendation_id)
        REFERENCES recommendations(id) ON DELETE CASCADE,
    CONSTRAINT fk_alt_crop FOREIGN KEY (crop_id) REFERENCES crops(id),
    CONSTRAINT chk_alt_confidence CHECK (confidence BETWEEN 0 AND 1)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Normalized crop requirement ranges (replaces crops.optimal JSON).
CREATE TABLE IF NOT EXISTS crop_requirements (
    crop_id        INT UNSIGNED NOT NULL,
    parameter_code VARCHAR(50)  NOT NULL,
    min_value      DECIMAL(10,2) NULL,
    max_value      DECIMAL(10,2) NULL,
    unit           VARCHAR(30)  NULL,
    PRIMARY KEY (crop_id, parameter_code),
    CONSTRAINT fk_cropreq_crop FOREIGN KEY (crop_id) REFERENCES crops(id) ON DELETE CASCADE,
    CONSTRAINT fk_cropreq_param FOREIGN KEY (parameter_code) REFERENCES measurement_parameters(code),
    CONSTRAINT chk_cropreq_range CHECK (min_value IS NULL OR max_value IS NULL OR min_value <= max_value)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Normalized quality flags (replaces soil_readings.quality_flags JSON).
CREATE TABLE IF NOT EXISTS reading_quality_flags (
    soil_reading_id BIGINT UNSIGNED NOT NULL,
    flag_code       VARCHAR(100)   NOT NULL,
    notes           VARCHAR(255)   NULL,
    PRIMARY KEY (soil_reading_id, flag_code),
    CONSTRAINT fk_rqf_reading FOREIGN KEY (soil_reading_id) REFERENCES soil_readings(id) ON DELETE CASCADE,
    CONSTRAINT fk_rqf_flag FOREIGN KEY (flag_code) REFERENCES quality_flags(code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Quarantine for invalid readings; they must not reach the model path.
CREATE TABLE IF NOT EXISTS quarantined_readings (
    id               BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    raw_ingestion_id BIGINT UNSIGNED NULL,
    reason           VARCHAR(255)   NOT NULL,
    payload          JSON           NULL,
    created_at       TIMESTAMP      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_quarantine_raw FOREIGN KEY (raw_ingestion_id)
        REFERENCES raw_ingestions(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Failed-login log (supports lockout and forensics).
CREATE TABLE IF NOT EXISTS login_attempts (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id     INT UNSIGNED NULL,
    email       VARCHAR(255) NOT NULL,
    attempted_at DATETIME    NOT NULL,
    ip_address  VARCHAR(45)  NULL,
    success     TINYINT(1)   NOT NULL DEFAULT 0,
    KEY idx_login_email_time (email, attempted_at),
    KEY idx_login_user_time (user_id, attempted_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;


-- =====================================================================
-- PHASE 2/3 — Migrate data into the new structures
-- =====================================================================

-- Quality flags from JSON arrays.
INSERT INTO quality_flags (code, description)
SELECT DISTINCT jt.flag, CONCAT('Migrated flag: ', jt.flag)
FROM soil_readings sr,
     JSON_TABLE(sr.quality_flags, '$[*]' COLUMNS (flag VARCHAR(100) PATH '$')) jt
WHERE sr.quality_flags IS NOT NULL AND jt.flag IS NOT NULL
ON DUPLICATE KEY UPDATE code = VALUES(code);

INSERT INTO reading_quality_flags (soil_reading_id, flag_code)
SELECT DISTINCT sr.id, jt.flag
FROM soil_readings sr,
     JSON_TABLE(sr.quality_flags, '$[*]' COLUMNS (flag VARCHAR(100) PATH '$')) jt
WHERE sr.quality_flags IS NOT NULL AND jt.flag IS NOT NULL;

-- Crop requirement ranges from the known keys of crops.optimal.
INSERT INTO crop_requirements (crop_id, parameter_code, min_value, max_value, unit)
SELECT c.id, 'ph',
       CAST(JSON_EXTRACT(c.optimal, '$.ph[0]') AS DECIMAL(10,2)),
       CAST(JSON_EXTRACT(c.optimal, '$.ph[1]') AS DECIMAL(10,2)), 'pH'
FROM crops c
WHERE JSON_EXTRACT(c.optimal, '$.ph') IS NOT NULL
ON DUPLICATE KEY UPDATE min_value = VALUES(min_value), max_value = VALUES(max_value), unit = VALUES(unit);
-- Repeat for the other supported parameters (add more as needed).
INSERT INTO crop_requirements (crop_id, parameter_code, min_value, max_value, unit)
SELECT c.id, 'temperature',
       CAST(JSON_EXTRACT(c.optimal, '$.temperature[0]') AS DECIMAL(10,2)),
       CAST(JSON_EXTRACT(c.optimal, '$.temperature[1]') AS DECIMAL(10,2)), 'deg C'
FROM crops c
WHERE JSON_EXTRACT(c.optimal, '$.temperature') IS NOT NULL
ON DUPLICATE KEY UPDATE min_value = VALUES(min_value), max_value = VALUES(max_value), unit = VALUES(unit);
INSERT INTO crop_requirements (crop_id, parameter_code, min_value, max_value, unit)
SELECT c.id, 'humidity',
       CAST(JSON_EXTRACT(c.optimal, '$.humidity[0]') AS DECIMAL(10,2)),
       CAST(JSON_EXTRACT(c.optimal, '$.humidity[1]') AS DECIMAL(10,2)), '%'
FROM crops c
WHERE JSON_EXTRACT(c.optimal, '$.humidity') IS NOT NULL
ON DUPLICATE KEY UPDATE min_value = VALUES(min_value), max_value = VALUES(max_value), unit = VALUES(unit);
INSERT INTO crop_requirements (crop_id, parameter_code, min_value, max_value, unit)
SELECT c.id, 'rainfall',
       CAST(JSON_EXTRACT(c.optimal, '$.rainfall[0]') AS DECIMAL(10,2)),
       CAST(JSON_EXTRACT(c.optimal, '$.rainfall[1]') AS DECIMAL(10,2)), 'mm'
FROM crops c
WHERE JSON_EXTRACT(c.optimal, '$.rainfall') IS NOT NULL
ON DUPLICATE KEY UPDATE min_value = VALUES(min_value), max_value = VALUES(max_value), unit = VALUES(unit);

-- Model version registry from the legacy free-text column.
INSERT INTO model_versions (version, algorithm, notes)
SELECT DISTINCT r.model_version, 'unknown (migrated)', 'Migrated from recommendations.model_version'
FROM recommendations r
WHERE r.model_version IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM model_versions mv WHERE mv.version = r.model_version);

-- Raw payloads from existing weather rows.
INSERT INTO raw_ingestions (legacy_weather_id, device_id, received_at, payload, status_code, processed_at)
SELECT w.id, NULL, w.created_at,
       JSON_OBJECT(
           'provider', w.provider,
           'temperature', w.temperature,
           'humidity', w.humidity,
           'rainfall', w.rainfall,
           'provider_payload', w.provider_payload
       ),
       'migrated', w.created_at
FROM weather_readings w;

-- Recommendations: status code, crop FK, model FK, normalized alternatives.
UPDATE recommendations SET status_code = status;

UPDATE recommendations r JOIN model_versions mv ON mv.version = r.model_version
   SET r.model_version_id = mv.id
 WHERE r.model_version IS NOT NULL;

UPDATE recommendations r JOIN crops c ON c.code = r.recommended_crop
   SET r.crop_id = c.id
 WHERE r.status = 'ok';

INSERT INTO recommendation_alternatives (recommendation_id, `rank`, crop_id, confidence)
SELECT r.id, jt.rnk, c.id, jt.conf
FROM recommendations r,
     JSON_TABLE(r.alternatives, '$[*]' COLUMNS (
         rnk  FOR ORDINALITY,
         crop VARCHAR(100) PATH '$.crop',
         conf DECIMAL(5,4)  PATH '$.confidence'
     )) jt
JOIN crops c ON c.code = jt.crop
WHERE r.alternatives IS NOT NULL;


-- =====================================================================
-- PHASE 2/3 — Drop superseded columns/tables and finish constraints
-- =====================================================================

-- soil_readings: rename for clarity, add source FK, raw link, model-ready flag.
ALTER TABLE soil_readings
    DROP CHECK chk_soil_humidity,
    DROP CHECK chk_soil_ph,
    DROP CHECK chk_soil_rainfall;

ALTER TABLE soil_readings
    ADD COLUMN source_code VARCHAR(30) NOT NULL DEFAULT 'sensor' AFTER source,
    CHANGE COLUMN recorded_at observed_at DATETIME NOT NULL
        COMMENT 'UTC observation time from ESP32 payload',
    ADD COLUMN received_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        COMMENT 'UTC time the server received the reading',
    CHANGE COLUMN temperature air_temperature_c DECIMAL(6,2) NULL
        COMMENT 'Air temperature, degrees C (DHT22)',
    CHANGE COLUMN humidity air_humidity_pct DECIMAL(5,2) NULL
        COMMENT 'Relative humidity, percent',
    CHANGE COLUMN rainfall rainfall_input_snapshot DECIMAL(10,2) NULL
        COMMENT 'mm; snapshot of weather rainfall used as the model input',
    ADD COLUMN raw_ingestion_id BIGINT UNSIGNED NULL;

UPDATE soil_readings SET source_code = source;

ALTER TABLE soil_readings
    ADD CONSTRAINT fk_soil_source FOREIGN KEY (source_code) REFERENCES reading_sources(code),
    ADD CONSTRAINT fk_soil_raw FOREIGN KEY (raw_ingestion_id)
        REFERENCES raw_ingestions(id) ON DELETE SET NULL,
    ADD CONSTRAINT chk_soil_air_temp CHECK (
        air_temperature_c IS NULL OR air_temperature_c BETWEEN -20 AND 60
    ),
    ADD CONSTRAINT chk_soil_air_humidity CHECK (
        air_humidity_pct IS NULL OR air_humidity_pct BETWEEN 0 AND 100
    ),
    ADD CONSTRAINT chk_soil_ph_value CHECK (ph IS NULL OR ph BETWEEN 0 AND 14),
    ADD CONSTRAINT chk_soil_rainfall_snapshot CHECK (
        rainfall_input_snapshot IS NULL OR rainfall_input_snapshot >= 0
    ),
    ADD COLUMN is_model_ready TINYINT(1)
        GENERATED ALWAYS AS (
            ph IS NOT NULL AND air_temperature_c IS NOT NULL AND air_humidity_pct IS NOT NULL
        ) STORED,
    ADD KEY idx_soil_model_ready (is_model_ready),
    DROP COLUMN source,
    DROP COLUMN quality_flags;

-- weather_readings: rename, raw link, drop duplicated raw payload.
ALTER TABLE weather_readings
    DROP CHECK chk_weather_humidity,
    DROP CHECK chk_weather_rainfall;

ALTER TABLE weather_readings
    ADD COLUMN source_code VARCHAR(30) NOT NULL DEFAULT 'provider' AFTER source,
    CHANGE COLUMN recorded_at observed_at DATETIME NOT NULL
        COMMENT 'UTC observation time',
    CHANGE COLUMN temperature ambient_temperature_c DECIMAL(6,2) NULL
        COMMENT 'degrees C from weather provider',
    CHANGE COLUMN humidity ambient_humidity_pct DECIMAL(5,2) NULL
        COMMENT 'percent from weather provider',
    ADD COLUMN raw_ingestion_id BIGINT UNSIGNED NULL;

UPDATE weather_readings SET source_code = source;

UPDATE weather_readings w JOIN raw_ingestions ri ON ri.legacy_weather_id = w.id
   SET w.raw_ingestion_id = ri.id;

ALTER TABLE weather_readings
    ADD CONSTRAINT fk_weather_source FOREIGN KEY (source_code) REFERENCES reading_sources(code),
    ADD CONSTRAINT fk_weather_raw FOREIGN KEY (raw_ingestion_id)
        REFERENCES raw_ingestions(id) ON DELETE SET NULL,
    ADD CONSTRAINT chk_weather_ambient_temp CHECK (
        ambient_temperature_c IS NULL OR ambient_temperature_c BETWEEN -20 AND 60
    ),
    ADD CONSTRAINT chk_weather_ambient_humidity CHECK (
        ambient_humidity_pct IS NULL OR ambient_humidity_pct BETWEEN 0 AND 100
    ),
    ADD CONSTRAINT chk_weather_rainfall_value CHECK (rainfall >= 0),
    DROP COLUMN source,
    DROP COLUMN provider_payload;

-- The temporary migration link is no longer needed.
ALTER TABLE raw_ingestions DROP COLUMN legacy_weather_id;

-- recommendations: final constraint pass (status_code was populated earlier).
ALTER TABLE recommendations
    CHANGE COLUMN recommended_crop recommended_label_snapshot VARCHAR(150) NOT NULL
        COMMENT 'Exact model label or the low-confidence sentinel string',
    ADD CONSTRAINT fk_rec_status FOREIGN KEY (status_code) REFERENCES recommendation_statuses(code),
    ADD CONSTRAINT fk_rec_crop FOREIGN KEY (crop_id) REFERENCES crops(id) ON DELETE SET NULL,
    ADD CONSTRAINT fk_rec_model_version FOREIGN KEY (model_version_id)
        REFERENCES model_versions(id) ON DELETE SET NULL,
    ADD KEY idx_rec_crop (crop_id),
    DROP COLUMN status,
    DROP COLUMN alternatives,
    DROP COLUMN model_version;

-- crops: drop the JSON ranges now that crop_requirements holds them.
ALTER TABLE crops DROP COLUMN optimal;

-- system_params: fully replaced by typed app_settings.
DROP TABLE IF EXISTS system_params;


-- =====================================================================
-- PHASE 4 — Least-privilege accounts (template — EDIT THE PASSWORD)
-- =====================================================================
-- Do not run these lines verbatim; create secrets properly and grant only
-- what each role needs. The app must never hold DDL or DELETE privileges on
-- audit_logs, and should not be able to DROP tables.
--
-- CREATE USER 'crop_app'@'localhost' IDENTIFIED BY '<strong-secret>' REQUIRE SSL;
-- GRANT SELECT, INSERT, UPDATE ON crop_recommendation.* TO 'crop_app'@'localhost';
-- GRANT INSERT, SELECT ON crop_recommendation.audit_logs TO 'crop_app'@'localhost';
-- GRANT INSERT, SELECT ON crop_recommendation.login_attempts TO 'crop_app'@'localhost';
--
-- CREATE USER 'crop_migrate'@'localhost' IDENTIFIED BY '<strong-secret>';
-- GRANT ALL PRIVILEGES ON crop_recommendation.* TO 'crop_migrate'@'localhost';
--
-- CREATE USER 'crop_report'@'localhost' IDENTIFIED BY '<strong-secret>';
-- GRANT SELECT ON crop_recommendation.* TO 'crop_report'@'localhost';
--
-- Never delete users directly — deactivate with users.is_active = 0 instead
-- (audit_logs.actor_user_id now uses ON DELETE RESTRICT).


-- =====================================================================
-- VERIFICATION
-- =====================================================================
SELECT 'Migration 002 applied' AS status;

SELECT TABLE_NAME, TABLE_ROWS, ENGINE
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'crop_recommendation'
ORDER BY TABLE_NAME;

SHOW INDEX FROM soil_readings;
SHOW INDEX FROM recommendations;
SHOW INDEX FROM recommendation_alternatives;

-- End of migrations/002_security_normalization.sql
