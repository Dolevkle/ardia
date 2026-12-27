set -uo pipefail
bad=0; W=$(mktemp -d); H=crates/ardia-webkit/src/content_rules/mac/helper.rs
N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"
cargo test --locked -p ardia-webkit --lib content_rules > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|panicked|^error" "$W/log"
for turn in 1 2 3; do $N > "$W/log" 2>&1 || bad=1; grep -E "helper ends|^FAIL|[0-9]+ passed|^error" "$W/log"; done
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -50; bad=1; }
cp tools/f6/old-helper.rs "$H"; echo "## old helper (has to fail)"
if $N --only=a_helper_ends_with_ardia > "$W/log" 2>&1; then echo "PASSED WITHOUT THE FIX"; bad=1; fi
grep -E "helper ends|^FAIL|[0-9]+ passed|^error" "$W/log"; echo "bad $bad"; exit $bad
