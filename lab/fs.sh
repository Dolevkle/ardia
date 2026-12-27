#!/usr/bin/env bash
set -uo pipefail
out=target/fslab; mkdir -p $out
exe=$(cargo test --locked -p ardia-app --test macos_harnesses --no-run --message-format=json 2>$out/build.log | python3 -c 'import json,sys
for l in sys.stdin:
    try: m=json.loads(l)
    except ValueError: continue
    if m.get("executable") and m["target"]["name"]=="macos_harnesses": print(m["executable"])' | tail -1)
[ -x "$exe" ] || { tail -40 $out/build.log; exit 1; }
cd crates/ardia-app
export FS_ONLY=1 CI=1
out=../../$out
one() { "$exe" webkit_exit_teardown > "$out/$1.log" 2>&1; echo "$1 exit $? $SECONDS s: $(grep -c '^ok' "$out/$1.log") ok, $(grep '^FAIL' "$out/$1.log" | cut -c1-60 | tr '\n' ';')"; }
for i in 1 2 3; do one alone-$i; done
for i in 1 2 3 4 5; do for c in a b c; do one three-$i$c & done; wait; done
for n in $(seq 14); do while :; do :; done & done; hogs=$(jobs -p)
for i in 1 2 3; do one cpu-$i; done
kill $hogs; wait 2>/dev/null
for i in 1 2 3; do for s in videos framed-videos last pages; do "$exe" webkit_native $s > $out/native-$i-$s.log 2>&1 & done; "$exe" webkit_tab_stores > $out/stores-$i.log 2>&1 & one native-$i; wait; done
exit 0
