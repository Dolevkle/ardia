set -uo pipefail
sw_vers -productVersion; O="$PWD/target/film"; mkdir -p "$O"; W=$(mktemp -d)
ioreg -n Root -d1 | grep -q CGSSessionScreenIsLocked && echo "SCREEN LOCKED"
curl -sSfL -o "$W/a.zip" https://github.com/ardia-browser/ardia/releases/download/v0.2.53/Ardia-0.2.53.zip || exit 1
mkdir "$W/before"; ditto -x -k "$W/a.zip" "$W/before" || exit 1
clang++ -std=c++20 -fobjc-arc -O1 -o "$W/look" tools/f6/quit/look.mm -framework AppKit -framework CoreGraphics || exit 1
A=$(ls -d "$W/before"/*.app)
codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$A" 2>&1 | tail -1
node tools/f6/quit/mac.mjs before "$A" "$W/look" "$O"; bad=$?
ls -la "$O"; exit $bad
