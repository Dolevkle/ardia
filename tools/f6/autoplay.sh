set -uo pipefail
bad=0; W=$(mktemp -d); limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }; sw_vers -productVersion
if [ "$1" = full ]; then
  GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A14 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
  limit 900 cargo test --locked -p ardia-webkit --lib > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|panicked|^error" "$W/log"
fi
N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"; ONE="$N --only=a_blocked_site_plays"
limit 1500 $ONE > "$W/log" 2>&1 || bad=1; grep -E "blocked (true|false)|on an? (blocked|allowed)|^FAIL|[0-9]+ passed|^error|^skip" "$W/log"
[ "$1" = full ] && { limit 900 $N > "$W/log" 2>&1 || bad=1; grep -E "blocked (true|false)|on an? (blocked|allowed)|^FAIL|[0-9]+ passed|^error" "$W/log"; }
echo "## old code (has to fail)"
perl -0pi -e 's/set_autoplay_guard\(&controller, policy\.autoplay == Some\(Autoplay::Deny\)\)/set_autoplay_guard(&controller, false)/' crates/ardia-webkit/src/site_settings/macos.rs
git diff --quiet -- crates/ardia-webkit && { echo "NOT SWITCHED OFF"; bad=1; }
if limit 1500 $ONE > "$W/log" 2>&1; then echo "PASSED WITHOUT THE FIX"; bad=1; fi
grep -E "blocked (true|false)|on an? (blocked|allowed)|^FAIL|[0-9]+ passed|^error" "$W/log"
echo "bad $bad"; exit $bad
