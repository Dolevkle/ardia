set -uo pipefail
bad=0; W=$(mktemp -d); limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }; sw_vers -productVersion
N="cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native"; ONE="$N --only=a_blocked_site_plays"
show() { grep -E "blocked (true|false)|on an? (blocked|allowed)|^FAIL|[0-9]+ passed|^error|^skip" "$1" | cut -c1-230; }
case $1 in
  lint) GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A14 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
    limit 1200 cargo test --locked -p ardia-webkit --lib > "$W/log" 2>&1 || bad=1; grep -E "^test result|FAILED|panicked|^error" "$W/log" ;;
  native) limit 1800 $N > "$W/log" 2>&1 || bad=1; show "$W/log" ;;
  one) limit 1800 $ONE > "$W/log" 2>&1 || bad=1; show "$W/log" ;;
esac
if [ "$1" != lint ]; then
  echo "## world.js from main (has to fail)"; git fetch -q --depth 1 origin 079521f1414 2>/dev/null; git show 079521f1414:crates/ardia-webkit/assets/webkit/world.js > "$W/old.js" && [ -s "$W/old.js" ] || { echo "NO OLD FILE"; bad=1; }
  cp "$W/old.js" crates/ardia-webkit/assets/webkit/world.js; git diff --quiet -- crates/ardia-webkit && { echo "NOT CHANGED"; bad=1; }
  limit 1500 $ONE > "$W/log" 2>&1 && { echo "PASSED WITHOUT THE FIX"; bad=1; }; show "$W/log"
fi
echo "bad $bad"; exit $bad
