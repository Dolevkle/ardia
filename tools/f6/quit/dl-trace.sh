set -uo pipefail
out=$PWD/target/film; work=$HOME/film; mkdir -p "$out" "$work/apps" "$work/pr" "$work/after"; R=https://github.com/ardia-browser/ardia/releases/download
(scripts/linux/apt-install.sh xvfb openbox ffmpeg xdotool xterm tesseract-ocr tesseract-ocr-eng fonts-dejavu-core gdb) > "$work/apt.log" 2>&1 & apt=$!
curl -sSfL -o "$work/a.tar.xz" $R/v0.2.53/Ardia-0.2.53-linux-x64.tar.xz || exit 1
for packed in $(find "$AGENT_DOWNLOADS" -name artifact.tgz); do tar -xzf "$packed" -C "$work/apps"; done
engine=$(find "$AGENT_DOWNLOADS" -name '*.tar.xz' ! -name '*symbols*' ! -name '*source*' | head -1); echo "engine: $engine"; tar -xf "$engine" -C "$work/pr" || exit 1
wait $apt || { tail -20 "$work/apt.log"; exit 1; }
tar -xJf "$work/a.tar.xz" -C "$work/after"
while IFS= read -r -d '' file; do name=$(basename "$file"); found=$(find "$work/pr" -type f -name "$name" | head -1); [ -n "$found" ] && [ "$name" != libardia_app.so ] && cp --remove-destination "$found" "$file"; done < <(find "$work/after" -path '*lib/ardia/*' -type f -print0)
cp --remove-destination "$(find "$work/apps" -name after.so | head -1)" "$(find "$work/after" -path '*lib/ardia/libardia_app.so')" || exit 1
for f in $(find "$work/pr" -type f -size +20M | head -5); do echo "$f $(grep -c 'Quit' <(strings -n 8 "$f" | grep -i 'committed quit') 2>/dev/null) committed-quit strings"; done
export RUST_LOG=info,ardia_app::coordinator=debug,ardia_app::shell=debug,ardia_app::events_pump=debug,ardia_engine=debug
for one in t-quit t-cancel; do timeout 170 python3 tools/f6/quit/film.py $one "$work/after" "$out" tools/f6/quit/$one.txt > "$work/$one.txt" 2>&1 & done; wait
bad=0
for one in t-quit t-cancel; do echo "=== $one"; python3 - "$out/$one.json" <<'P' || { tail -15 "$work/$one.txt"; bad=1; }
import json, sys
for step in json.load(open(sys.argv[1]))["steps"]:
    print(f"{step['at']:6.1f} {step['step']} | {step['did'][:230]}")
P
grep -iE "quit|shut|close|stall|made no progress|app host" "$out/$one-app.log" | grep -vE "cursor|read_command|QueryPointer|clipboard|global shortcut" | tail -25 | cut -c1-260; echo "--- all lines after the question"; grep -vE "cursor|read_command|QueryPointer|clipboard|libEGL|video upscaling|Prometheus" "$out/$one-app.log" | tail -45 | cut -c1-250; done
exit $bad
