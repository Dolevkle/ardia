set -uo pipefail
bad=0; W=$(mktemp -d)
N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"
for turn in 1 2 3 4; do echo "## everything $turn"; $N > "$W/log" 2>&1 || bad=1; grep -E "costs no|keep dying|unfinished|^FAIL|[0-9]+ passed|^error" "$W/log"; done
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-app fmt clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
git apply tools/f6/old.patch || { echo "NOT SWITCHED OFF"; bad=1; }
echo "## old code, everything (only the new test may fail)"
if $N > "$W/log" 2>&1; then echo "PASSED WITHOUT THE FIX"; bad=1; fi
grep -E "unfinished compile|^FAIL|[0-9]+ passed|^error" "$W/log"
echo "bad $bad"; exit $bad
