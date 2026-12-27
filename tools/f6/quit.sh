set -uo pipefail
bad=0; W=$(mktemp -d)
N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"; O="$N --only=quitting_while"
for one in "node --test scripts/gpui-invariants.test.mjs" "node apps/browser/src/conventions.test.mjs"; do echo "## $one"; $one > "$W/log" 2>&1 || { bad=1; grep -E "^(✖|not ok)|rror:" "$W/log" | head -12; }; grep -E "^ℹ (pass|fail)" "$W/log"; done
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-content-rules,ardia-webkit,ardia-app fmt clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
for t in "-p ardia-content-rules" "-p ardia-webkit --lib content_rules"; do cargo test --locked $t > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|^error" "$W/log"; done
for turn in 1 2 3; do $O > "$W/log" 2>&1 || bad=1; grep -E "unfinished compile|^FAIL|[0-9]+ passed|^error" "$W/log"; done
for turn in 1 2; do echo "## everything $turn"; $N > "$W/log" 2>&1 || bad=1; grep -E "costs no|keep dying|unfinished|^FAIL|[0-9]+ passed|^error" "$W/log"; done
git apply tools/f6/old.patch || { echo "NOT SWITCHED OFF"; bad=1; }
echo "## old code (has to fail)"
if $O > "$W/log" 2>&1; then echo "PASSED WITHOUT THE FIX"; bad=1; fi
grep -E "unfinished compile|^FAIL|[0-9]+ passed|^error" "$W/log"
echo "bad $bad"; exit $bad
