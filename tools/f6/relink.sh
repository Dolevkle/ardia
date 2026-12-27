set -uo pipefail
bad=0; W=$(mktemp -d); limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }; show() { grep -E "^test .*(FAILED|linking_again|linking_an_official|relinks|every_order)|^test result|panicked|^error" "$1" | cut -c1-240; }
A=crates/ardia-app/src/plugins/v3; U=crates/ardia-ui/src/settings
app() { limit 1500 cargo test --locked -p ardia-app --lib -- "$@" > "$W/log" 2>&1; }
ui() { limit 1200 cargo test --locked -p ardia-ui --lib -- "$@" > "$W/log" 2>&1; }
if [ "$1" = tests ]; then
  GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-app,ardia-ui fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A16 -E "^error|^Diff|^warning: unused" "$W/lint" | head -80; bad=1; }
  app plugins::v3:: || bad=1; show "$W/log"; ui settings_ || bad=1; show "$W/log"
  echo "bad $bad"; exit $bad
fi
broken() {
  what=$1 file=$2 kind=$3 test=$4; perl -0pi -e "$5" "$file"
  git diff --quiet -- "$file" && { echo "## $what: NOT CHANGED"; bad=1; return; }
  echo "## $what (has to fail)"; $kind "$test" && { echo "PASSED WHILE BROKEN"; bad=1; }
  grep -q "^test result" "$W/log" || { echo "DID NOT RUN"; bad=1; }; show "$W/log"; git checkout -q -- crates
}
broken "linking on the caller's thread" $A/manager_work.rs app linking_again_never 's/let spawned = crate::counted::thread_under\(\s*"ardia-plugins-v3-relink",\s*crate::counted::token\(\),\s*move \|\| \{/let spawned: std::io::Result<()> = Ok((move || {/; s/let _ = answer\.send\(outcome\);\s*\},\s*\);/let _ = answer.send(outcome);\n            })());/'
broken "linking while Ardia closes" $A/manager_work.rs app linking_again_changes_nothing 's/match worker\.turn_unless_closing\(\)/match Some(())/'
broken "an old press takes back a newer state" $A/programs.rs app every_order 's/if book\.states\.get\(&self\.id\)\.map\(\|\(at, _\)\| \*at\) != Some\(self\.generation\) \{/if self.generation == 0 {/'
broken "a second press while linking" $A/programs.rs app every_order 's/ \|\| matches!\(before, Some\(\(_, LinkState::Linking\)\)\)//'
broken "a good answer clears a newer failure" $U/extras.rs ui linking_an_official 's/linked && undisturbed && view\.extras\.official_failures\.get\(&name\) == retried\.as_ref\(\)/linked \&\& (undisturbed || retried.is_some())/'
echo "bad $bad"; exit $bad
