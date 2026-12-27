set -u
sw_vers -productVersion; O="$PWD/target/full"; mkdir -p "$O"; W=$(mktemp -d); mkdir "$W/packed" "$W/main" "$W/disk" "$W/release"
ioreg -n Root -d1 | grep -q CGSSessionScreenIsLocked && echo "SCREEN LOCKED"
system_profiler SPDisplaysDataType | grep -E "Resolution|Chipset|UI Looks"
clang++ -std=c++20 -fobjc-arc -O1 -dynamiclib -o "$W/full.dylib" tools/f6/full.mm -framework AppKit -framework QuartzCore || exit 1
curl -sSfL -o "$W/a.dmg" https://github.com/ardia-browser/ardia/releases/download/v0.2.53/Ardia-0.2.53.dmg && hdiutil attach -quiet -nobrowse -readonly -mountpoint "$W/disk" "$W/a.dmg" && ditto "$W/disk/Ardia.app" "$W/release/Ardia.app"; hdiutil detach -quiet "$W/disk"
tar -xzf "$(find "$AGENT_DOWNLOADS" -name artifact.tgz | head -1)" -C "$W/packed" && ditto -x -k "$(find "$W/packed" -name before.zip | head -1)" "$W/main"
export F6_CASES=${1:-bars,bars-webkit,bars-hidden,bars-light,thin,system,small,large}
for side in ${2:-release main}; do
  A=$(ls -d "$W/$side"/*.app)
  codesign --force --sign - --entitlements crates/ardia-app/resources/Ardia.entitlements "$A" 2>&1 | tail -1
  perl -e 'alarm shift; exec @ARGV' 700 node tools/f6/full.mjs $side "$A" "$W/full.dylib" tools/f6/clip.webm "$O" 2>&1
done
if [ "${3:-}" = chrome ]; then defaults write -g AppleShowScrollBars -string Always; perl -e 'alarm shift; exec @ARGV' 150 node tools/f6/chrome-bars.mjs "$O"; fi
ls "$O" | wc -l; exit 0
