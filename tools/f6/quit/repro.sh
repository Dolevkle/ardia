set -uo pipefail
out=$PWD/target/film; work=$HOME/film; mkdir -p "$out" "$work/app"
(scripts/linux/apt-install.sh xvfb openbox ffmpeg xdotool xterm tesseract-ocr tesseract-ocr-eng fonts-dejavu-core) > "$work/apt.log" 2>&1 & apt=$!
curl -sSfL -o "$work/a.tar.xz" https://github.com/ardia-browser/ardia/releases/download/v0.2.53/Ardia-0.2.53-linux-x64.tar.xz || exit 1
tar -xJf "$work/a.tar.xz" -C "$work/app"; wait $apt || { tail -20 "$work/apt.log"; exit 1; }
sudo sysctl -qw kernel.apparmor_restrict_unprivileged_userns=0 || true
export RUST_LOG=info,ardia_app=debug,ardia_engine=debug
for one in ${SCENARIOS:-plain ours other key}; do
  timeout 150 python3 tools/f6/quit/film.py "$one" "$work/app" "$out" "tools/f6/quit/$one.txt" > "$work/$one.txt" 2>&1; echo "=== $one exit $?"
  python3 - "$out/$one.json" <<'P' || tail -15 "$work/$one.txt"
import json, sys
for step in json.load(open(sys.argv[1]))["steps"]:
    print(f"{step['at']:6.1f} {step['step']} | {step['did'][:330]}")
P
  echo "--- its log"; grep -iE "quit|download|asking|question|clos|confirm|willShut" "$out/$one-app.log" | grep -v cursor | cut -c1-240 | tail -40
done
ls "$out"; ls "$out"/*.mp4 > /dev/null || { echo "NOTHING FILMED"; exit 1; }
