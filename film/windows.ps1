param([string]$Base)
$ErrorActionPreference = "Stop"
$out = Join-Path $PWD "target\pdf-windows"; New-Item -ItemType Directory -Force $out | Out-Null
$tmp = $env:RUNNER_TEMP
$ff = Join-Path $tmp "tools"
Invoke-WebRequest -UseBasicParsing "https://github.com/GyanD/codexffmpeg/releases/download/9.1/ffmpeg-9.1-essentials_build.7z" -OutFile "$tmp\ffmpeg.7z"
if ((Get-FileHash "$tmp\ffmpeg.7z").Hash -ne "835b9a733445ba7a56a37a26cf7bde84e2f3ce7da2a8ec984276bb2abb1b922c") { throw "ffmpeg hash" }
7z e -y -bso0 "-o$ff" "$tmp\ffmpeg.7z" "*/bin/ffmpeg.exe"; $env:PATH = "$ff;$env:PATH"
if (-not (Get-Command zstd -ErrorAction SilentlyContinue)) { choco install -y zstandard --no-progress --limit-output | Out-Null }
$bins = Split-Path (Get-ChildItem $env:AGENT_DOWNLOADS -Recurse -Filter "ardia_app_host.dll.zst" | Select-Object -First 1).FullName
Get-ChildItem $bins | ForEach-Object { Write-Host $_.Name $_.Length }
zstd -dqf "$bins\ardia_app_host.dll.zst" -o "$tmp\ardia_app_host.dll"
scripts/windows/fetch-engine.ps1 -Cpu x64 -Out "$tmp\engine"
if (Test-Path "$bins\ardia-update-verify.exe.zst") { zstd -dqf "$bins\ardia-update-verify.exe.zst" -o "$tmp\ardia-update-verify.exe" } else { Copy-Item "$bins\ardia-update-verify.exe" $tmp }
scripts/windows/assemble-gpui.ps1 -Engine "$tmp\engine" -AppDll "$tmp\ardia_app_host.dll" -UpdateVerify "$tmp\ardia-update-verify.exe" -Out "$tmp\app" -Shippable -Version 0.2.53 -Build 1
git cat-file -e "$Base^{commit}" 2>$null; if ($LASTEXITCODE -ne 0) { git fetch -q --depth=1 origin $Base }
git worktree add -q --detach "$tmp\main" $Base
python film/pdf.py "$tmp\Quarterly report.pdf"
$pdf = "$tmp\Quarterly report.pdf"
$data = Join-Path $env:LOCALAPPDATA "Ardia"; New-Item -ItemType Directory -Force $data | Out-Null
Set-Content "$data\onboarding.json" '{"version":1,"completedAt":1}'; Set-Content "$data\telemetry.json" '{"sharing":false,"installId":null,"decidedAt":1,"askDoneAt":1}'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @"
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class Shell {
  [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)] static extern void SHAssocEnumHandlers(string extra, int filter, out IEnumAssocHandlers all);
  [ComImport, Guid("973810ae-9599-4b88-9e4d-6ee98c9552da"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IEnumAssocHandlers { [PreserveSig] int Next(uint count, out IAssocHandler handler, out uint fetched); }
  [ComImport, Guid("F04061AC-1659-4a3f-A954-775AA57FC083"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IAssocHandler { void GetName([MarshalAs(UnmanagedType.LPWStr)] out string name); void GetUIName([MarshalAs(UnmanagedType.LPWStr)] out string name); }
  public static List<string> Handlers(string type) { IEnumAssocHandlers all; SHAssocEnumHandlers(type, 0, out all); var names = new List<string>(); IAssocHandler one; uint got; while (all.Next(1, out one, out got) == 0 && got == 1) { string name; one.GetUIName(out name); names.Add(name); } return names; }
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, IntPtr e); [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(300); mouse_event(2, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(4, 0, 0, 0, IntPtr.Zero); }
}
"@
[void][Shell]::SetProcessDPIAware()
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
function Shot($name) { $b = New-Object System.Drawing.Bitmap $screen.Width, $screen.Height; $g = [System.Drawing.Graphics]::FromImage($b); $g.CopyFromScreen(0, 0, 0, 0, $b.Size); $g.Dispose(); $b.Save("$out\$name.png"); $b.Dispose() }
$ui = [System.Windows.Automation.AutomationElement]; $all = [System.Windows.Automation.TreeScope]::Descendants; $any = [System.Windows.Automation.Condition]::TrueCondition
function Picker { foreach ($p in Get-Process OpenWith -ErrorAction SilentlyContinue) { $c = New-Object System.Windows.Automation.PropertyCondition ($ui::ProcessIdProperty), $p.Id; $f = $ui::RootElement.FindFirst([System.Windows.Automation.TreeScope]::Children, $c); if ($f) { return $f } } }
function Named($window, $pattern) { foreach ($e in $window.FindAll($all, $any)) { if ($e.Current.Name -match $pattern -and -not $e.Current.BoundingRectangle.IsEmpty) { return $e } } }
function Press($e) { $r = $e.Current.BoundingRectangle; [Shell]::Click([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)) }
Add-Type -Namespace Win -Name Show -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int how);'
function Hide-Terminal { Get-Process WindowsTerminal, conhost -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | ForEach-Object { [void][Win.Show]::ShowWindow($_.MainWindowHandle, 0) } }
Hide-Terminal
& scripts/ci/clear-windows-desktop.ps1
$failed = @()
foreach ($side in "before", "after") {
  $tree = if ($side -eq "before") { "$tmp\main" } else { "$PWD" }
  & "$tree\scripts\windows\make-installer.ps1" -Source "$tmp\app" -Out "$tmp\setup-$side" -Cpu x64 -Version 0.2.53 -FastCompression
  $run = Start-Process "$tmp\setup-$side\Ardia-Setup-x64.exe" -ArgumentList "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART" -Wait -PassThru
  Write-Host "== $side installed, exit $($run.ExitCode)"
  Start-Sleep 2
  $names = [Shell]::Handlers(".pdf")
  Write-Host "$side Windows offers for .pdf: $($names -join ', ')"
  Hide-Terminal
  $rec = New-Object System.Diagnostics.ProcessStartInfo "ffmpeg", "-loglevel error -y -f gdigrab -framerate 30 -i desktop -c:v libx264 -preset ultrafast -crf 16 -pix_fmt yuv420p `"$out\$side.mp4`""
  $rec.UseShellExecute = $false; $rec.RedirectStandardInput = $true; $film = [System.Diagnostics.Process]::Start($rec); Start-Sleep 2
  Start-Process rundll32.exe -ArgumentList "shell32.dll,OpenAs_RunDLL $pdf"
  $window = $null; for ($i = 0; $i -lt 60 -and -not $window; $i++) { Start-Sleep -Milliseconds 250; $window = Picker }
  Start-Sleep 3; Shot "$side-picker"
  $listed = @(); if ($window) { $listed = @($window.FindAll($all, $any) | ForEach-Object { $_.Current.Name } | Where-Object { $_ } | Select-Object -Unique) }
  Write-Host "$side the Open with window shows: $($listed -join ' | ')"
  $row = if ($window) { Named $window "^Ardia" }
  $opened = $false
  if ($row) {
    Press $row; Start-Sleep 2; Shot "$side-chosen"
    $ok = Named $window "^(Always|Just once|OK)$"; if ($ok) { Write-Host "$side pressing $($ok.Current.Name)"; Press $ok }
    for ($i = 0; $i -lt 60; $i++) { Start-Sleep 1; $p = Get-CimInstance Win32_Process -Filter "Name='Ardia.exe'" | Where-Object { $_.CommandLine -match "single-argument" }; if ($p) { $opened = $true; break } }
    Write-Host "$side Windows started: $(@($p)[0].CommandLine)"
    Start-Sleep 18; Shot "$side-opened"
    $choice = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.pdf\UserChoice" -ErrorAction SilentlyContinue
    Write-Host "$side the user's choice for .pdf: $($choice.ProgId)"
  } else { Start-Sleep 3 }
  $film.StandardInput.Write("q"); $film.StandardInput.Close(); if (-not $film.WaitForExit(20000)) { $film.Kill() }
  Get-Process OpenWith, Ardia -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2
  if ($side -eq "before" -and $row) { $failed += "before already offered Ardia" }
  if ($side -eq "after" -and -not $opened) { $failed += "after didn't open the PDF" }
  $gone = Start-Process "$env:LOCALAPPDATA\Programs\Ardia\unins000.exe" -ArgumentList "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART" -Wait -PassThru; Start-Sleep 3
  $left = @("HKCU:\Software\Classes\ArdiaPDF", "HKCU:\Software\Classes\ArdiaHTM" | Where-Object { Test-Path $_ }); $list = Get-Item "HKCU:\Software\Classes\.pdf\OpenWithProgids" -ErrorAction SilentlyContinue
  Write-Host "$side uninstalled, exit $($gone.ExitCode), left behind: $($left -join ', ') $(if ($list) { $list.GetValueNames() -match 'Ardia' })"
}
if ($failed) { throw ($failed -join "; ") }
