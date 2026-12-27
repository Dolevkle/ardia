set -uo pipefail
O="$PWD/target/f6-wave2"; mkdir -p "$O/out"
scripts/build-gpui-macos.sh --release --out "$O/app" > "$O/build.log" 2>&1 || { tail -40 "$O/build.log"; exit 1; }
A=$(ls -d "$O"/app/*.app); ls "$A/Contents/Frameworks"; plutil -p "$A/Contents/Info.plist" | grep -iE "engine|version"
ditto -c -k --keepParent "$A" "$O/out/main-app.zip"; ls -l "$O/out"
