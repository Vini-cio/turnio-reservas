#!/usr/bin/env bash
# Prueba supabase/schema.sql en un PostgreSQL real: lo ejecuta dos veces (es idempotente)
# y después supabase/tests/rules.sql (reglas R1–R8, RLS y permisos) y los datos de la demo
# (supabase/demo.sql).
#
#   npm run test:db                         # levanta un PostgreSQL temporal con Docker
#   DATABASE_URL=postgres://... npm run test:db   # usa uno existente (lo hace la CI)
set -euo pipefail
export PGOPTIONS="-c client_min_messages=warning"  # sin los NOTICE de "already exists"
cd "$(dirname "$0")/.."

run_sql() {
    if [[ -n "${DATABASE_URL:-}" ]]; then
        psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -f "$1"
    else
        docker exec -i -e PGOPTIONS "$container" psql -U postgres -X -q -v ON_ERROR_STOP=1 -f - < "$1"
    fi
}

if [[ -z "${DATABASE_URL:-}" ]]; then
    container="turnio-test-db-$$"
    docker run -d --rm --name "$container" -e POSTGRES_PASSWORD=postgres postgres:17-alpine >/dev/null
    trap 'docker rm -f "$container" >/dev/null' EXIT
    until docker exec "$container" pg_isready -U postgres -q 2>/dev/null; do sleep 1; done
    sleep 1
fi

echo "== stub de Supabase"
run_sql supabase/tests/00_supabase_stub.sql
echo "== schema.sql (1ª vez)"
run_sql supabase/schema.sql
echo "== schema.sql (2ª vez: idempotente)"
run_sql supabase/schema.sql
echo "== tests"
run_sql supabase/tests/rules.sql
echo "== demo.sql (2 veces) y sus tests"
run_sql supabase/tests/demo_users.sql
run_sql supabase/demo.sql
run_sql supabase/demo.sql
run_sql supabase/tests/demo.sql
