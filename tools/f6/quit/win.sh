set -uo pipefail
bad=0; W=third_party/gpui/gpui_windows/src/window.rs
run() { cargo test --locked -p gpui_windows -p gpui_platform --features gpui_windows/test-support --lib -- "$@" > w.log 2>&1; }
told() { grep -E "^test .*(FAILED|gives_the_keyboard)|^test result|panicked|^error" w.log | cut -c1-200; }
run || bad=1; told; grep -q "gives_the_keyboard_to_the_dialog ... ok" w.log || { echo "THE NEW TEST DID NOT PASS"; tail -20 w.log | cut -c1-200; bad=1; }
sed -i 's/if unsafe { IsWindowEnabled(hwnd) }.as_bool() {/if true {/' $W; git diff --quiet -- $W && { echo NOT CHANGED; bad=1; }
echo "## the dialog is passed over (has to fail)"; run gives_the_keyboard && { echo PASSED WHILE BROKEN; bad=1; }; told; grep -q "gives_the_keyboard.*FAILED" w.log || { echo "FAILED FOR ANOTHER REASON"; bad=1; }
git checkout -q -- $W; echo "bad $bad"; exit $bad
