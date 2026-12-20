#!/usr/bin/env sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

"$ROOT/node_modules/.bin/tsc" --strict --target ES2022 --module commonjs --moduleResolution node \
  --lib ES2022,DOM --outDir "$TMP" src/index.ts src/engine.ts src/knowledge.ts

node - "$TMP/index.js" "$ROOT/../../supabase/migrations/20261220220000_fix_ai_rate_limit.sql" <<'NODE'
const assert = require("node:assert/strict");
const fs = require("node:fs");
const { cors } = require(process.argv[2]);
const migration = fs.readFileSync(process.argv[3], "utf8");

const env = {
  ALLOWED_ORIGINS:
    "https://fixit9ja.org,https://www.fixit9ja.org,https://localhost,capacitor://localhost"
};

for (const origin of [
  "https://fixit9ja.org",
  "https://www.fixit9ja.org",
  "https://localhost",
  "capacitor://localhost"
]) {
  assert.equal(cors(origin, env)["Access-Control-Allow-Origin"], origin);
}

for (const origin of [
  "",
  "https://fixit9ja.org.evil.example",
  "http://fixit9ja.org",
  "https://localhost.evil.example",
  "capacitor://localhost.evil.example",
  "https://evil.example"
]) {
  assert.equal(cors(origin, env)["Access-Control-Allow-Origin"], undefined);
}

const headers = cors("https://fixit9ja.org", env);
assert.equal(headers["Access-Control-Allow-Methods"], "POST, OPTIONS");
assert.equal(headers["Access-Control-Allow-Headers"], "Authorization, Content-Type");
assert.equal(headers["Vary"], "Origin");

assert.match(migration, /security definer/i);
assert.match(migration, /set search_path = ''/i);
assert.match(migration, /owner to postgres/i);
assert.match(migration, /revoke all on function public\.fix_ai_allow_request\(\)\s+from public, anon, authenticated, service_role/i);
assert.match(migration, /grant execute on function public\.fix_ai_allow_request\(\) to authenticated/i);
assert.match(migration, /if v_user_id is null then/i);
assert.match(migration, /pg_catalog\.pg_advisory_xact_lock\(pg_catalog\.hashtext/i);
assert.doesNotMatch(migration, /set search_path = pg_catalog, public/i);

console.log("Fix AI security tests passed: exact CORS allowlist and rate-limit SQL safeguards.");
NODE
