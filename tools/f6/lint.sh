set -uo pipefail
bad=0; W=$(mktemp -d)
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
cargo test --locked -p ardia-webkit --lib content_rules > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|^error" "$W/log"
echo "bad $bad"; exit $bad
