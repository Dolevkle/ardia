set -uo pipefail
bad=0; W=$(mktemp -d); limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-content-rules,ardia-webkit,ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A14 -E "^error|^Diff" "$W/lint" | head -90; bad=1; }
for turn in 1 2; do limit 600 cargo test --locked -p ardia-content-rules > "$W/log" 2>&1 || bad=1; grep -E "^test .*(saves|turns)|test result|panicked|^error" "$W/log"; done
limit 900 cargo test --locked -p ardia-webkit --lib content_rules > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|panicked|^error" "$W/log"
limit 1500 cargo test --locked -p ardia-app --lib -- counted quit_steps > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|panicked|^error" "$W/log"
[ "$1" = first ] && { echo "bad $bad"; exit $bad; }
for turn in 1; do limit 900 cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native > "$W/log" 2>&1 || bad=1; grep -E "a quit waits|^FAIL|[0-9]+ passed|^error" "$W/log"; done
S=crates/ardia-content-rules/src/saves.rs; cp "$S" "$W/good.rs"
broken() {
  cp "$W/good.rs" "$S"; perl -0pi -e "$2" "$S"; cmp -s "$S" "$W/good.rs" && { echo "NOT BROKEN: $1"; bad=1; return; }
  if limit 240 cargo test --locked -p ardia-content-rules saves > "$W/log" 2>&1; then echo "NOT CAUGHT: $1"; bad=1
  elif grep -qE "^error(\[|: could not compile)" "$W/log"; then echo "DID NOT COMPILE: $1"; grep -A8 -E "^error" "$W/log" | head -20; bad=1
  else echo "caught: $1: $(grep -E '^test saves.*FAILED' "$W/log" | sed 's/.*tests:://; s/ \.\.\..*//' | tr '\n' ' ')"; fi
}
broken "a refused save is not tried again" 's/progress\.refused\.insert\(file, \(same, write\)\);//'
broken "the quit does not wait" 's/if !self\.idle_by\(deadline\) \{\n\s*return Ended::StillSaving;\n\s*\}//'
broken "a newer save leaves the refused older one" 's/let mut progress = self\.0\.progress\(\);\n\s*progress\.refused\.remove\(file\);/let mut progress = self.0.progress();/'
broken "a single save leaves the refused older one" 's/self\.0\.progress\(\)\.refused\.remove\(file\);\n\s*let _ = write/let _ = write/'
broken "a save refused twice counts as saved" 's/true => Ended::Refused,/true => Ended::Saved,/'
cp "$W/good.rs" "$S"; echo "bad $bad"; exit $bad
