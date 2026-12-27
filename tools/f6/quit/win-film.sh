set -uo pipefail
main_bins=$1; out="$PWD/target/film"; mkdir -p "$out"; T=$(cygpath -u "$RUNNER_TEMP"); D=$(cygpath -u "$AGENT_DOWNLOADS"); export GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
for tool in zstd:zstandard ffmpeg:ffmpeg; do command -v "${tool%%:*}" > /dev/null || choco install -y "${tool##*:}" --no-progress --limit-output > /dev/null; done; export PATH="$PATH:/c/ProgramData/chocolatey/bin"
find "$D" -maxdepth 3 -type f | head -30
engine=$(find "$D" -path '*engine-dev-win-x64*' -type f \( -name '*.zip' -o -name '*.tar.xz' \) ! -name '*symbols*' ! -name '*source*' | head -1); echo "engine: $engine"; mkdir -p "$T/raw"; /c/Windows/System32/tar.exe -xf "$(cygpath -w "$engine")" -C "$(cygpath -w "$T/raw")" || exit 1
new=$(dirname "$(find "$T/raw" -name chrome.dll | head -1)"); ls "$new" | head -12
pwsh -NoProfile -Command "scripts/windows/fetch-engine.ps1 -Cpu x64 -Out '$(cygpath -w "$T/old")'" || exit 1
old=$(dirname "$(find "$T/old" -name chrome.dll | head -1)")
echo '{"before":{"run":'"$main_bins"',"sha":"'"$2"'"},"after":{"run":1,"sha":"'"$3"'"}}' > "$T/plan.json"
bad=0
for side in before after; do
  [ $side = before ] && { bins=$(find "$D/$main_bins" -name 'ardia_app_host.dll.zst' | head -1); from=$old; } || { bins=$(find "$D" -name 'ardia_app_host.dll.zst' ! -path "*$main_bins*" | head -1); from=$new; }
  echo "$side app: $bins"
  zstd -dqf "$bins" -o "$T/$side.dll" || exit 1
  pwsh -NoProfile -Command "scripts/windows/assemble-gpui.ps1 -Engine '$(cygpath -w "$from")' -AppDll '$(cygpath -w "$T/$side.dll")' -LauncherName Ardia.exe -TestBuild -Out '$(cygpath -w "$T/app-$side")'" || exit 1
  cmp "$from/chrome.dll" "$(find "$T/app-$side" -name chrome.dll | head -1)" || { echo "WRONG ENGINE on $side"; exit 1; }
  sha256sum "$(find "$T/app-$side" -name chrome.dll | head -1)" "$T/$side.dll"
done
cmp -s "$old/chrome.dll" "$new/chrome.dll" && { echo "BOTH ENGINES ARE THE SAME"; exit 1; }
for side in before after; do
  pwsh -NoProfile -Command "scripts/windows/film-gpui.ps1 -App '$(cygpath -w "$T/app-$side")' -Plan '$(cygpath -w "$T/plan.json")' -Scenario tools/f6/quit/win-asks.txt -Side $side -Out '$(cygpath -w "$out/film-$side")'" || bad=1
  taskkill //F //IM powershell.exe > /dev/null 2>&1; sleep 2; echo "=== $side"; cut -c1-260 "$out/film-$side/steps.txt"
done
ffmpeg -v error -y -i "$out/film-before/before.mp4" -i "$out/film-after/after.mp4" -filter_complex "[0:v]tpad=stop_mode=clone:stop_duration=60[a];[1:v]tpad=stop_mode=clone:stop_duration=60[b];[a][b]hstack=inputs=2:shortest=0[v]" -map "[v]" -t "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out/film-after/after.mp4" | tr -d '\r')" -c:v libx264 -crf 20 -pix_fmt yuv420p -movflags +faststart "$out/film.mp4" || bad=1
exit $bad
