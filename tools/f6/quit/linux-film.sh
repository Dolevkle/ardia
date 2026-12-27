set -uo pipefail
out=$PWD/target/film; work=$HOME/film; mkdir -p "$out" "$work/apps" "$work/base"
(scripts/linux/apt-install.sh xvfb openbox ffmpeg xdotool xterm tesseract-ocr tesseract-ocr-eng fonts-dejavu-core) > "$work/apt.log" 2>&1 & apt=$!
curl -sSfL -o "$work/a.tar.xz" https://github.com/ardia-browser/ardia/releases/download/v0.2.53/Ardia-0.2.53-linux-x64.tar.xz || exit 1
for packed in $(find "$AGENT_DOWNLOADS" -name artifact.tgz); do tar -tzf "$packed" | grep "before.so" > /dev/null && tar -xzf "$packed" -C "$work/apps"; done; [ -n "$(find "$work/apps" -name before.so)" ] || exit 1
wait $apt || { tail -20 "$work/apt.log"; exit 1; }
sudo sysctl -qw kernel.apparmor_restrict_unprivileged_userns=0 || true
for side in before after; do
  mkdir -p "$work/$side"; tar -xJf "$work/a.tar.xz" -C "$work/$side"
  cp --remove-destination "$(find "$work/apps" -name $side.so | head -1)" "$(find "$work/$side" -path '*lib/ardia/libardia_app.so')" || exit 1
done
curl -sSfL -o "$work/e.tar.xz" https://github.com/ardia-browser/ardia/releases/download/engine-f1ec6185ca41/ArdiaCore-f1ec6185ca41-linux-x64.tar.xz && mkdir -p "$work/engine" && tar -xJf "$work/e.tar.xz" -C "$work/engine" || exit 1
for side in before after; do
  new=0; while IFS= read -r -d '' file; do
    name=$(basename "$file"); found=$(find "$work/engine" -type f -name "$name" | head -1)
    [ -n "$found" ] && [ "$name" != libardia_app.so ] && cp --remove-destination "$found" "$file" && new=$((new + 1))
  done < <(find "$work/$side" -path '*lib/ardia/*' -type f -print0); echo "$side: $new files from the current engine"
done
find "$work/engine" -maxdepth 3 | head -30
sha256sum "$work"/{before,after}/*/lib/ardia/libardia_app.so
bad=0
for one in letter warned; do
  mkdir -p "$out/$one"
  for side in before after; do timeout 170 python3 tools/f6/quit/film.py $side "$work/$side" "$out/$one" "tools/f6/quit/$one.txt" > "$work/$one-$side.txt" 2>&1 & done; wait
  for side in before after; do
    echo "=== $one $side"
    python3 - "$out/$one/$side.json" <<'P' || { tail -15 "$work/$one-$side.txt"; tail -12 "$out/$one/$side-app.log"; bad=1; }
import json, sys
for step in json.load(open(sys.argv[1]))["steps"]:
    print(f"{step['at']:6.1f} {step['step']} | {step['did'][:200]}")
P
  done
  python3 tools/f6/quit/stitch.py "$out/$one" "$out/$one.mp4" "Before: main" "After: this change" || bad=1
done
mac=$(find "$AGENT_DOWNLOADS" -name '*.tgz' | xargs -I{} sh -c 'tar -tzf {} | grep warn-dock.mov > /dev/null && echo {}' | head -1)
mkdir -p "$work/mac"; tar -xzf "$mac" -C "$work/mac" || bad=1
for one in warn-dock download-cli; do
  mkdir -p "$out/mac-$one"
  for side in before after; do ffmpeg -v error -y -i "$(find "$work/mac" -name $side-$one.mov)" -r 30 -c:v libx264 -crf 14 -pix_fmt yuv420p "$out/mac-$one/$side.mp4" || bad=1; ffprobe -v error -show_entries format=duration -of csv=p=0 "$out/mac-$one/$side.mp4"; done
done
echo '{"seconds":7.5,"captions":[[0,"TextEdit is in front, and Warn before quitting is on"],[3,"Quit from the Dock"]]}' > "$out/mac-warn-dock/after.json"
echo '{"seconds":13,"captions":[[0,"TextEdit is in front, and a download runs in Ardia"],[3,"ardia quit"]]}' > "$out/mac-download-cli/after.json"
for one in warn-dock download-cli; do python3 tools/f6/quit/stitch.py "$out/mac-$one" "$out/mac-$one.mp4" "Before: main" "After: this change" || bad=1; done
ls "$out"/*; exit $bad
