set -uo pipefail
T=$(cygpath -u "$RUNNER_TEMP"); D=$(cygpath -u "$AGENT_DOWNLOADS")
command -v zstd >/dev/null || choco install -y zstandard --no-progress --limit-output | tail -1
export PATH="$PATH:/c/ProgramData/chocolatey/bin"
packed=$(find "$D" -name 'ardia_app_host.dll.zst' | head -1)
zstd -dqf "$packed" -o "$T/ardia_app_host.dll"; echo "STEP app $? $(sha256sum "$T/ardia_app_host.dll" | cut -c1-12)"
pwsh -NoProfile -Command "\$ErrorActionPreference='Stop'; scripts/windows/fetch-engine.ps1 -Cpu x64 -Out '$(cygpath -w "$T/engine")'; scripts/windows/assemble-gpui.ps1 -Engine '$(cygpath -w "$T/engine")' -AppDll '$(cygpath -w "$T/ardia_app_host.dll")' -LauncherName Ardia.exe -TestBuild -Out '$(cygpath -w "$T/app")'" 2>&1 | tail -4; echo "STEP assembled ${PIPESTATUS[0]}"
ls "$T/app" | head -40 | tr '\n' ' '; echo
timeout 2400 python lab/quit_probe.py "$(cygpath -w "$T/app")" "$(cygpath -w "$T/out")" 2>&1
echo "STEP probe $?"
mkdir -p target/quit; cp "$T"/out/*.log "$T"/out/*.trace target/quit/ 2>/dev/null
exit 0
