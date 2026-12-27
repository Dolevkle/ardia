set -uo pipefail
bad=0; W=$(mktemp -d); C=crates/ardia-webkit/src/content_rules/mac.rs
N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"; O="$N --only=helpers_that_keep_dying"
for one in "node --test scripts/gpui-invariants.test.mjs" "node apps/browser/src/conventions.test.mjs"; do echo "## $one"; $one > "$W/log" 2>&1 || { bad=1; grep -E "^(✖|not ok)|rror:" "$W/log" | head -12; }; grep -E "^ℹ (pass|fail)" "$W/log"; done
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -50; bad=1; }
cargo test --locked -p ardia-webkit --lib content_rules > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|^error" "$W/log"
for turn in 1 2 3; do $O > "$W/log" 2>&1 || bad=1; grep -E "helper|^FAIL|[0-9]+ passed|^error" "$W/log"; done
for turn in 1 2; do echo "## everything $turn"; $N > "$W/log" 2>&1 || bad=1; grep -E "costs no|keep dying|^FAIL|[0-9]+ passed|^error" "$W/log"; done
cp "$C" "$W/new.rs"
perl -0pi -e 's/(fn compile_again\([^{]*\{\n)    compile_finished\(&wanted\);\n/$1/' "$C"
cmp -s "$C" "$W/new.rs" && { echo "NOT SWITCHED OFF"; bad=1; }
echo "## fix switched off (has to fail)"
if $O > "$W/log" 2>&1; then echo "PASSED WITHOUT THE FIX"; bad=1; fi
grep -E "helper|^FAIL|[0-9]+ passed|^error" "$W/log"
cp "$W/new.rs" "$C"; echo "bad $bad"; exit $bad
