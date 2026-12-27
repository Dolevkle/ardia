set -uo pipefail
W=$(mktemp -d); mv tools/f6 "$W/f6"; git rm -rq --cached tools/f6; bad=0
check() { local n=$1; shift; "$@" > "$W/$n" 2>&1 && echo "$n ok" || { echo "$n FAILED"; grep -vE "^✔|^pending|^warning" "$W/$n" | tail -40 | cut -c1-230; touch "$W/bad"; }; }
check patterns scripts/lint-patterns.sh & check invariants node --test scripts/gpui-invariants.test.mjs & check conventions node apps/browser/src/conventions.test.mjs & check repo python3 -IB scripts/ci/gpui-tests.test.py --repo-invariants & wait
check lint env GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit fmt clippy
cargo test --locked -p ardia-webkit --lib -- page:: > "$W/log" 2>&1 || bad=1; grep -E "^test .*FAILED|^test result|panicked|^error" "$W/log" | cut -c1-200
[ -e "$W/bad" ] && bad=1; echo "bad $bad"; exit $bad
