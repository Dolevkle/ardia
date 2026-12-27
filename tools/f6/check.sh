set -uo pipefail
O="$PWD/target/f6-panel"; mkdir -p "$O/out"; bad=0
F="Contents/Frameworks/Chromium Framework.framework"; V=crates/ardia-webkit/src/page/macos/webview.rs
W=$(mktemp -d); tar -xzf "$AGENT_DOWNLOADS/51778169138/agent-check-f6-1798198230-29801/artifact.tgz" -C "$W"
mkdir "$W/engine"; ditto -x -k "$(find "$W" -name after.zip | head -1)" "$W/engine"; E="$(ls -d "$W"/engine/*.app)/$F"
cp "$V" "$W/new.rs"
sed -i '' 's/if !asks || text_panels_exist() {/if !asks || text_panels_exist() || !asks_nothing() {/' "$V"
printf '\nfn asks_nothing() -> bool {\n    false\n}\n' >> "$V"
echo "## native, fix switched off (has to fail)"
cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native > "$W/native.log" 2>&1; code=$?
grep -E "spelling|^FAIL|[0-9]+ passed|^error" "$W/native.log" | grep -v Compiling
if [ $code = 0 ]; then echo "PASSED WITHOUT THE FIX"; bad=1; elif ! grep -qE "[0-9]+ passed, [1-9]" "$W/native.log"; then echo "DID NOT RUN"; tail -20 "$W/native.log"; bad=1; fi
scripts/build-gpui-macos.sh --release --framework "$E" --out "$O/before" > "$W/before.log" 2>&1 || { tail -15 "$W/before.log"; bad=1; }
cp "$W/new.rs" "$V"
scripts/build-gpui-macos.sh --release --framework "$E" --out "$O/after" > "$W/after.log" 2>&1 || { tail -15 "$W/after.log"; bad=1; }
B=$(ls -d "$O"/before/*.app) && rm -r "$B/$F" && ditto -c -k --keepParent "$B" "$O/out/before-without-engine.zip"
ditto -c -k --keepParent "$(ls -d "$O"/after/*.app)" "$O/out/after2.zip"
ls -l "$O/out"; echo "bad $bad"; exit $bad
