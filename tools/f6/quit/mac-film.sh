set -uo pipefail
sw_vers -productVersion; O="$PWD/target/film"; mkdir -p "$O"; W=$(mktemp -d); mkdir "$W/packed"; bad=0
ioreg -n Root -d1 | grep -q CGSSessionScreenIsLocked && echo "SCREEN LOCKED"
tar -xzf "$(find "$AGENT_DOWNLOADS" -name artifact.tgz | head -1)" -C "$W/packed" || exit 1
clang++ -std=c++20 -fobjc-arc -O1 -o "$W/look" tools/f6/quit/look.mm -framework AppKit -framework CoreGraphics || exit 1
for side in before after; do
  mkdir "$W/$side"; ditto -x -k "$(find "$W/packed" -name $side.zip | head -1)" "$W/$side" || exit 1
  A=$(ls -d "$W/$side"/*.app)
  codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$A" 2>&1 | tail -1
  node tools/f6/quit/mac.mjs $side "$A" "$W/look" "$O" 2>&1 || bad=1
done
ls -la "$O"; exit $bad
