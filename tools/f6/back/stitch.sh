set -euo pipefail
command -v ffmpeg > /dev/null || { sudo apt-get update -qq; sudo apt-get install -y -qq ffmpeg fonts-dejavu-core > /dev/null; }
W=$(mktemp -d); mkdir -p target/film "$W/f"; tar -xzf "$(find "$AGENT_DOWNLOADS" -name '*.tgz' | head -1)" -C "$W"
for side in before after; do ffmpeg -v error -y -i "$(find "$W" -name $side.mov | head -1)" -an -vf "scale=900:-2,fps=30" -c:v libx264 -crf 16 -pix_fmt yuv420p "$W/f/$side.mp4"; done
echo '{"seconds": 13, "captions": [[0, "Page two is open"], [3, "Back, and WebKit loses page one"]]}' > "$W/f/after.json"
python3 tools/f6/quit/stitch.py "$W/f" target/film/back.mp4 "Before: main" "After: this change"
ffmpeg -v error -y -i target/film/back.mp4 -vf "fps=1/2,scale=700:-2,tile=2x3" -frames:v 1 target/film/sheet.png; ls -la target/film
