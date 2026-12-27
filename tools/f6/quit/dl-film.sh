set -uo pipefail
out=$PWD/target/film; work=$HOME/film; mkdir -p "$out/asks" "$work/apps" "$work/pr" "$work/main"; R=https://github.com/ardia-browser/ardia/releases/download
(scripts/linux/apt-install.sh xvfb openbox ffmpeg xdotool xterm tesseract-ocr tesseract-ocr-eng fonts-dejavu-core) > "$work/apt.log" 2>&1 & apt=$!
curl -sSfL -o "$work/a.tar.xz" $R/v0.2.53/Ardia-0.2.53-linux-x64.tar.xz || exit 1
curl -sSfL -o "$work/e.tar.xz" $R/engine-$1/ArdiaCore-$1-linux-x64.tar.xz && tar -xJf "$work/e.tar.xz" -C "$work/main" || exit 1
for packed in $(find "$AGENT_DOWNLOADS" -name artifact.tgz); do tar -xzf "$packed" -C "$work/apps"; done
find "$AGENT_DOWNLOADS" -type f | head -20
engine=$(find "$AGENT_DOWNLOADS" -name '*.tar.xz' ! -name '*symbols*' ! -name '*source*' | head -1); [ -n "$engine" ] || { echo "NO ENGINE FROM THE PR"; exit 1; }
tar -xf "$engine" -C "$work/pr" || exit 1
wait $apt || { tail -20 "$work/apt.log"; exit 1; }
for side in before after; do
  mkdir -p "$work/$side"; tar -xJf "$work/a.tar.xz" -C "$work/$side"; from=$([ $side = before ] && echo main || echo pr); new=0
  main_program=$(find "$work/$from" -type f -name chrome | head -1); lib=$(dirname "$(find "$work/$side" -path '*lib/ardia/libardia_app.so')")
  while IFS= read -r -d '' file; do
    name=$(basename "$file"); [ "$name" = ardia ] && name=chrome; [ "$name" = chrome-sandbox ] && name=chrome_sandbox
    found=$(find "$work/$from" -type f -name "$name" | head -1)
    [ -n "$found" ] && [ "$name" != libardia_app.so ] && cp --remove-destination "$found" "$file" && new=$((new + 1))
  done < <(find "$lib" -type f -print0); echo "$side: $new files from the $from engine"
  chmod +x "$lib/ardia"; [ -n "$main_program" ] && cmp "$main_program" "$lib/ardia" || { echo "WRONG ENGINE on $side"; exit 1; }
  cp --remove-destination "$(find "$work/apps" -name $side.so | head -1)" "$(find "$work/$side" -path '*lib/ardia/libardia_app.so')" || exit 1
done
sha256sum "$work"/{before,after}/*/lib/ardia/{libardia_app.so,ardia}
mkdir -p "$out/letter"
for side in before after; do timeout 200 python3 tools/f6/quit/film.py $side "$work/$side" "$out/asks" tools/f6/quit/asks.txt > "$work/asks-$side.txt" 2>&1 & done; wait
timeout 200 python3 tools/f6/quit/film.py after "$work/after" "$out/letter" tools/f6/quit/letter.txt > "$work/letter-after.txt" 2>&1
bad=0
for one in asks/before asks/after letter/after; do echo "=== $one"; python3 - "$out/$one.json" <<'P' || { tail -15 "$work/${one/\//-}.txt"; tail -12 "$out/$one-app.log"; bad=1; }
import json, sys
for step in json.load(open(sys.argv[1]))["steps"]:
    print(f"{step['at']:6.1f} {step['step']} | {step['did'][:200]}")
P
done
python3 tools/f6/quit/stitch.py "$out/asks" "$out/asks.mp4" "Before: main" "After: this change" || bad=1
exit $bad
