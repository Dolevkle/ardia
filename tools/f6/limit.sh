set -uo pipefail
bad=0; W=$(mktemp -d); H=crates/ardia-webkit/src/content_rules/mac/helper.rs; cp "$H" "$W/good.rs"
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit,ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -50; bad=1; }
T="cargo test --locked -p ardia-webkit --lib content_rules"
for turn in 1 2 3; do limit 600 $T > "$W/log" 2>&1 || bad=1; grep -E "^test .*limit|test result|FAILED|panicked|^error" "$W/log"; done
limit 900 cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native > "$W/log" 2>&1 || bad=1; grep -E "helper ends|^FAIL|[0-9]+ passed|^error" "$W/log"
broken() {
  cp "$W/good.rs" "$H"; perl -0pi -e "$2" "$H"; cmp -s "$H" "$W/good.rs" && { echo "NOT BROKEN: $1"; bad=1; return; }
  if limit 240 $T::mac::helper > "$W/log" 2>&1; then echo "NOT CAUGHT: $1"; bad=1
  elif grep -qE "^error(\[|: could not compile)" "$W/log"; then echo "DID NOT COMPILE: $1"; grep -A8 -E "^error" "$W/log" | head -20; bad=1
  else echo "caught: $1: $(grep -E '^test .*FAILED' "$W/log" | sed 's/.*tests:://; s/ \.\.\..*//' | tr '\n' ' ')"; fi
}
broken "whole milliseconds are cut again" 's/left\.as_nanos\(\)\.div_ceil\(1_000_000\)/left.as_millis()/'
broken "cut milliseconds and no second look" 's/left\.as_nanos\(\)\.div_ceil\(1_000_000\)/left.as_millis()/; s/0 if self\.over\(\) => return/0 => return/; s/\n\s*0 => \{\}//'
broken "writes go on after the limit" 's/if self\.over\(\) \{\n\s*return Err\(ErrorKind::TimedOut\.into\(\)\);\n\s*\}\n\s*self\.wait\(libc::POLLOUT\)/self.wait(libc::POLLOUT)/'
broken "a waiting answer is refused at the limit" 's/self\.wait\(libc::POLLIN\)\?;/if self.over() { return Err(ErrorKind::TimedOut.into()); }\n        self.wait(libc::POLLIN)?;/'
cp "$W/good.rs" "$H"; echo "bad $bad"; exit $bad
