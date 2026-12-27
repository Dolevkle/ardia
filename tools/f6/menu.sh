set -u
sw_vers -productVersion; W=$(mktemp -d); mkdir "$W/packed" "$W/main" "$W/patched" "$W/engine" "$W/get"
for one in "$AGENT_DOWNLOADS"/*/agent-check-*/artifact.tgz; do tar -xzf "$one" -C "$W/packed"; done
Z=$(find "$W/packed" -name main-app.zip | head -1); [ -n "$Z" ] || { echo "no app"; exit 1; }
ditto -x -k "$Z" "$W/main"; ditto -x -k "$Z" "$W/patched"
K=4bd9554b66a3; U="https://github.com/ardia-browser/ardia/releases/download/engine-$K"
for f in "ArdiaCore-$K.tar.xz" "ArdiaCore-$K.tar.xz.sha256"; do curl -fsSL --retry 3 -o "$W/get/$f" "$U/$f" || { echo "no $f"; exit 1; }; done
(cd "$W/get" && shasum -a 256 -c "ArdiaCore-$K.tar.xz.sha256") || exit 1
tar -xf "$W/get/ArdiaCore-$K.tar.xz" -C "$W/engine"
N=$(find "$W/engine" -maxdepth 4 -name 'Chromium Framework.framework' -type d | head -1); [ -n "$N" ] || { echo "no engine"; exit 1; }
M=$(ls -d "$W"/main/*.app); P=$(ls -d "$W"/patched/*.app); F="Contents/Frameworks/Chromium Framework.framework"
mv "$P/$F" "$W/engine-of-main"; ditto "$N" "$P/$F"
for one in "$M" "$P"; do codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$one" 2>&1 | tail -1; done
clang++ -std=c++20 -fobjc-arc -O1 -dynamiclib -o "$W/probe.dylib" tools/f6/three.mm -framework AppKit || exit 1
for turn in 1 2 3; do
  echo "== before, turn $turn"; F6_ONLY=menu node tools/f6/three.mjs "$M" "$W/probe.dylib" 2>&1
  echo "== after, turn $turn"; F6_ONLY=menu node tools/f6/three.mjs "$P" "$W/probe.dylib" 2>&1
done
exit 0
