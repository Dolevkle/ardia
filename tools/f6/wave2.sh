set -u
sw_vers -productVersion; W=$(mktemp -d); mkdir "$W/packed" "$W/main" "$W/patched" "$W/engine"
for one in "$AGENT_DOWNLOADS"/*/agent-check-*/artifact.tgz; do tar -xzf "$one" -C "$W/packed"; done
Z=$(find "$W/packed" -name main-app.zip | head -1); [ -n "$Z" ] || { echo "no app"; exit 1; }
ditto -x -k "$Z" "$W/main"; ditto -x -k "$Z" "$W/patched"
D=$(ls -d "$AGENT_DOWNLOADS"/*/engine-dev-mac-arm64 | head -1); (cd "$D" && for f in *.sha256; do shasum -a 256 -c "$f"; done) || exit 1
tar -xf "$(ls "$D"/*.tar.xz | grep -v -e symbols -e source | head -1)" -C "$W/engine"
N=$(find "$W/engine" -maxdepth 4 -name 'Chromium Framework.framework' -type d | head -1); [ -n "$N" ] || { echo "no engine"; exit 1; }
M=$(ls -d "$W"/main/*.app); P=$(ls -d "$W"/patched/*.app); F="Contents/Frameworks/Chromium Framework.framework"
mv "$P/$F" "$W/engine-of-main"; ditto "$N" "$P/$F"
for one in "$M" "$P"; do codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$one" 2>&1 | tail -1; done
clang++ -std=c++20 -fobjc-arc -O1 -dynamiclib -o "$W/probe.dylib" "tools/f6/$1.mm" -framework AppKit || exit 1
for turn in 1 2; do
  echo "== before, turn $turn"; node "tools/f6/$1.mjs" "$M" "$W/probe.dylib" 2>&1
  echo "== after, turn $turn"; node "tools/f6/$1.mjs" "$P" "$W/probe.dylib" 2>&1
done
exit 0
