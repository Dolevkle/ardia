set -uo pipefail
bad=0; W=$(mktemp -d); H=crates/ardia-webkit/src/content_rules/mac/helper.rs; cp "$H" "$W/good.rs"
T="cargo test --locked -p ardia-webkit --lib content_rules"
for turn in 1 2; do $T > "$W/log" 2>&1 || bad=1; grep -E "^test .*(any_byte|every_course|cut_short)|test result|FAILED|panicked|^error" "$W/log"; done; [ $bad = 0 ] || { grep -A14 -E "^error|panicked" "$W/log" | head -60; }
broken() {
  cp "$W/good.rs" "$H"; perl -0pi -e "$2" "$H"; cmp -s "$H" "$W/good.rs" && { echo "NOT BROKEN: $1"; bad=1; return; }
  if perl -e 'alarm shift; exec @ARGV' 240 $T::mac::helper > "$W/log" 2>&1; then echo "NOT CAUGHT: $1"; bad=1
  elif grep -qE "^error(\[|: could not compile)" "$W/log"; then echo "DID NOT COMPILE: $1"; grep -A8 -E "^error" "$W/log" | head -20; bad=1
  else echo "caught: $1: $(grep -E '^test .*FAILED' "$W/log" | sed 's/.*tests:://; s/ \.\.\..*//' | tr '\n' ' ')"; fi
}
broken "the helper only notices the end once it reads" 's/let _ = io::copy\(&mut requests, &mut writer\);\n        ended\(\);/let _ = io::copy(\&mut requests, \&mut writer);\n        drop(writer);\n        std::mem::forget(ended);/'
broken "a failed helper is ended only after the answer" 's/process = None;\n(\s*)Outcome::Ended/Outcome::Ended/'
broken "lists after a failed helper compile in the app" 's/None if available => Outcome::Ended,/None if available => Outcome::Unavailable(json),/'
broken "a refusal cut short counts as a refusal" 's/if from\.take\(size\)\.read_to_string\(&mut text\)\? as u64 != size \{/if from.take(size).read_to_string(\&mut text).is_err() \{/'
cp "$W/good.rs" "$H"
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-webkit fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A12 -E "^error|^Diff" "$W/lint" | head -60; bad=1; }
echo "bad $bad"; exit $bad
