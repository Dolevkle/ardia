export F6_ONLY="two sites|memory"
set -uo pipefail
sw_vers -productVersion; W=$(mktemp -d); O="$PWD/target/film"; mkdir -p "$O"; bad=0
clang++ -std=c++20 -fobjc-arc -O1 -dynamiclib -o "$W/lose.dylib" tools/f6/back/lose.mm -framework AppKit -framework WebKit -framework QuartzCore || exit 1
for side in after; do
  zip=$(find "$AGENT_DOWNLOADS" -name "$side.zip" | head -1)
  [ -n "$zip" ] || { for t in $(find "$AGENT_DOWNLOADS" -name '*.tgz'); do tar -xzf "$t" -C "$W"; done; zip=$(find "$W" -name "$side.zip" | head -1); }
  mkdir -p "$W/$side"; ditto -x -k "$zip" "$W/$side" || exit 1; A=$(ls -d "$W/$side"/*.app)
  codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$A" 2>&1 | tail -1
  node tools/f6/back/probe.mjs "$side on $(sw_vers -productVersion)" "$A" "$W/lose.dylib" 14 8 2>&1 | tee "$O/$side.txt"; [ "${PIPESTATUS[0]}" = 0 ] || bad=1
done
exit $bad
