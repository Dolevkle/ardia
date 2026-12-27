set -uo pipefail
bad=0; W=$(mktemp -d); mv tools/f6 "$W/f6"; git rm -rq --cached tools/f6
check() { local n=$1; shift; "$@" > "$W/$n" 2>&1 && echo "$n ok" || { echo "$n FAILED"; grep -E "^✖|^error|: error|\berror\b.*-->|^  -->.*page/" "$W/$n" | sort -u | head -30 | cut -c1-230; [ "$n" = patterns ] && grep -A3 "^error" "$W/$n" | head -20; [ "$n" = patterns ] || grep -vE "^✔|^pending|^warning" "$W/$n" | tail -40 | cut -c1-230; touch "$W/bad"; }; }
check patterns scripts/lint-patterns.sh & check invariants node --test scripts/gpui-invariants.test.mjs & check conventions node apps/browser/src/conventions.test.mjs & check repo python3 -IB scripts/ci/gpui-tests.test.py --repo-invariants & check parity node scripts/parity-check.mjs & wait
check lint env GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt clippy
unit() { cargo test --locked -p ardia-webkit --lib -- "$@" > "$W/log" 2>&1; }
told() { grep -E "^test .*FAILED|^test result|panicked|^error|^[0-9]+ [0-9]+$|^  (left|right)" "$W/log" | cut -c1-260; }
unit page:: || bad=1; told
harness() { ARDIA_WEBKIT_NATIVE_PART=last perl -e 'alarm shift; exec @ARGV' 900 cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native --only=history_step > "$W/log" 2>&1; }
heard() { grep -E "^ok |^FAIL|came=|after Stop|passed|panicked|^error" "$W/log" | grep -vE "^\s+Compiling|^test " | cut -c1-200 | tail -40; }
harness || bad=1; heard
M=crates/ardia-webkit/src/page/macos
broken() { echo "## $1 (the harness has to fail)"; perl -0pi -e "$3" "$2"; git diff --quiet && { echo NOT CHANGED; bad=1; }; harness && { echo PASSED WHILE BROKEN; bad=1; }; heard; git checkout -q -- crates; }
broken "without going again" $M/lost_steps.rs 's/queue_delegate_step\(delegate, Step::RepeatLost\);//'
broken "a Stop doesn't end the watch" $M/gate.rs 's/    delegate\.ivars\(\)\.lost_step\.borrow_mut\(\)\.ended\(\);\n//'
[ -e "$W/bad" ] && bad=1; echo "bad $bad"; exit $bad
