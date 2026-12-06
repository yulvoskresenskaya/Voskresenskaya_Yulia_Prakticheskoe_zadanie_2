-- FOOD-109. Выполнить от администратора после создания таблиц и процедур.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'inspector') THEN
        CREATE ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
    ELSE
        ALTER ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
    END IF;
END;
$$;

DO $$
BEGIN
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO inspector', current_database());
END;
$$;

GRANT ALL PRIVILEGES ON SCHEMA voskresenskaya_food TO inspector;
GRANT USAGE ON SCHEMA exts, information_schema, pg_catalog TO inspector;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA voskresenskaya_food TO inspector;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA voskresenskaya_food TO inspector;
GRANT EXECUTE ON ALL ROUTINES IN SCHEMA voskresenskaya_food TO inspector;
GRANT EXECUTE ON FUNCTION exts.uuid_generate_v4() TO inspector;

ALTER DEFAULT PRIVILEGES IN SCHEMA voskresenskaya_food
    GRANT ALL PRIVILEGES ON TABLES TO inspector;
ALTER DEFAULT PRIVILEGES IN SCHEMA voskresenskaya_food
    GRANT ALL PRIVILEGES ON SEQUENCES TO inspector;
ALTER DEFAULT PRIVILEGES IN SCHEMA voskresenskaya_food
    GRANT EXECUTE ON ROUTINES TO inspector;

ALTER ROLE inspector SET search_path TO voskresenskaya_food, exts, public;
