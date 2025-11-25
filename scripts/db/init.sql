-- =============================================================================
-- HealthTrack AI — PostgreSQL initialization script
-- Runs at container startup (docker-entrypoint-initdb.d)
-- Creates the application database user with least-privilege grants.
-- =============================================================================

-- Create test database for CI
CREATE DATABASE healthtrack_test;

-- Enable required extensions on the main database
\c healthtrack_dev;

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Create a restricted audit-log role (INSERT only on audit_logs)
-- This role is used by the application when writing audit log entries
-- to prevent accidental UPDATE/DELETE of PHI audit records.
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'healthtrack_audit') THEN
    CREATE ROLE healthtrack_audit;
  END IF;
END $$;

-- Note: GRANT statements will be applied after migrations run.
-- See: backend/priv/repo/migrations/XXXXXX_setup_rls.exs (planned)

-- Set timezone for the session
SET timezone = 'UTC';

-- Log that initialization completed
DO $$
BEGIN
  RAISE NOTICE 'HealthTrack AI database initialization complete.';
END $$;
