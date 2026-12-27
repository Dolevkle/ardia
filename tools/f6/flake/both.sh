set -uo pipefail
W=$(mktemp -d); only="$1"
run() { ARDIA_WEBKIT_NATIVE_PART=last perl -e 'alarm shift; exec @ARGV' 600 "$BIN" webkit_native --only=lost_ > "$W/log" 2>&1; }
cargo test --locked -p ardia-app --test macos_harnesses --no-run --message-format=json > "$W/build" 2> "$W/err" || { tail -40 "$W/err"; exit 1; }
BIN=$(python3 -c 'import json,sys
for l in open(sys.argv[1]):
    try: d=json.loads(l)
    except ValueError: continue
    if d.get("executable") and d["target"]["name"]=="macos_harnesses": print(d["executable"])' "$W/build" | tail -1); echo "binary $BIN"
cd crates/ardia-app
for load in $only; do
  [ $load = busy ] && for i in $(seq $((2 * $(sysctl -n hw.ncpu)))); do yes > /dev/null & done
  ok=0; no=0; bad=${bad:-0}
  for i in $(seq 25); do if run; then ok=$((ok+1)); else no=$((no+1)); bad=1; echo "-- $load run $i FAILED"; grep -E "^FAIL|after Stop|lost=" "$W/log" | tail -14; fi; [ $i = 1 ] && { echo "-- $load run 1"; grep -E "^ok|^FAIL" "$W/log" | tail -12; }; done
  echo "RESULT new tests, $load: $ok passed, $no failed"
done
pkill yes; exit $bad
