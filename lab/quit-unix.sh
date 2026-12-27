set -uo pipefail
u=https://github.com/ardia-browser/ardia/releases/download/v0.2.53
T=$(mktemp -d "$HOME/quit.XXXX")
if [ "$(uname)" = Darwin ]; then
  curl -fsSL --retry 3 -o "$T/a.dmg" "$u/Ardia-0.2.53.dmg" && mkdir "$T/m" && hdiutil attach -quiet -nobrowse -mountpoint "$T/m" "$T/a.dmg" && cp -R "$T/m/Ardia.app" "$T/Ardia.app"; echo "STEP app $?"
  python3 lab/quit_unix.py "$T/Ardia.app/Contents/MacOS/Ardia"
else
  scripts/linux/apt-install.sh xvfb xauth libgtk-3-0t64 libnss3 libasound2t64 libgbm1 libvulkan1 mesa-vulkan-drivers dbus-x11 > /dev/null 2>&1; echo "STEP packages $?"
  curl -fsSL --retry 3 -o "$T/a.tar.xz" "$u/Ardia-0.2.53-linux-x64.tar.xz" && tar -xJf "$T/a.tar.xz" -C "$T"; echo "STEP app $?"
  find "$T" -maxdepth 3 | head -20
  exe=$(find "$T" -maxdepth 4 -type f -perm -u+x \( -name ardia -o -name Ardia \) | head -1); echo "STEP exe $exe"
  xvfb-run -a -s "-screen 0 1280x800x24" dbus-run-session -- python3 lab/quit_unix.py "$exe"
fi
echo "STEP probe $?"
exit 0
