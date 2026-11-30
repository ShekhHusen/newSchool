#!/usr/bin/env bash
# Run every `pnpm db:test` file on a throwaway local PostgreSQL whose clock says a chosen
# Kathmandu time (libfaketime). Local only: never touches a Supabase project, and it is
# not part of `pnpm db:test`.
#
#   scripts/db-test-at.sh "2027-04-14 00:10"      # Kathmandu wall-clock time
#   scripts/db-test-at.sh "2027-04-13 23:50" student_attendance leave_applications
#   scripts/db-test-at.sh "2027-04-14 00:10" path/to/scratch.sql   # any extra .sql file
#
# Needs: PostgreSQL 16+ server binaries (initdb, pg_ctl) and libfaketime
# (`apt-get install faketime`). Every test file starts at exactly the given time: the
# fake offset is set again before each file, so a long run never drifts over midnight.
# Exit code 0 only when every selected file passes.
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: $0 \"YYYY-MM-DD HH:MM[:SS]\" (Asia/Kathmandu) [test-name ...]" >&2
  exit 2
fi

AT_LOCAL="$1"
shift
ONLY=("$@")

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PG_BIN="${PG_BIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}"
FAKETIME_LIB="${FAKETIME_LIB:-$( (ls /usr/lib/*/faketime/libfaketime.so.1 /usr/lib/faketime/libfaketime.so.1 2>/dev/null || true) | head -1)}"
PORT="${DB_TEST_AT_PORT:-54329}"

[[ -x "$PG_BIN/initdb" ]] || { echo "initdb not found (set PG_BIN)" >&2; exit 2; }
[[ -n "$FAKETIME_LIB" && -f "$FAKETIME_LIB" ]] || { echo "libfaketime not found (apt-get install faketime)" >&2; exit 2; }

TARGET_EPOCH="$(TZ=Asia/Kathmandu date -d "$AT_LOCAL" +%s)" || { echo "bad time: $AT_LOCAL" >&2; exit 2; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/db-test-at.XXXXXX")"
DATA="$WORK/data"
OFFSET_FILE="$WORK/faketime"
LOG="$WORK/postgres.log"

# The server refuses to run as root; use the postgres OS user when we are root.
RUN_AS=()
if [[ "$(id -u)" -eq 0 ]]; then
  RUN_AS=(runuser -u postgres --)
  chown postgres "$WORK"
  chmod 755 "$WORK"
fi

set_clock() {
  # libfaketime re-reads this file (no cache), so every new statement sees the new offset.
  echo "+$((TARGET_EPOCH - $(date +%s)))s" > "$OFFSET_FILE"
  chmod 644 "$OFFSET_FILE"
}

cleanup() {
  "${RUN_AS[@]}" "$PG_BIN/pg_ctl" -D "$DATA" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

"${RUN_AS[@]}" "$PG_BIN/initdb" -D "$DATA" -U postgres -A trust --no-sync >/dev/null
set_clock
# UTC server zone, as on hosted Supabase; the app code works in Asia/Kathmandu itself.
"${RUN_AS[@]}" env \
  LD_PRELOAD="$FAKETIME_LIB" \
  FAKETIME_TIMESTAMP_FILE="$OFFSET_FILE" \
  FAKETIME_NO_CACHE=1 \
  FAKETIME_DONT_FAKE_MONOTONIC=1 \
  "$PG_BIN/pg_ctl" -D "$DATA" -l "$LOG" -w \
  -o "-p $PORT -k $WORK -c listen_addresses='' -c timezone=UTC -c fsync=off" start >/dev/null

PSQL=(psql -X -q -v ON_ERROR_STOP=1 -h "$WORK" -p "$PORT" -U postgres -d postgres)

run_file() {
  "${PSQL[@]}" -f "$1" >"$WORK/out" 2>&1
}

echo "DB clock: $("${PSQL[@]}" -Atc "select to_char(now() at time zone 'Asia/Kathmandu', 'YYYY-MM-DD HH24:MI') || ' Kathmandu'")"

echo "Setup: shim, migrations, seed"
run_file "$ROOT/supabase/tests/support/local-auth-shim.sql" || { cat "$WORK/out"; exit 1; }
for migration in "$ROOT"/supabase/migrations/*.sql; do
  set_clock
  run_file "$migration" || { echo "migration failed: $(basename "$migration")"; tail -5 "$WORK/out"; exit 1; }
done
run_file "$ROOT/supabase/seed.sql" || { echo "seed failed"; tail -5 "$WORK/out"; exit 1; }

# The same files, in the same order, as `pnpm db:test`.
mapfile -t FILES < <(node -e '
  const s = require(process.argv[1]).scripts["db:test"];
  for (const m of s.matchAll(/-f (\S+\.sql)/g)) console.log(m[1]);
' "$ROOT/package.json")

# A selected name that ends in .sql is run as a file of its own (after the list).
EXTRA=()
for name in "${ONLY[@]}"; do
  [[ "$name" == *.sql ]] && EXTRA+=("$(realpath "$name")")
done

passed=0
failed=0
for file in "${FILES[@]/#/$ROOT/}" "${EXTRA[@]}"; do
  name="$(basename "$file" .sql)"
  if [[ "$file" == "$ROOT/"* && ${#ONLY[@]} -gt 0 && ! " ${ONLY[*]} " =~ " $name " ]]; then
    continue
  fi
  set_clock
  if run_file "$file"; then
    passed=$((passed + 1))
  else
    failed=$((failed + 1))
    echo "FAIL $name: $(grep -m1 -E 'FAIL|ERROR' "$WORK/out" | cut -c1-300)"
  fi
  # Notices of an extra file are shown, so a scratch query can print what it finds.
  [[ "$file" != "$ROOT/"* ]] && grep -E 'NOTICE|^ ' "$WORK/out" | cut -c1-400 || true
done

total=$((passed + failed))
echo "$AT_LOCAL Kathmandu: $passed/$total passed"
[[ $failed -eq 0 ]]
