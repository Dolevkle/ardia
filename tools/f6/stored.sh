set -uo pipefail
bad=0; W=$(mktemp -d); C=crates/ardia-webkit/src/content_rules/mac/compiling.rs
N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"
for one in "node --test scripts/gpui-invariants.test.mjs" "node apps/browser/src/conventions.test.mjs"; do echo "## $one"; $one > "$W/log" 2>&1 || { bad=1; grep -E "^(✖|not ok)|rror:" "$W/log" | head -12; }; grep -E "^ℹ (pass|fail)" "$W/log"; done
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -50; bad=1; }
cargo test --locked -p ardia-webkit --lib content_rules > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|^error" "$W/log"
for turn in 1 2 3; do $N --only=costs_no_filter > "$W/log" 2>&1 || bad=1; grep -E "costs no|^FAIL|[0-9]+ passed|^error|unknown|no group" "$W/log"; done
for turn in 1 2; do echo "## everything $turn"; $N > "$W/log" 2>&1 || bad=1; grep -E "costs no|^FAIL|[0-9]+ passed|^error" "$W/log"; done
cp "$C" "$W/new.rs"
perl -0pi -e 's/compile_here\(&store, &name, &json, answer\);\n        \}/let _ = (&store, &name, &json);\n            answer(Err(problem));\n        }/' "$C"
cmp -s "$C" "$W/new.rs" && { echo "NOT SWITCHED OFF"; bad=1; }
echo "## fix switched off (has to fail)"
if $N --only=a_list_that_does_not_load_costs_no_filter > "$W/log" 2>&1; then echo "PASSED WITHOUT THE FIX"; bad=1; fi
grep -E "costs no|^FAIL|[0-9]+ passed|^error" "$W/log"
cp "$W/new.rs" "$C"; echo "bad $bad"; exit $bad
