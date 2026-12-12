-- RLS does not protect against TRUNCATE. The current ACLs granted broad table privileges
-- directly to anon/authenticated on many public tables. Preserve SELECT and authenticated
-- DML (still constrained by RLS), but remove anonymous writes and all client TRUNCATE access.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon;

REVOKE TRUNCATE, REFERENCES, TRIGGER
ON ALL TABLES IN SCHEMA public FROM authenticated;

-- Ensure future tables created by the migration owner do not inherit unsafe PUBLIC grants.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM anon;
