set -uo pipefail
sw_vers -productVersion; W=$(mktemp -d); O="$PWD/target/film"; mkdir -p "$O" "$W/app"
curl -sSfL -o "$W/a.zip" https://github.com/ardia-browser/ardia/releases/download/v0.2.53/Ardia-0.2.53.zip || exit 1
ditto -x -k "$W/a.zip" "$W/app"; A=$(ls -d "$W/app"/*.app); codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$A" 2>&1 | tail -1
clang++ -std=c++20 -fobjc-arc -O1 -dynamiclib -o "$W/lose.dylib" tools/f6/back/lose.mm -framework AppKit -framework WebKit || exit 1
node tools/f6/back/probe.mjs "0.2.53 on $(sw_vers -productVersion)" "$A" "$W/lose.dylib" 4 6 | tee "$O/result.txt"; bad=${PIPESTATUS[0]}
grep -c RESULT "$O/result.txt"; exit $bad
