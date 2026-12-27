set -uo pipefail
bad=0; W=$(mktemp -d)
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-ui fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A16 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
ui() { perl -e 'alarm shift; exec @ARGV' 1200 cargo test --locked -p ardia-ui --lib -- "$1" > "$W/log" 2>&1; code=$?; grep -E "^test .*(FAILED|linking_an)|^test result|panicked|^error" "$W/log" | cut -c1-220; return $code; }
ui settings_ || bad=1
echo "## one mark for every press (has to fail)"
perl -0pi -e 's/if view\.extras\.relinking\.get\(&name\) != Some\(&relink\) \{\s*return;\s*\}\s*view\.extras\.relinking\.remove\(&name\);\s*if linked/let _ = relink;\n            if view.extras.relinking.remove(&name).is_some() \&\& linked/' crates/ardia-ui/src/settings/extras.rs
git diff --quiet -- crates && { echo "NOT CHANGED"; bad=1; }
ui linking_an && { echo "PASSED WHILE BROKEN"; bad=1; }; grep -q "^test result" "$W/log" || { echo "DID NOT RUN"; bad=1; }
echo "bad $bad"; exit $bad
