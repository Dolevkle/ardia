set -uo pipefail
bad=0; W=$(mktemp -d); T="comes_to_the_front brings_its_question_forward in_the_window_that_asks"
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
show() { grep -E "^test .*(FAILED|comes_to_the_front|question_forward|window_that_asks|keyboard)|^test result|panicked|^error|^  (left|right)" "$1" | cut -c1-240; }
app() { limit 2400 cargo test --locked -p ardia-app --lib -- "$@" > "$W/log" 2>&1; }
if [ "$1" = tests ]; then
  if [ "${LINT:-1}" = 1 ]; then GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A16 -E "^error|^Diff|^warning: unused" "$W/lint" | head -80; bad=1; }; fi
  app coordinator:: shell:: close_warnings events_pump prompts || bad=1; show "$W/log"
  grep -q "^test result" "$W/log" || tail -40 "$W/log"
  echo "bad $bad"; exit $bad
fi
broken() {
  what=$1 file=crates/ardia-app/src/$2; perl -0pi -e "$3" "$file"
  git diff --quiet -- "$file" && { echo "## $what: NOT CHANGED"; bad=1; return; }
  echo "## $what (has to fail)"; app $T && { echo "PASSED WHILE BROKEN"; bad=1; }
  grep -q "^test result" "$W/log" || { echo "DID NOT RUN"; tail -20 "$W/log"; bad=1; }; show "$W/log"; git checkout -q -- crates
}
app $T || bad=1; show "$W/log"
broken "the question is dropped" shell/downloads.rs 's/let last = app\.focused_window\(\)\.filter\(\|_\| !app\.config\(\)\.background\)\?;\s*return app\.gpui_window\(&last\);/return None;/'
broken "Ardia stays behind" shell/downloads.rs 's/Self::focus_window\(window, None, cx\);/let _ = window;/'
broken "a hidden copy comes forward" shell/downloads.rs 's/if app\.config\(\)\.background \{/if false {/'
broken "the asking window is ignored" shell/downloads.rs 's/\.or_else\(\|\| named\.and_then\(\|window\| app\.gpui_window\(window\)\)\)//'
broken "the question's window is forgotten" shell/downloads.rs 's/let asking = question\.quitting\.then\(\|\| self\.quit_asks_in\(shown\)\);/let asking = ();/'
broken "a closing question counts as a quit's" shell/downloads.rs 's/question\.quitting\.then/true.then/'
broken "a question gone with its window counts" coordinator/quit.rs 's/engine\.events\(\)\.has_open_prompt\(key\)/{ let _ = (\&engine, key); true }/'
broken "a later quit shows nothing" coordinator/quit.rs 's/\} else \{\s*self\.show_open_quit_question\(\);\s*\}/}/'
broken "an ending app comes forward" coordinator/quit.rs 's/let open = if attempt\.handed_to_engine \{/let open = if false {/'
broken "the warning stays behind" close_warnings.rs 's/self\.effect\(ShellEffect::ComeForwardToAsk\);//'
echo "bad $bad"; exit $bad
