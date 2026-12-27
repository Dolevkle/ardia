set -uo pipefail
W=$(mktemp -d)
run() { ARDIA_WEBKIT_NATIVE_PART=last perl -e 'alarm shift; exec @ARGV' 150 "$BIN" webkit_native --only=lost_ > "$W/log" 2>&1; }
cargo test --locked -p ardia-app --test macos_harnesses --no-run --message-format=json > "$W/build" 2> "$W/err" || { tail -40 "$W/err"; exit 1; }
BIN=$(python3 -c 'import json,sys
for l in open(sys.argv[1]):
    try: d=json.loads(l)
    except ValueError: continue
    if d.get("executable") and d["target"]["name"]=="macos_harnesses": print(d["executable"])' "$W/build" | tail -1); echo "binary $BIN"
cd crates/ardia-app
for load in idle busy; do
  [ $load = busy ] && for i in $(seq $((2 * $(sysctl -n hw.ncpu)))); do yes > /dev/null & done
  ok=0; no=0; side=0; bad=${bad:-0}
  for i in $(seq 25); do run; if grep -q "^ok   a lost step isn.t repeated after Stop" "$W/log"; then ok=$((ok+1)); else no=$((no+1)); bad=1; echo "-- $load run $i FAILED"; grep -E "^FAIL|after Stop|came=" "$W/log" | tail -14; fi; grep -q "^FAIL.*lost the copy" "$W/log" && side=$((side+1)); [ $i = 1 ] && { echo "-- $load run 1"; grep -E "^ok|^FAIL" "$W/log" | tail -12; }; done
  echo "neighbour failed in $side of 25 runs"; echo "RESULT Stop test after its neighbour, $load: $ok passed, $no failed"
done
pkill yes; exit $bad
