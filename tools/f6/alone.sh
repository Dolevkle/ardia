set -uo pipefail
bad=0; W=$(mktemp -d)
T="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"
for turn in 1 2 3 4 5; do $T --only=a_dead_helper_costs_no_filter > "$W/log" 2>&1 || bad=1; grep -E "refused filter|^FAIL|[0-9]+ passed|never got ready|^error" "$W/log"; done
echo "## everything"; $T > "$W/log" 2>&1 || bad=1; grep -E "refused filter|^FAIL|[0-9]+ passed|^error" "$W/log"
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-app fmt clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -30; bad=1; }
echo "bad $bad"; exit $bad
