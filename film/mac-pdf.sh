set -uo pipefail
out=target/pdf-mac; mkdir -p $out "$RUNNER_TEMP/a"
command -v zstd >/dev/null || brew install -q zstd
tar -xf "$(find "$AGENT_DOWNLOADS" -name Ardia.app.tar.zst | head -1)" -C "$RUNNER_TEMP/a"; app=$(find "$RUNNER_TEMP/a" -maxdepth 3 -name Ardia.app)
python3 film/pdf.py "$RUNNER_TEMP/Quarterly report.pdf"
cat > "$RUNNER_TEMP/ls.swift" <<'S'
import AppKit
import UniformTypeIdentifiers
let app = URL(fileURLWithPath: CommandLine.arguments[1])
print("registered:", LSRegisterURL(app as CFURL, true))
let offered = NSWorkspace.shared.urlsForApplications(toOpen: UTType.pdf)
print("macOS offers for PDFs:", offered.map(\.lastPathComponent))
print("default before:", NSWorkspace.shared.urlForApplication(toOpen: UTType.pdf)?.lastPathComponent ?? "none")
let done = DispatchSemaphore(value: 0)
NSWorkspace.shared.setDefaultApplication(at: app, toOpen: UTType.pdf) { error in print("set default:", error.map { "\($0)" } ?? "ok"); done.signal() }
while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
print("default after:", NSWorkspace.shared.urlForApplication(toOpen: UTType.pdf)?.lastPathComponent ?? "none")
S
swift "$RUNNER_TEMP/ls.swift" "$app"
data=$(mktemp -d "$HOME/.pd-XXXX"); echo '{"version":1,"completedAt":1}' > "$data/onboarding.json"; echo '{"sharing":false,"installId":null,"decidedAt":1,"askDoneAt":1}' > "$data/telemetry.json"
open -n --env ARDIA_DATA_DIR="$data" -a "$app" --args --no-onboarding --use-mock-keychain
for _ in $(seq 60); do [ -S "$data/ArdiaControl.sock" ] && break; sleep 1; done; sleep 8
open "$RUNNER_TEMP/Quarterly report.pdf"; sleep 15
python3 - "$data/ArdiaControl.sock" <<'P'
import json, socket, sys
s = socket.socket(socket.AF_UNIX); s.settimeout(20); s.connect(sys.argv[1]); f = s.makefile("rw")
def call(n, m, p): f.write(json.dumps({"id": n, "method": m, "params": p}) + "\n"); f.flush(); return json.loads(f.readline())
call(1, "hello", {"protocol": 4}); tabs = call(2, "list_tabs", {}).get("result")
print("Ardia's tabs:", json.dumps(tabs)); sys.exit(0 if any("Quarterly%20report.pdf" in t["url"] for t in tabs) else 1)
P
code=$?; screencapture -x $out/mac-opened.png; pkill -f "$app/Contents/MacOS"; exit $code
