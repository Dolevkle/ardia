set -uo pipefail
sw_vers -productVersion; O="$PWD/target/film"; mkdir -p "$O"; W=$(mktemp -d); mkdir "$W/packed"; bad=0
ioreg -n Root -d1 | grep -q CGSSessionScreenIsLocked && echo "SCREEN LOCKED"
tar -xzf "$(find "$AGENT_DOWNLOADS" -name artifact.tgz | head -1)" -C "$W/packed" || exit 1
clang++ -std=c++20 -fobjc-arc -O1 -dynamiclib -o "$W/slide.dylib" tools/f6/slide.mm -framework AppKit -framework WebKit || exit 1
for side in before after; do
  mkdir "$W/$side"; ditto -x -k "$(find "$W/packed" -name $side.zip | head -1)" "$W/$side" || exit 1
  A=$(ls -d "$W/$side"/*.app)
  codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$A" 2>&1 | tail -1
  node tools/f6/film-play.mjs $side "$A" "$W/slide.dylib" tools/f6/clip.webm "$O/$side.mov" 2>&1 || bad=1
done
ls -la "$O"; exit $bad
