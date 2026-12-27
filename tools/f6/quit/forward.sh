set -uo pipefail
sw_vers -productVersion; W=$(mktemp -d); O="$PWD/target/film"; mkdir -p "$O"
ioreg -n Root -d1 | grep -q CGSSessionScreenIsLocked && echo "SCREEN LOCKED"
A="$W/Asker.app/Contents"; mkdir -p "$A/MacOS"
printf '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>dev.f6.asker</string><key>CFBundleExecutable</key><string>Asker</string><key>CFBundleName</key><string>Asker</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>' > "$A/Info.plist"
clang++ -std=c++20 -fobjc-arc -O1 -o "$A/MacOS/Asker" tools/f6/quit/forward.mm -framework AppKit || exit 1
clang++ -std=c++20 -fobjc-arc -O1 -o "$W/look" tools/f6/quit/look.mm -framework AppKit -framework CoreGraphics || exit 1
echo hello > "$W/note.txt"; seen=0
for how in quit poke; do for way in none ignoring new regardless ignoring-regardless sheet-ignoring sheet-new sheet-ignoring-regardless; do
  open -n --env WAY=$way "$W/Asker.app"; sleep 1.2; pid=$(pgrep -n Asker)
  open -e "$W/note.txt"; sleep 1.5; before=$("$W/look" front)
  if [ $how = quit ]; then "$W/look" quit "$pid" > /dev/null; else kill -USR1 "$pid"; fi
  sleep 1.8; echo "$how $way | in front: $before -> $("$W/look" front) | top: $("$W/look" windows | head -2 | tr '\n' ' ')"
  seen=$((seen + 1)); kill -9 "$pid"; sleep 0.3
done; done
[ $seen = 16 ] || exit 1; echo done > "$O/done.txt"
