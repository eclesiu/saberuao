#!/usr/bin/env bash
# Testa migrations e permissões num PostgreSQL local e descartável.
# Requer o PostgreSQL instalado. Não correr como root.
set -euo pipefail
cd "$(dirname "$0")/.."
BIN="${PG_BIN:-$(pg_config --bindir)}"
DIR="$(mktemp -d)"
trap '"$BIN/pg_ctl" -D "$DIR/data" stop -m immediate >/dev/null 2>&1 || true; rm -rf "$DIR"' EXIT
"$BIN/initdb" -D "$DIR/data" -U postgres -E UTF8 --locale=C.UTF-8 >/dev/null
"$BIN/pg_ctl" -D "$DIR/data" -o "-k $DIR -c listen_addresses=''" -l "$DIR/log" -w start >/dev/null
run() { psql -q -X -h "$DIR" -U postgres -d postgres -v ON_ERROR_STOP=1 -f "$1"; }
run supabase/tests/00_local_stub.sql
for f in supabase/migrations/*.sql; do run "$f"; done
run supabase/tests/10_security.sql
echo "TODOS OS TESTES PASSARAM"
