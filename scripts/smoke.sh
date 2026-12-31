#!/bin/sh
# smoke.sh — hermetic end-to-end check of bstudio (fake taddctl, museum, ring, bsup in a temp dir).
#   BIN=./target/bstudio scripts/smoke.sh
set -eu

BIN="${BIN:-./target/bstudio}"
case "$BIN" in /*) ;; *) BIN="$(pwd)/$BIN" ;; esac
TMP="${TMPDIR:-/tmp}/bstudio-smoke.$$"
mkdir -p "$TMP/bin" "$TMP/museum/api" "$TMP/museum/data" "$TMP/ring/mail" "$TMP/bsup/units" "$TMP/bsup/state"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }
[ -x "$BIN" ] || fail "no binary at $BIN (build: blood build bstudio.main -o target/bstudio)"

echo "[1] demo deck renders every panel"
"$BIN" demo -o "$TMP/demo.html" | grep -q 'wrote' || fail "demo"
for panel in "TADD // sessions" "TADD // recent blocks" "MUSEUM // archive digests" "BURING // mail ring" "BSUP // units" "repeating-linear-gradient" "blood test"; do
  grep -q "$panel" "$TMP/demo.html" || fail "demo missing: $panel"
done

echo "[2] build reads fake taddctl + museum + ring + bsup"
cat > "$TMP/bin/taddctl" <<'EOF'
#!/bin/sh
case "$*" in
  *list*) printf 'agent\t120x32\talive\tpid=4242\t/bin/bash\tforgessa@deck\tpanes=2\n';;
  *blocks*) printf 'p0-b2\t0\t0\t12ms\techo hi\np0-b1\t0\t1\t8ms\tfalse\n';;
esac
EOF
chmod +x "$TMP/bin/taddctl"
printf '{"entries":[{"id":"a","name":"A"},{"id":"b","name":"B"}]}' > "$TMP/museum/api/entries.json"
printf '{"items":[{"id":1},{"id":2},{"id":3}]}' > "$TMP/museum/data/lost-ideas.json"
printf '{"items":[{"id":1},{"id":2}]}' > "$TMP/museum/data/rfc-graveyard.json"
printf '{"items":[{"id":9}]}' > "$TMP/museum/data/quote-audit.json"
printf '{"id":1}\n{"id":2}\n' > "$TMP/ring/sq.log"
printf '{"id":1,"to":"archivessa","status":"delivered"}\n' > "$TMP/ring/cq.log"
printf '{"id":1}\n{"id":2}\n' > "$TMP/ring/mail/archivessa.jsonl"
printf 'name = "tick"\ncmd = "sleep 30"\nrestart = "always"\ncwd = ""\n' > "$TMP/bsup/units/tick.toml"
printf '{"name":"tick","pid":4242,"status":"running","restarts":1}\n' > "$TMP/bsup/state/tick.json"

PATH="$TMP/bin:$PATH" "$BIN" build --out "$TMP/studio.html" --tadd-sock "$TMP/none.sock" \
  --museum "$TMP/museum" --ring "$TMP/ring" --bsup "$TMP/bsup" > "$TMP/build.txt" || fail "build: $(cat "$TMP/build.txt")"
grep -q 'sessions: 1 · blocks: 2 · museum: 2 · ring sq/cq: 2/1 · units: 1' "$TMP/build.txt" || fail "build summary: $(cat "$TMP/build.txt")"
grep -q '>agent</td>' "$TMP/studio.html" || fail "session row"
grep -q '>4242</td>' "$TMP/studio.html" || fail "pid"
grep -q 'echo hi' "$TMP/studio.html" || fail "block cmd"
grep -q 'class="err">1</td>' "$TMP/studio.html" || fail "failed block exit"
grep -q 'lost-ideas.json' "$TMP/studio.html" || fail "digest row"
grep -q 'quote-audit' "$TMP/studio.html" && fail "audit files must be skipped"
grep -q '1 pending · 1 delivered' "$TMP/studio.html" || fail "ring card"
grep -q 'mailbox archivessa' "$TMP/studio.html" || fail "mailbox row"
grep -q '>tick</td>' "$TMP/studio.html" || fail "unit row"
grep -q 'class="ok">running</td>' "$TMP/studio.html" || fail "unit running"
grep -q "class=\"num\">3<" "$TMP/studio.html" || fail "digest count 3"

echo "[3] missing tadd is reported honestly, not faked"
PATH="$TMP/bin-nope:$PATH" "$BIN" build --out "$TMP/empty.html" --tadd-sock "$TMP/none.sock" \
  --museum "$TMP/nomuseum" --ring "$TMP/noring" --bsup "$TMP/nobsup" > "$TMP/empty.txt" || fail "empty build"
grep -q 'no tadd sessions' "$TMP/empty.html" || fail "empty sessions note"
grep -q 'no blocks yet' "$TMP/empty.html" || fail "empty blocks note"
grep -q 'no bsup units installed' "$TMP/empty.html" || fail "empty units note"
grep -q 'TADD <b>NO LINK</b>' "$TMP/empty.html" || fail "no link badge"

echo "[4] errors are explained"
RC=0
"$BIN" build --limit abc > /dev/null 2> "$TMP/err" || RC=$?
[ "$RC" -eq 2 ] || fail "--limit abc exit $RC, want 2"
grep -q -- '--limit expects a number' "$TMP/err" || fail "limit error: $(cat "$TMP/err")"
RC=0
"$BIN" frobnicate > /dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "unknown command exit $RC, want 2"

echo "SMOKE OK (bstudio: demo, live build from taddctl/museum/ring/bsup, empty state, errors)"
