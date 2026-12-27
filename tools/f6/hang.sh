set -uo pipefail
bad=0; W=$(mktemp -d)
if [ "$1" = fast ]; then
  GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
  for t in "-p ardia-webkit --lib content_rules" "-p ardia-app --lib counted"; do cargo test --locked $t > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|panicked|^error|^  (left|right)|helper.rs" "$W/log"; done
  for turn in $(seq 1 20); do cargo test --locked -p ardia-webkit --lib content_rules::mac::helper > "$W/log" 2>&1 || { bad=1; tail -20 "$W/log"; }; done; echo "helper tests 20 more times"
else
  N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"
  for turn in 1 2 3; do echo "## everything $turn"; $N > "$W/log" 2>&1 || bad=1; grep -E "costs no|keep dying|unfinished|helper ends|^FAIL|[0-9]+ passed|^error" "$W/log"; done
  git apply tools/f6/old3.patch || { echo "NOT SWITCHED OFF"; bad=1; }
  echo "## old code (has to fail)"
  if $N --only=a_helper_ends_with_ardia > "$W/log" 2>&1; then echo "PASSED WITHOUT THE FIX"; bad=1; fi
  grep -E "helper ends|^FAIL|[0-9]+ passed|^error" "$W/log"
fi
echo "bad $bad"; exit $bad
