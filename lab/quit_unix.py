import http.server, json, os, pathlib, socket, socketserver, subprocess, sys, tempfile, threading, time

EXE, MAC = sys.argv[1], sys.platform == "darwin"
CPUS = os.cpu_count() or 4


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("content-type", "text/html")
        self.end_headers()
        self.wfile.write(b"<!doctype html><title>page</title><script>localStorage.a=Date.now();document.cookie='a=1;max-age=999999'</script><p>page")

    def log_message(self, *_):
        pass


class Local(http.server.ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


server = Local(("127.0.0.1", 0), Site)
threading.Thread(target=server.serve_forever, daemon=True).start()
STATE = {"version": 2, "profiles": {"default": {"id": "default", "name": "Personal", "color": "#007AFF", "icon": None, "createdAt": 1}}, "profileOrder": ["default"],
         "windows": [{"id": "w1", "profileId": "default", "incognito": False, "sidebarOpen": True, "frame": [20, 40, 960, 600], "createdAt": 1, "tabIds": [], "activeTabIds": {}}],
         "windowOrder": ["w1"], "focusedWindowId": "w1", "tabs": [], "groups": [], "splits": [], "closedTabs": [], "closedWindows": [], "closedGroups": [], "cleanedTabs": [],
         "settings": {"defaultProfileId": "default", "onboardingCompleted": True, "restoreSession": True, "warnBeforeQuitting": False, "warnBeforeClosingWindow": False, "cliControl": True}}


def rows():
    text = subprocess.run(["ps", "-axo", "pid=,ppid=,stat=,args="], capture_output=True, text=True).stdout
    return [line.split(None, 3) for line in text.splitlines() if len(line.split(None, 3)) == 4]


def one(turn, busy_factor):
    data = pathlib.Path(tempfile.mkdtemp(prefix="q", dir=os.path.expanduser("~")))
    (data / "session.json").write_text(json.dumps(STATE))
    (data / "telemetry.json").write_text(json.dumps({"version": 2, "sharing": False, "installId": "99999999-2222-4333-8444-555555555555", "decidedAt": 1, "askDoneAt": 1, "epoch": "q", "crashCursor": 1}))
    env = dict(os.environ, RUST_LOG="info", ARDIA_DATA_DIR=str(data), ARDIA_BACKGROUND="1", ARDIA_TEST_TELEMETRY_ENDPOINT="http://127.0.0.1:9/x")
    out = open(data / "app.log", "ab")
    child = subprocess.Popen([EXE, "--no-onboarding", "--use-mock-keychain" if MAC else "--password-store=basic", *([] if MAC else ["--no-sandbox"])], env=env, stdin=subprocess.DEVNULL, stdout=out, stderr=out)
    pipe, problem = None, None
    for _ in range(120):
        try:
            pipe = socket.socket(socket.AF_UNIX)
            pipe.settimeout(20)
            pipe.connect(str(data / "ArdiaControl.sock"))
            break
        except OSError as found:
            pipe, problem = None, found
            time.sleep(0.5)
    if not pipe:
        print("NO SOCKET", problem, (data / "app.log").read_text(errors="replace")[-1500:], flush=True)
        child.kill()
        return
    reader, count = pipe.makefile("rb"), 0

    def ask(method, **params):
        nonlocal count
        count += 1
        pipe.sendall((json.dumps({"id": count, "method": method, "params": params}) + "\n").encode())
        while True:
            line = reader.readline()
            if not line:
                return None
            reply = json.loads(line)
            if reply.get("id") == count:
                return reply

    ask("hello", protocol=4)
    for number in range(3):
        ask("new_tab", url=f"http://127.0.0.1:{server.server_port}/{number}")
    time.sleep(8)
    family = {child.pid: "browser"}
    for _ in range(4):
        for pid, parent, _, command in rows():
            if int(parent) in family and int(pid) not in family:
                family[int(pid)] = next((part.split("=", 1)[1] for part in command.split() if part.startswith("--utility-sub-type=")), next((part for part in command.split() if part.startswith("--type=")), command[:30]))
    load = [subprocess.Popen([sys.executable, "-c", "while True: pass"]) for _ in range(int(CPUS * busy_factor))]
    time.sleep(3 if load else 0)
    began = time.monotonic()
    threading.Thread(target=lambda: ask("quit"), daemon=True).start()
    ends, gone = {}, None
    while time.monotonic() - began < 60:
        at = round(time.monotonic() - began, 2)
        if child.poll() is not None:
            gone = at
            break
        time.sleep(0.02)
    for one_load in load:
        one_load.kill()
    alive = {int(row[0]) for row in rows() if "Z" not in row[2]}
    print("RESULT", json.dumps({"system": sys.platform, "busy": busy_factor, "try": turn, "gone_s": gone, "code": child.poll(), "processes": len(family), "left": [family[pid] for pid in family if pid in alive]}), flush=True)
    for pid in family:
        try:
            os.kill(pid, 9)
        except OSError:
            pass
    time.sleep(1)


print("CPUS", CPUS, flush=True)
one(0, 0)
one(1, 0)
for turn in range(1, 7):
    one(turn, 1)
for turn in range(1, 5):
    one(turn, 3)
