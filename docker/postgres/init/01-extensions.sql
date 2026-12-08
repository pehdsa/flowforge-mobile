-- Runs once, only when the pg_data volume is empty (official postgres entrypoint).
-- psql runs it as POSTGRES_USER, connected to POSTGRES_DB (the app database, default `mobileapp`).
-- The postgis image's own 10_postgis.sh runs after this file; IF NOT EXISTS keeps both idempotent.

-- App database: PostGIS for geography(Point,4326), GiST and ST_DWithin/ST_Distance.
CREATE EXTENSION IF NOT EXISTS postgis;

-- Test database for PHPUnit (DB_DATABASE=mobileapp_test). Tests never fall back to SQLite (D12).
-- CREATE DATABASE cannot run in a transaction; psql runs each statement on its own here.
CREATE DATABASE mobileapp_test;

\connect mobileapp_test
CREATE EXTENSION IF NOT EXISTS postgis;
