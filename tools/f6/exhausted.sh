set -uo pipefail
bad=0; W=$(mktemp -d)
cargo test --locked -p ardia-content-rules > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|panicked|^error|every_order" "$W/log"
cargo test --locked -p ardia-webkit --lib content_rules > "$W/log" 2>&1 || bad=1; grep -E "test result|FAILED|^error" "$W/log"
cargo clippy --locked -p ardia-webkit -p ardia-content-rules --all-targets --no-deps -- -D warnings > "$W/log" 2>&1 && echo "clippy clean" || { bad=1; grep -A12 -E "^error" "$W/log" | head -50; }
for turn in 1 2 3; do cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native > "$W/log" 2>&1 || bad=1; grep -E "costs no|keep dying|unfinished|^FAIL|[0-9]+ passed|^error" "$W/log"; done
echo "bad $bad"; exit $bad
