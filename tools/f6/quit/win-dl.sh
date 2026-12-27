set -uo pipefail; [ "$(uname)" = Darwin ] && ONLY_BUILD=1
bad=0; W=$(mktemp -d); mv tools/f6 "$W/f6"; git rm -rq --cached tools/f6
check() { local name=$1; shift; "$@" > "$W/$name" 2>&1 && echo "$name ok" || { echo "$name FAILED"; tail -25 "$W/$name" | cut -c1-240; touch "$W/bad"; }; }
app() { cargo test --locked -p ardia-app --lib -- "$@" > "$W/log" 2>&1; }
layer() { (cd engine/ardiacore-desktop/tests && python3 -m unittest -v -k "$1" -k downloads_question test_desktop_layer) > "$W/log" 2>&1; }
told() { grep -E "^test .*FAILED|^test result|panicked|^error|^Ran|^FAILED|^OK|AssertionError" "$W/log" | cut -c1-200; }
check patterns scripts/lint-patterns.sh & check reach node scripts/lint-render-reach.mjs & check invariants node --test scripts/gpui-invariants.test.mjs & check conventions node apps/browser/src/conventions.test.mjs & check repo python3 -IB scripts/ci/gpui-tests.test.py --repo-invariants & check parity node scripts/parity-check.mjs & wait
[ -n "${ONLY_BUILD:-}" ] && { check lint env GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-app,ardia-engine clippy; app coordinator:: shell:: close_warnings || bad=1; told; [ -e "$W/bad" ] && bad=1; echo "bad $bad"; exit $bad; }
check scope node --test scripts/ci/linux-fixture-scope.test.mjs & check lint env GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-app,ardia-engine lint clippy; wait
app coordinator:: shell:: close_warnings || bad=1; told; layer quit || bad=1; grep -q "test_windows_waits_for_chromiums_downloads_question_unless_the_app_asked.*ok" "$W/log" || { echo "THE WAIT TEST DID NOT RUN"; tail -20 "$W/log"; bad=1; }; check winlayer python3 -m unittest discover -s scripts/windows/engine -p "check_inputs_test.py"; check winparity python3 scripts/windows/engine/desktop_parity_test.py; check wininputs python3 scripts/windows/engine/check_inputs.py; told
broken() { what=$1 file=$2 kind=$3 test=$4; perl -0pi -e "$5" "$file"; git diff --quiet -- "$file" && { echo "## $what: NOT CHANGED"; bad=1; return; }
  echo "## $what (has to fail)"; $kind "$test" && { echo "PASSED WHILE BROKEN"; bad=1; }; told; git checkout -q -- "$file"; }
broken "the app leaves it to the engine" crates/ardia-app/src/coordinator/quit.rs app ardia_asks_about_downloads 's/windowless \|\| !engine_asks/windowless/'
broken "Windows leaves it to the engine" crates/ardia-engine/src/policy.rs app ardia_asks_about_downloads 's{Self::Linux . Self::Windows => false}{Self::Linux => false}; s{Self::Mac . Self::Mock => true}{Self::Mac | Self::Windows | Self::Mock => true}'
broken "an unshown question means yes" crates/ardia-app/src/shell/platform.rs app question_that_cannot_show 's/no_window_is_open,/{ let _ = no_window_is_open; true },/'
broken "Windows keeps the engine prompt" scripts/windows/engine/src/ardia/win/host.cc layer quit 's/QuitAppAfterItAsked\(\);/QuitApp();/'
broken "every quit skips the question" scripts/windows/engine/src/ardia/win/main.cc layer quit 's/void QuitApp\(\) \{\n/void QuitApp() {\n  ardia::SetLinuxQuitAsksAboutDownloads(true);\n/'
broken "the permission outlives a cancelled quit" scripts/windows/engine/src/ardia/win/main.cc layer quit 's/  ardia::SetLinuxQuitAsksAboutDownloads\(false\);\n//'
[ -e "$W/bad" ] && bad=1; echo "bad $bad"; exit $bad
