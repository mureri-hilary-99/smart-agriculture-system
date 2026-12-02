-- =====================================================================
-- Smart Agriculture — MySQL query reference for API endpoints 1-18
-- Companion to schema.sql and migrations/002_security_normalization.sql
-- NOTE: references the UPGRADED schema (post-migration 002) column names.
--
-- Source: docs/API_DOCUMENTATION.md, section 3 (endpoint index) and
--         sections 4-5 (implemented/planned contracts).
--..
-- How to read this file:
--   * Endpoints 1-4 need no database access and are listed for completeness.
--   * Each section sets MySQL user variables (@name) to example values so the
--     statements can be pasted into a MySQL client after running schema.sql
--     and then migrations/002_security_normalization.sql.
--   * Application code should replace @name with the driver's parameter
--     placeholder (e.g. %s for PyMySQL, :name for SQLAlchemy text()).
--   * LIMIT/OFFSET examples use literal integers; bind page_size and
--     (page - 1) * page_size as integers in application code.
--   * Timestamps are UTC. Passwords/device keys are stored only as hashes.
--   * Audit inserts now include an actor snapshot (actor_email, actor_role)
--     and a controlled entity_type_code so history survives user changes.
-- =====================================================================

USE crop_recommendation;

-- ---------------------------------------------------------------------
-- Endpoint -> table map (first 18 endpoints)
-- ---------------------------------------------------------------------
--  1 GET  /                          none (service banner)
--  2 GET  /health                    none (liveness)
--  3 POST /api/v1/predict            none (stateless; no persistence)
--  4 GET  /docs,/redoc,/openapi.json none (FastAPI generated)
--  5 POST /api/v1/auth/register      users, counties, audit_logs
--  6 POST /api/v1/auth/login         users, login_attempts, refresh_tokens
--  7 POST /api/v1/auth/refresh       refresh_tokens, users
--  8 GET  /api/v1/auth/me            users, counties
--  9 PATCH /api/v1/users/me          users, counties, audit_logs
-- 10 GET  /api/v1/admin/users        users, counties
-- 11 PATCH /api/v1/admin/users/{id}  users, audit_logs
-- 12 GET  /api/v1/farms              farms, counties
-- 13 POST /api/v1/farms              farms, counties
-- 14 GET  /api/v1/farms/{farm_id}    farms, counties
-- 15 PATCH /api/v1/farms/{farm_id}   farms, counties
-- 16 POST /api/v1/devices/ingestions devices, app_settings, model_versions,
--                                    raw_ingestions, crops, soil_readings,
--                                    weather_readings, recommendations,
--                                    recommendation_alternatives, audit_logs
-- 17 GET  /api/v1/devices            devices, farms
-- 18 POST /api/v1/devices            devices, audit_logs
-- ---------------------------------------------------------------------

-- =====================================================================
-- ENDPOINT 1-4 — NO SQL REQUIRED
-- GET /           -> static JSON banner
-- GET /health     -> static JSON liveness response
-- POST /predict   -> loads model artifact, runs inference, returns result;
--                    deliberately does NOT persist (see API doc 4.3)
-- GET /docs etc.  -> FastAPI generates from /openapi.json
-- =====================================================================


-- =====================================================================
-- 5. POST /api/v1/auth/register  (public; default role = farmer)
-- =====================================================================
SET @email = 'farmer@example.com',
    @password_hash = '$2b$12$examplehashvalueplaceholder0000000000000000000000000000000000',
    @full_name = 'Mary Wanjiku',
    @phone = '+254712345678',
    @location = 'Kakamega',
    @county = 'Kakamega',
    @consent_at = UTC_TIMESTAMP();

-- 5a. Reject duplicate email (409 in the API).
SELECT id, email FROM users WHERE email = @email LIMIT 1;

-- 5b. Resolve the county through the lookup table (seed real counties first).
SET @county_id = (SELECT id FROM counties WHERE name = @county LIMIT 1);
-- If @county_id is NULL, create the county in an admin flow or reject the
-- request — do not reintroduce free-text county values.

-- 5c. Create the account.
INSERT INTO users
    (email, password_hash, full_name, phone, location, county_id,
     role_code, is_active, consent_at)
VALUES
    (@email, @password_hash, @full_name, @phone, @location, @county_id,
     'farmer', 1, @consent_at);
SET @user_id = LAST_INSERT_ID();

-- 5d. Response body: {id, email, full_name, role, created_at}
SELECT u.id, u.email, u.full_name, u.role_code AS role,
       c.name AS county, u.created_at
FROM users u
LEFT JOIN counties c ON c.id = u.county_id
WHERE u.id = @user_id;

-- 5e. Audit the write with an actor snapshot.
INSERT INTO audit_logs
    (actor_user_id, actor_email, actor_role, action, entity_type_code,
     entity_id, metadata)
VALUES
    (@user_id, @email, 'farmer', 'USER_REGISTERED', 'users',
     @user_id, JSON_OBJECT('email', @email, 'county', @county));


-- =====================================================================
-- 6. POST /api/v1/auth/login
-- =====================================================================
SET @email = 'farmer@example.com',
    @ip_address = '192.0.2.10';

-- 6a. Fetch the account. Locked accounts are rejected until locked_until
--     has passed; the password hash is verified in application code.
--     is_active = 0 must also return 401.
SELECT id, email, password_hash, role_code, is_active,
       failed_logins, locked_until
FROM users
WHERE email = @email
  AND is_active = 1
  AND (locked_until IS NULL OR locked_until <= UTC_TIMESTAMP())
LIMIT 1;

SET @user_id = 1;

-- 6b. Record the successful attempt and reset the lockout counters.
INSERT INTO login_attempts
    (user_id, email, attempted_at, ip_address, success)
VALUES
    (@user_id, @email, UTC_TIMESTAMP(), @ip_address, 1);

UPDATE users
SET failed_logins = 0, locked_until = NULL
WHERE id = @user_id;

-- On a FAILED password check, run these instead (threshold example: 5):
-- INSERT INTO login_attempts
--     (user_id, email, attempted_at, ip_address, success)
-- VALUES (@user_id, @email, UTC_TIMESTAMP(), @ip_address, 0);
-- UPDATE users
-- SET failed_logins = failed_logins + 1,
--     locked_until = IF(failed_logins + 1 >= 5,
--                       DATE_ADD(UTC_TIMESTAMP(), INTERVAL 15 MINUTE),
--                       locked_until)
-- WHERE id = @user_id;

-- 6c. Persist the refresh token (hash only; raw value returned once).
SET @refresh_token_hash = REPEAT('a', 64),               -- SHA-256 of raw token
    @refresh_expires_at = DATE_ADD(UTC_TIMESTAMP(), INTERVAL 7 DAY);

INSERT INTO refresh_tokens (user_id, token_hash, expires_at)
VALUES (@user_id, @refresh_token_hash, @refresh_expires_at);

-- 6d. Optional housekeeping purge.
DELETE FROM refresh_tokens
WHERE expires_at < DATE_SUB(UTC_TIMESTAMP(), INTERVAL 30 DAY);


-- =====================================================================
-- 7. POST /api/v1/auth/refresh  (rotate refresh token)
-- =====================================================================
SET @old_token_hash = REPEAT('a', 64),
    @new_token_hash = REPEAT('b', 64),
    @new_expires_at = DATE_ADD(UTC_TIMESTAMP(), INTERVAL 7 DAY);

START TRANSACTION;

-- 7a. Lock the presented token row before validating it. This prevents two
--     concurrent refresh requests from both succeeding (token reuse race).
--     If no row is returned, roll back and answer 401.
SELECT id, user_id INTO @old_token_id, @user_id
FROM refresh_tokens
WHERE token_hash = @old_token_hash
  AND revoked_at IS NULL
  AND expires_at > UTC_TIMESTAMP()
FOR UPDATE;

SELECT is_active INTO @is_active FROM users WHERE id = @user_id;

-- 7b. Issue the replacement so the old row can point to it.
INSERT INTO refresh_tokens (user_id, token_hash, expires_at)
VALUES (@user_id, @new_token_hash, @new_expires_at);
SET @new_token_id = LAST_INSERT_ID();

-- 7c. Revoke the old token (rotation) and commit.
UPDATE refresh_tokens
SET revoked_at = UTC_TIMESTAMP(), replaced_by_id = @new_token_id
WHERE id = @old_token_id;

COMMIT;


-- =====================================================================
-- 8. GET /api/v1/auth/me
-- =====================================================================
SET @user_id = 1;

SELECT u.id, u.full_name, u.email, u.phone, u.location,
       c.name AS county, u.role_code AS role, u.is_active, u.created_at
FROM users u
LEFT JOIN counties c ON c.id = u.county_id
WHERE u.id = @user_id AND u.is_active = 1;


-- =====================================================================
-- 9. PATCH /api/v1/users/me  (cannot change own role)
-- =====================================================================
SET @user_id = 1,
    @full_name = 'Mary Wanjiku-Otieno',
    @phone = '+254712345678',
    @location = 'Mumias',
    @county = 'Kakamega';

SET @county_id = (SELECT id FROM counties WHERE name = @county LIMIT 1);

-- Build the SET clause from the fields actually supplied by the client.
-- COALESCE keeps existing values when a field is omitted.
UPDATE users
SET full_name = COALESCE(@full_name, full_name),
    phone     = COALESCE(@phone, phone),
    location  = COALESCE(@location, location),
    county_id = COALESCE(@county_id, county_id)
WHERE id = @user_id AND is_active = 1;

SELECT u.id, u.full_name, u.email, u.phone, u.location,
       c.name AS county, u.role_code AS role, u.updated_at
FROM users u
LEFT JOIN counties c ON c.id = u.county_id
WHERE u.id = @user_id;

SELECT email, role_code INTO @actor_email, @actor_role
FROM users WHERE id = @user_id;

INSERT INTO audit_logs
    (actor_user_id, actor_email, actor_role, action, entity_type_code,
     entity_id, metadata)
VALUES
    (@user_id, @actor_email, @actor_role, 'USER_UPDATED', 'users',
     @user_id,
     JSON_OBJECT('fields', JSON_ARRAY('full_name', 'phone',
                                      'location', 'county_id')));


-- =====================================================================
-- 10. GET /api/v1/admin/users  (admin only; paginated + filterable)
-- =====================================================================
SET @role_code = NULL,               -- NULL = all roles
    @q = NULL,                       -- NULL = no text search
    @page_size = 50,
    @offset = 0;                     -- (page - 1) * page_size

-- 10a. Total for the Page<User> envelope.
SELECT COUNT(*) AS total
FROM users
WHERE (@role_code IS NULL OR role_code = @role_code)
  AND (@q IS NULL OR email LIKE CONCAT('%', @q, '%')
                   OR full_name LIKE CONCAT('%', @q, '%'));

-- 10b. Page of users (never return password_hash).
SELECT u.id, u.full_name, u.email, u.phone, u.location,
       c.name AS county, u.role_code AS role, u.is_active, u.created_at
FROM users u
LEFT JOIN counties c ON c.id = u.county_id
WHERE (@role_code IS NULL OR u.role_code = @role_code)
  AND (@q IS NULL OR u.email LIKE CONCAT('%', @q, '%')
                   OR u.full_name LIKE CONCAT('%', @q, '%'))
ORDER BY u.created_at DESC
LIMIT 50 OFFSET 0;                   -- bind @page_size and @offset as integers


-- =====================================================================
-- 11. PATCH /api/v1/admin/users/{user_id}  (change role / active status)
-- =====================================================================
SET @admin_id = 1,
    @user_id = 2,
    @new_role_code = 'extension_officer',
    @new_active = 1;

SELECT email, role_code INTO @actor_email, @actor_role
FROM users WHERE id = @admin_id;

-- 11a. Before image for the audit record.
SELECT id, email, role_code, is_active FROM users WHERE id = @user_id;

-- 11b. Prefer deactivation over deletion (audit FKs use ON DELETE RESTRICT).
UPDATE users
SET role_code = COALESCE(@new_role_code, role_code),
    is_active = COALESCE(@new_active, is_active)
WHERE id = @user_id;

-- 11c. Return updated row.
SELECT id, email, role_code, is_active, updated_at
FROM users WHERE id = @user_id;

-- 11d. Audit.
INSERT INTO audit_logs
    (actor_user_id, actor_email, actor_role, action, entity_type_code,
     entity_id, metadata)
VALUES
    (@admin_id, @actor_email, @actor_role, 'USER_ADMIN_UPDATE', 'users',
     @user_id,
     JSON_OBJECT('role_code', @new_role_code, 'is_active', @new_active));


-- =====================================================================
-- 12. GET /api/v1/farms  (farmers see own; admin sees all)
-- =====================================================================
SET @user_id = 1, @is_admin = 0, @page_size = 50, @offset = 0;

SELECT COUNT(*) AS total
FROM farms
WHERE (@is_admin = 1 OR owner_user_id = @user_id);

SELECT f.id, f.owner_user_id, f.name, f.latitude, f.longitude,
       c.name AS county, f.created_at
FROM farms f
LEFT JOIN counties c ON c.id = f.county_id
WHERE (@is_admin = 1 OR f.owner_user_id = @user_id)
ORDER BY f.created_at DESC
LIMIT 50 OFFSET 0;                   -- bind @page_size and @offset


-- =====================================================================
-- 13. POST /api/v1/farms
-- =====================================================================
SET @user_id = 1,
    @farm_name = 'Shamba A',
    @latitude = 0.0512000,
    @longitude = 34.7521000,
    @county = 'Kakamega';

SET @county_id = (SELECT id FROM counties WHERE name = @county LIMIT 1);

INSERT INTO farms (owner_user_id, name, latitude, longitude, county_id)
VALUES (@user_id, @farm_name, @latitude, @longitude, @county_id);
SET @farm_id = LAST_INSERT_ID();

SELECT f.id, f.owner_user_id, f.name, f.latitude, f.longitude,
       c.name AS county, f.created_at
FROM farms f
LEFT JOIN counties c ON c.id = f.county_id
WHERE f.id = @farm_id;


-- =====================================================================
-- 14. GET /api/v1/farms/{farm_id}  (ownership enforced)
-- =====================================================================
SET @farm_id = 1, @user_id = 1, @is_admin = 0;

SELECT f.id, f.owner_user_id, f.name, f.latitude, f.longitude,
       c.name AS county, f.created_at
FROM farms f
LEFT JOIN counties c ON c.id = f.county_id
WHERE f.id = @farm_id
  AND (@is_admin = 1 OR f.owner_user_id = @user_id);


-- =====================================================================
-- 15. PATCH /api/v1/farms/{farm_id}  (ownership enforced)
-- =====================================================================
SET @farm_id = 1, @user_id = 1,
    @farm_name = 'Shamba A (north)',
    @county = 'Kakamega';

SET @county_id = (SELECT id FROM counties WHERE name = @county LIMIT 1);

UPDATE farms
SET name      = COALESCE(@farm_name, name),
    county_id = COALESCE(@county_id, county_id)
    -- latitude/longitude would be added here only when supplied
WHERE id = @farm_id AND owner_user_id = @user_id;

SELECT f.id, f.owner_user_id, f.name, f.latitude, f.longitude,
       c.name AS county
FROM farms f
LEFT JOIN counties c ON c.id = f.county_id
WHERE f.id = @farm_id;


-- =====================================================================
-- 16. POST /api/v1/devices/ingestions  (ESP32 batch upload)
--     Validate -> dedupe -> store raw payload -> persist soil + weather ->
--     infer -> persist recommendation + alternatives -> update device ->
--     return response.
-- =====================================================================
SET @device_key_hash = REPEAT('c', 64),             -- SHA-256 of X-Device-Key
    @observed_at = '2026-11-20 09:30:00',           -- from payload (UTC)
    @n = 90.0000, @p = 40.0000, @k = 40.0000,
    @air_temperature_c = 24.50, @air_humidity_pct = 61.00,
    @ph = 6.70, @rainfall_input_snapshot = 12.50,
    @soil_moisture = 32.50,
    @ambient_temperature_c = 25.00,
    @ambient_humidity_pct = 63.00,
    @weather_rainfall = 12.50,
    @weather_source = 'provider', @provider = 'open-meteo',
    @recommended_crop_label = 'maize', @confidence = 0.8841,
    @alternatives = JSON_ARRAY(
        JSON_OBJECT('crop', 'maize',  'confidence', 0.8841),
        JSON_OBJECT('crop', 'rice',   'confidence', 0.0521),
        JSON_OBJECT('crop', 'cotton', 'confidence', 0.0180)
    ),
    @model_version = 'rf-2026-11-v1';

-- 16a. Authenticate the device and obtain its farm. Revoked devices cannot
--      ingest even if their key hash still matches.
SELECT id, farm_id, status_code
FROM devices
WHERE device_key_hash = @device_key_hash
  AND status_code = 'active'
  AND revoked_at IS NULL
LIMIT 1;
SET @device_id = 1, @farm_id = 1, @user_id = 1;

-- 16b. Idempotency: a retry must not insert a second reading.
SELECT id FROM soil_readings
WHERE device_id = @device_id AND observed_at = @observed_at
LIMIT 1;

-- 16c. Read the typed confidence gate from app_settings (default 0.60).
SELECT min_confidence INTO @min_confidence
FROM app_settings WHERE id = 1;

-- 16d. Confirm the predicted label is in the active catalogue and register
--      the model version so recommendations can store a real FK.
SELECT id, code, name INTO @crop_id, @crop_code, @crop_name
FROM crops
WHERE code = @recommended_crop_label AND is_active = 1
LIMIT 1;

INSERT INTO model_versions (version, algorithm, notes)
VALUES (@model_version, 'random_forest',
        'Registered by the ingestion query reference example')
ON DUPLICATE KEY UPDATE version = version;
SET @model_version_id = (SELECT id FROM model_versions
                         WHERE version = @model_version LIMIT 1);

-- 16e. Atomic write of the ingestion result.
START TRANSACTION;

-- Store the exact payload once, for replay, audit and debugging.
INSERT INTO raw_ingestions
    (device_id, received_at, payload, status_code, processed_at)
VALUES
    (@device_id, UTC_TIMESTAMP(),
     JSON_OBJECT(
         'observed_at', @observed_at,
         'n', @n, 'p', @p, 'k', @k,
         'air_temperature_c', @air_temperature_c,
         'air_humidity_pct', @air_humidity_pct,
         'ph', @ph, 'rainfall', @rainfall_input_snapshot,
         'soil_moisture', @soil_moisture,
         'weather_temperature', @ambient_temperature_c,
         'weather_humidity', @ambient_humidity_pct,
         'weather_rainfall', @weather_rainfall,
         'provider', @provider,
         'alternatives', @alternatives,
         'model_version', @model_version
     ),
     'processed', UTC_TIMESTAMP());
SET @raw_ingestion_id = LAST_INSERT_ID();

INSERT INTO soil_readings
    (farm_id, device_id, observed_at, n, p, k,
     air_temperature_c, air_humidity_pct, ph,
     rainfall_input_snapshot, soil_moisture,
     source_code, is_valid, raw_ingestion_id)
VALUES
    (@farm_id, @device_id, @observed_at, @n, @p, @k,
     @air_temperature_c, @air_humidity_pct, @ph,
     @rainfall_input_snapshot, @soil_moisture,
     'sensor', 1, @raw_ingestion_id);
SET @soil_reading_id = LAST_INSERT_ID();

-- When the provider is unavailable, reuse the last known weather row and
-- set is_stale = 1; the dashboard must display it as out of date.
INSERT INTO weather_readings
    (farm_id, observed_at, ambient_temperature_c, ambient_humidity_pct,
     rainfall, source_code, provider, raw_ingestion_id, is_stale)
VALUES
    (@farm_id, @observed_at, @ambient_temperature_c, @ambient_humidity_pct,
     @weather_rainfall, @weather_source, @provider, @raw_ingestion_id, 0);
SET @weather_reading_id = LAST_INSERT_ID();

SET @status_code = IF(@confidence >= @min_confidence,
                      'ok', 'low_confidence');
SET @crop_id = IF(@confidence >= @min_confidence, @crop_id, NULL);
SET @label_snapshot = IF(@confidence >= @min_confidence,
    @recommended_crop_label,
    'No reliable crop recommendation—collect more local soil and climate data');
SET @advice = IF(@confidence >= @min_confidence, NULL,
    'No reliable crop recommendation—collect more local soil and climate data');

INSERT INTO recommendations
    (farm_id, soil_reading_id, weather_reading_id, requested_by_user_id,
     recommended_label_snapshot, crop_id, confidence, status_code,
     advice, model_version_id)
VALUES
    (@farm_id, @soil_reading_id, @weather_reading_id, @user_id,
     @label_snapshot, @crop_id, @confidence, @status_code,
     @advice, @model_version_id);
SET @recommendation_id = LAST_INSERT_ID();

-- Normalized top-3 alternatives replace the old JSON array.
INSERT INTO recommendation_alternatives
    (recommendation_id, `rank`, crop_id, confidence)
SELECT @recommendation_id, jt.rnk, c.id, jt.conf
FROM JSON_TABLE(@alternatives, '$[*]' COLUMNS (
         rnk  FOR ORDINALITY,
         crop VARCHAR(100) PATH '$.crop',
         conf DECIMAL(5,4)  PATH '$.confidence'
     )) jt
JOIN crops c ON c.code = jt.crop;

UPDATE devices SET last_seen_at = UTC_TIMESTAMP() WHERE id = @device_id;

SELECT email, role_code INTO @actor_email, @actor_role
FROM users WHERE id = @user_id;

INSERT INTO audit_logs
    (actor_user_id, actor_email, actor_role, action, entity_type_code,
     entity_id, metadata)
VALUES
    (@user_id, @actor_email, @actor_role, 'INGESTION_RECORDED',
     'recommendations', @recommendation_id,
     JSON_OBJECT('device_id', @device_id, 'farm_id', @farm_id,
                 'raw_ingestion_id', @raw_ingestion_id));

COMMIT;

-- 16f. Build the 201 response body.
SELECT r.id AS recommendation_id,
       r.recommended_label_snapshot AS recommended_crop,
       c.code AS crop_code,
       r.confidence, r.status_code,
       mv.version AS model_version,
       (SELECT JSON_ARRAYAGG(
                   JSON_OBJECT('crop', c2.code, 'confidence', ra.confidence)
                   ORDER BY ra.`rank`
                )
        FROM recommendation_alternatives ra
        JOIN crops c2 ON c2.id = ra.crop_id
        WHERE ra.recommendation_id = r.id) AS alternatives,
       r.soil_reading_id, r.weather_reading_id,
       s.observed_at, s.ph, s.soil_moisture,
       w.ambient_temperature_c AS weather_temperature,
       w.rainfall AS weather_rainfall,
       w.is_stale
FROM recommendations r
LEFT JOIN crops c ON c.id = r.crop_id
LEFT JOIN model_versions mv ON mv.id = r.model_version_id
JOIN soil_readings    s ON s.id = r.soil_reading_id
JOIN weather_readings w ON w.id = r.weather_reading_id
WHERE r.id = @recommendation_id;

-- 16g. Faulty sensor example: keep the row but flag it in the normalized
--      junction table instead of dropping it or using an unvalidated JSON array.
-- INSERT INTO reading_quality_flags (soil_reading_id, flag_code, notes)
-- VALUES (@soil_reading_id, 'ph_out_of_range', 'Example: pH outside crop range');
-- UPDATE soil_readings SET is_valid = 0 WHERE id = @soil_reading_id;


-- =====================================================================
-- 17. GET /api/v1/devices  (optionally filtered by farm_id)
-- =====================================================================
SET @farm_id = NULL, @user_id = 1, @is_admin = 0;

SELECT d.id, d.farm_id, d.label,
       d.type_code AS type, d.status_code AS status,
       d.last_seen_at, d.revoked_at, d.created_at
FROM devices d
JOIN farms f ON f.id = d.farm_id
WHERE (@farm_id IS NULL OR d.farm_id = @farm_id)
  AND (@is_admin = 1 OR f.owner_user_id = @user_id)
ORDER BY d.id;


-- =====================================================================
-- 18. POST /api/v1/devices  (admin registers node and issues key)
-- =====================================================================
SET @admin_id = 1,
    @farm_id = 1,
    @label = 'esp32-001',
    @type_code = 'esp32',
    @device_key_hash = REPEAT('d', 64);   -- SHA-256 of generated key

INSERT INTO devices (farm_id, label, type_code, device_key_hash, status_code)
VALUES (@farm_id, @label, @type_code, @device_key_hash, 'active');
SET @device_id = LAST_INSERT_ID();

-- Return the raw generated key ONCE in the API response; store only its hash.
SELECT id, farm_id, label, type_code AS type, status_code AS status, created_at
FROM devices WHERE id = @device_id;

SELECT email, role_code INTO @actor_email, @actor_role
FROM users WHERE id = @admin_id;

INSERT INTO audit_logs
    (actor_user_id, actor_email, actor_role, action, entity_type_code,
     entity_id, metadata)
VALUES
    (@admin_id, @actor_email, @actor_role, 'DEVICE_CREATED', 'devices',
     @device_id, JSON_OBJECT('farm_id', @farm_id, 'label', @label,
                             'type_code', @type_code));


-- =====================================================================
-- Seed template — run after model training
-- =====================================================================

-- Migration 002 already seeds: roles, device_types, device_statuses,
-- reading_sources, ingestion_statuses, recommendation_statuses,
-- entity_types and measurement_parameters. Seed your real county list here.
INSERT INTO counties (name) VALUES
    ('Kakamega'), ('Nairobi'), ('Kisumu'), ('Mombasa')
ON DUPLICATE KEY UPDATE name = VALUES(name);

INSERT INTO quality_flags (code, description) VALUES
    ('ph_out_of_range', 'Soil pH outside the crop requirement range'),
    ('temp_out_of_range', 'Air temperature outside the valid sensor range'),
    ('humidity_out_of_range', 'Relative humidity outside 0-100 percent'),
    ('stale_weather', 'Weather reading exceeded the configured stale age')
ON DUPLICATE KEY UPDATE description = VALUES(description);

-- One row per model.classes_ label after training.
INSERT INTO crops (code, name, is_active) VALUES
    ('maize',   'Maize',   1),
    ('rice',    'Rice',    1),
    ('potato',  'Potato',  1),
    ('tomato',  'Tomato',  1),
    ('coffee',  'Coffee',  1)
ON DUPLICATE KEY UPDATE name = VALUES(name);

INSERT INTO model_versions
    (version, algorithm, classes, test_accuracy, trained_at, notes)
VALUES
    ('rf-2026-11-v1', 'random_forest',
     JSON_ARRAY('maize', 'rice', 'potato', 'tomato', 'coffee'),
     0.9123, '2026-11-01 00:00:00',
     'Seed example — replace with the real training report')
ON DUPLICATE KEY UPDATE
    algorithm = VALUES(algorithm),
    classes = VALUES(classes),
    test_accuracy = VALUES(test_accuracy),
    trained_at = VALUES(trained_at);

-- Agronomic ranges now live in crop_requirements, not crops.optimal.
INSERT INTO crop_requirements
    (crop_id, parameter_code, min_value, max_value, unit)
SELECT c.id, 'ph', 5.50, 7.50, 'pH'
FROM crops c WHERE c.code = 'maize'
ON DUPLICATE KEY UPDATE min_value = VALUES(min_value),
                        max_value = VALUES(max_value),
                        unit = VALUES(unit);

-- Verify typed runtime settings (replaces system_params).
SELECT * FROM app_settings WHERE id = 1;

-- The Kenya-specific active crop list needs extension-officer sign-off.


-- =====================================================================
-- Verification / operational checks
-- =====================================================================
SELECT TABLE_NAME, TABLE_ROWS, ENGINE
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'crop_recommendation'
ORDER BY TABLE_NAME;

SELECT CONSTRAINT_NAME, TABLE_NAME, CONSTRAINT_TYPE
FROM information_schema.TABLE_CONSTRAINTS
WHERE TABLE_SCHEMA = 'crop_recommendation'
ORDER BY TABLE_NAME, CONSTRAINT_NAME;

SHOW INDEX FROM soil_readings;
SHOW INDEX FROM weather_readings;
SHOW INDEX FROM recommendations;
SHOW INDEX FROM recommendation_alternatives;
SHOW INDEX FROM raw_ingestions;

-- End of queries.sql
