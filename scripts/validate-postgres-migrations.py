#!/usr/bin/env python3
"""Parse every Supabase migration with PostgreSQL's parser (pglast).

This catches PostgreSQL statement syntax errors in CI. PL/pgSQL function bodies
are dollar-quoted strings to the outer parser; runtime semantic validation still
requires applying migrations to a disposable Supabase database.
"""
from pathlib import Path
import re
import sys
from pglast import parse_sql

root = Path(__file__).resolve().parents[1] / "supabase" / "migrations"
files = sorted(root.glob("*.sql"))
if not files:
    raise SystemExit("No Supabase migration files found.")
errors = []
for path in files:
    if not re.match(r"^\d{14}_[a-z0-9_]+\.sql$", path.name):
        errors.append(f"{path.name}: invalid migration filename")
    try:
        parse_sql(path.read_text(encoding="utf-8"))
    except Exception as exc:
        errors.append(f"{path.name}: {exc}")
if errors:
    print("PostgreSQL migration validation failed:")
    print("\n".join(errors))
    sys.exit(1)
print(f"PostgreSQL parser validation passed for {len(files)} migrations.")
