set -uo pipefail
out=$PWD/target/pdf-linux; mkdir -p "$out"; w=$RUNNER_TEMP/w; mkdir -p "$w/bins" "$w/home" "$w/data"
scripts/linux/apt-install.sh xvfb xauth ffmpeg openbox xdotool python3-gi gir1.2-gtk-3.0 desktop-file-utils xdg-utils shared-mime-info mupdf dbus-x11 fonts-dejavu-core libvulkan1 mesa-vulkan-drivers libnss3 libasound2t64 libgbm1 libgtk-3-0t64 libglib2.0-bin zstd > "$out/apt.txt" 2>&1 & apt=$!
packages/ardiacore/scripts/fetch-engine.sh --arch linux-x86_64 --nearest --deepen > "$w/engine.path" 2> "$out/engine.txt" || { cat "$out/engine.txt"; exit 1; }
wait $apt || { tail -20 "$out/apt.txt"; exit 1; }
tar -I 'zstd -d -T0' -xf "$(find "$AGENT_DOWNLOADS" -name linux-bins.tar.zst | head -1)" -C "$w/bins"; ls -la "$w/bins"
lib=$(find "$w/bins" -name 'libardia_app_host.so' | head -1); engine=$(tail -1 "$w/engine.path")
git worktree add -q --detach "$w/main" "$1" 2>/dev/null || { git fetch -q --depth=1 origin "$1"; git worktree add -q --detach "$w/main" "$1"; }
for side in before after; do
  tree=$PWD; [ $side = before ] && tree=$w/main
  python3 "$tree/scripts/linux/package.py" --cpu x64 --out "$engine" --app-lib "$lib" --stage-only "$w/$side" --no-ubo-seed --allow-host-glibc > "$out/package-$side.txt" 2>&1 || { tail -8 "$out/package-$side.txt"; exit 1; }
done
export HOME=$w/home XDG_CURRENT_DESKTOP=GNOME ARDIA_DATA_DIR=$w/data ARDIA_OZONE_PLATFORM=x11
python3 film/pdf.py "$w/Quarterly report.pdf"
code=0
for side in before after; do
  echo "== $side"; sudo "$w/$side/install.sh" || exit 1
  grep MimeType /usr/share/applications/ardia.desktop
  timeout 240 dbus-run-session -- xvfb-run -a -s "-screen 0 1280x800x24" python3 film/linux.py $side "$w/Quarterly report.pdf" "$out" || { code=1; echo "$side failed"; }
done
desktop-file-validate /usr/share/applications/ardia.desktop && echo "desktop entry validates"
exit $code
