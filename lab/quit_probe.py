import ctypes
from ctypes import wintypes
import http.server, json, os, pathlib, shutil, socketserver, struct, subprocess, sys, threading, time

APP, OUT = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
ROUNDS = int(os.environ.get("ROUNDS", "3"))
WAYS = os.environ.get("WAYS", "quit raise-main raise-all").split()
OUT.mkdir(parents=True, exist_ok=True)
CPUS = os.cpu_count() or 4

kernel = ctypes.WinDLL("kernel32", use_last_error=True)
ntdll = ctypes.WinDLL("ntdll")
for name in ("OpenProcess", "OpenThread", "GetCurrentProcess", "LocalFree"):
    getattr(kernel, name).restype = ctypes.c_void_p
kernel.OpenProcess.argtypes = kernel.OpenThread.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
kernel.CloseHandle.argtypes = [ctypes.c_void_p]
kernel.SetPriorityClass.argtypes = [ctypes.c_void_p, wintypes.DWORD]
kernel.SetThreadPriority.argtypes = [ctypes.c_void_p, ctypes.c_int]
kernel.GetThreadDescription.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
kernel.LocalFree.argtypes = [ctypes.c_void_p]
ntdll.NtQuerySystemInformation.argtypes = [ctypes.c_ulong, ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_ulong)]
kernel.SetPriorityClass(kernel.GetCurrentProcess(), 0x80)
buffer = ctypes.create_string_buffer(8 << 20)
STATES = ["Init", "Ready", "Running", "Standby", "Terminated", "Waiting", "Transition", "DeferredReady", "GateWait", "WaitProcInSwap"]
NOT_RUNNING_BUT_READY = {1, 3, 7}


def snapshot():
    size = ctypes.c_ulong()
    status = ntdll.NtQuerySystemInformation(5, buffer, len(buffer), ctypes.byref(size))
    if status:
        raise OSError(f"NtQuerySystemInformation {status & 0xFFFFFFFF:#x}")
    raw, at, found = buffer.raw[: size.value], 0, {}
    while True:
        following, count = struct.unpack_from("<II", raw, at)
        pid, parent = struct.unpack_from("<QQ", raw, at + 0x50)
        threads = {}
        for index in range(count):
            t = at + 0x100 + index * 0x50
            used_kernel, used_user = struct.unpack_from("<QQ", raw, t)
            thread_id, = struct.unpack_from("<Q", raw, t + 0x30)
            priority, base, switches, state, reason = struct.unpack_from("<iiIII", raw, t + 0x38)
            threads[thread_id] = (state, reason, priority, base, switches, (used_kernel + used_user) // 10000)
        found[pid] = (parent, threads)
        if not following:
            return found
        at += following


names = {}


def name_of(thread_id):
    if thread_id in names:
        return names[thread_id]
    handle, text = kernel.OpenThread(0x0800, False, thread_id), ctypes.c_void_p()
    if handle:
        if kernel.GetThreadDescription(handle, ctypes.byref(text)) >= 0 and text.value:
            names[thread_id] = ctypes.wstring_at(text.value) or "unnamed"
            kernel.LocalFree(text)
        kernel.CloseHandle(handle)
    return names.get(thread_id, "unnamed")


PAGE = b"<!doctype html><title>page</title><script>localStorage.a=Date.now();document.cookie='a=1;max-age=999999'</script><p>page"


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("content-type", "text/html")
        self.end_headers()
        self.wfile.write(PAGE)

    def log_message(self, *_):
        pass


class Local(http.server.ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


server = Local(("127.0.0.1", 0), Site)
threading.Thread(target=server.serve_forever, daemon=True).start()
SITE = f"http://127.0.0.1:{server.server_port}/"


class Control:
    def __init__(self, data):
        self.node = subprocess.Popen(["node", str(pathlib.Path(__file__).with_name("pipe.mjs")), str(data)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=open(OUT / "pipe.log", "ab"))
        time.sleep(0.7)
        self.rest, self.n = b"", 0
        self("hello", protocol=4)

    def __call__(self, method, **params):
        self.n += 1
        self.node.stdin.write((json.dumps({"id": self.n, "method": method, "params": params}) + "\n").encode())
        self.node.stdin.flush()
        while True:
            while b"\n" in self.rest:
                line, self.rest = self.rest.split(b"\n", 1)
                reply = json.loads(line)
                if reply.get("id") == self.n:
                    if reply.get("error"):
                        raise RuntimeError(f"{method}: {reply['error']}")
                    return reply.get("result")
            chunk = os.read(self.node.stdout.fileno(), 1 << 16)
            if not chunk:
                raise RuntimeError(f"{method}: closed")
            self.rest += chunk


STATE = {"version": 2, "profiles": {"default": {"id": "default", "name": "Personal", "color": "#007AFF", "icon": None, "createdAt": 1}}, "profileOrder": ["default"],
         "windows": [{"id": "w1", "profileId": "default", "incognito": False, "sidebarOpen": True, "frame": [20, 40, 960, 600], "createdAt": 1, "tabIds": [], "activeTabIds": {}}],
         "windowOrder": ["w1"], "focusedWindowId": "w1", "tabs": [], "groups": [], "splits": [], "closedTabs": [], "closedWindows": [], "closedGroups": [], "cleanedTabs": [],
         "settings": {"defaultProfileId": "default", "onboardingCompleted": True, "restoreSession": True, "warnBeforeQuitting": False, "warnBeforeClosingWindow": False, "cliControl": True}}


def start(data):
    env = dict(os.environ, RUST_LOG="info", ARDIA_DATA_DIR=str(data), ARDIA_TEST_TELEMETRY_ENDPOINT="http://127.0.0.1:9/x")
    child = subprocess.Popen([str(APP / "Ardia.exe"), "--no-onboarding", "--trace-shutdown=shutdown,browser,navigation,ServiceWorker,base,net", "--trace-shutdown-format=json", f"--trace-shutdown-file={OUT / data.name}.trace"], cwd=APP, env=env, stdin=subprocess.DEVNULL, stdout=open(OUT / f"{data.name}.log", "ab"), stderr=subprocess.STDOUT)
    time.sleep(8)
    last = None
    for _ in range(80):
        try:
            control = Control(data)
            control("status")
            return control, child
        except (OSError, RuntimeError, ValueError) as problem:
            last = problem
            time.sleep(0.5)
    print((OUT / f"{data.name}.log").read_text(errors="replace")[-3000:], (OUT / "pipe.log").read_text(errors="replace")[-600:], sorted(p.name for p in data.iterdir()), child.poll(), flush=True)
    raise RuntimeError(f"no answer: {last!r}")


def kinds(main):
    text = subprocess.run(["powershell", "-NoProfile", "-Command", "Get-CimInstance Win32_Process | % { \"$($_.ProcessId)`t$($_.ParentProcessId)`t$($_.CommandLine)\" }"], capture_output=True, text=True).stdout
    rows = [line.split("\t", 2) for line in text.splitlines() if line.count("\t") == 2]
    found = {main: "browser"}
    for _ in range(4):
        for pid, parent, command in rows:
            if int(parent) in found and int(pid) not in found:
                kind = next((part.split("=", 1)[1] for part in command.split() if part.startswith("--type=")), command.split("\\")[-1][:20])
                sub = next((part.split("=", 1)[1].split(".")[-1] for part in command.split() if part.startswith("--utility-sub-type=")), "")
                found[int(pid)] = f"{kind}{':' + sub if sub else ''}{' ext' if '--extension-process' in command else ''}"
    return found


def raise_low(pid, threads, whole):
    if whole:
        handle = kernel.OpenProcess(0x0200, False, pid)
        if handle:
            kernel.SetPriorityClass(handle, 0x20)
            kernel.CloseHandle(handle)
    done = 0
    for thread_id, (_, _, _, base, _, _) in threads.items():
        if base < 8:
            handle = kernel.OpenThread(0x0400, False, thread_id)
            if handle:
                done += bool(kernel.SetThreadPriority(handle, 0x20000))
                done += bool(kernel.SetThreadPriority(handle, 0))
                kernel.CloseHandle(handle)
    return done


def watch(child, family, way):
    began, sent = time.monotonic(), time.time()
    events, waiting_since, before, seen_low = [], {}, {}, {}
    main_thread, main_last, starved = None, None, {}
    gone, shapes, raised_once, main_steps = None, {}, set(), []
    while time.monotonic() - began < 60:
        at = round(time.monotonic() - began, 3)
        now = snapshot()
        for pid, (parent, _) in now.items():
            if parent in family and pid not in family and parent != 0:
                family[pid] = "new child"
                events.append([at, f"new child of {family[parent]}"])
        for pid, kind in family.items():
            threads = now.get(pid, (0, {}))[1]
            old = before.get(pid)
            if old is not None:
                for thread_id in old.keys() - threads.keys():
                    if threads or pid == child.pid:
                        events.append([at, f"{kind} thread gone: {name_of(thread_id)}"])
                if old and not threads:
                    events.append([at, f"PROCESS GONE {kind} {pid}"])
            before[pid] = threads
            for thread_id, (state, reason, priority, base, switches, used) in threads.items():
                label = f"{kind} / {name_of(thread_id)}"
                since = waiting_since.get(thread_id)
                if since is None or since[1] != switches or state not in NOT_RUNNING_BUT_READY:
                    if since and since[2] in NOT_RUNNING_BUT_READY and at - since[0] >= 0.3:
                        starved.setdefault(label, []).append([since[0], round(at - since[0], 2), since[3]])
                    waiting_since[thread_id] = (at, switches, state, base)
            net, mine = "NetworkService" in kind, pid == child.pid
            if way == "raise-all" or (net and way in ("raise-net", "raise-net-once")) or (mine and way == "raise-main") or ((net or mine) and way == "raise-both"):
                if way != "raise-net-once" or pid not in raised_once:
                    raised_once.add(pid)
                    raise_low(pid, threads, way == "raise-all")
            if net or mine:
                bases = {}
                for _, _, _, base, _, _ in threads.values():
                    bases[base] = bases.get(base, 0) + 1
                shape = (kind, json.dumps(dict(sorted(bases.items()))))
                if shape != shapes.get(pid):
                    shapes[pid] = shape
                    events.append([at, f"{kind} threads by base priority {shape[1]}"])
        threads = before.get(child.pid, {})
        if threads:
            if main_thread is None:
                main_thread = next((t for t in threads if name_of(t) == "CrBrowserMain"), min(threads))
            row = threads.get(main_thread)
            if row and (main_last is None or row[4] != main_last[1]):
                if main_last and at - main_last[0] >= 0.3:
                    events.append([main_last[0], f"MAIN still for {at - main_last[0]:.2f} s: {STATES[main_last[2]]} reason {main_last[3]} cpu {row[5] - main_last[4]} ms"])
                main_last = (at, row[4], row[0], row[1], row[5])
            if row and int(at * 2) != (main_steps[-1][0] if main_steps else -1):
                main_steps.append([int(at * 2), at, STATES[row[0]], row[1], row[4], row[5]])
        if child.poll() is not None or (not threads and at > 0.2):
            gone = at
            break
        time.sleep(0.01)
    for thread_id, (since, _, state, base) in waiting_since.items():
        if state in NOT_RUNNING_BUT_READY and (gone or 60) - since >= 0.3:
            starved.setdefault("until the end " + name_of(thread_id), []).append([since, round((gone or 60) - since, 2), base])
    events.append([99, "main thread each half second [at, state, reason, switches, cpu ms]: " + json.dumps([step[1:] for step in main_steps])])
    return sent, gone, sorted(events, key=lambda event: event[0]), starved


def one(turn, way, load):
    data = pathlib.Path(os.environ["LOCALAPPDATA"]) / "Temp" / f"q{int(time.time())}"
    data.mkdir()
    (data / "session.json").write_text(json.dumps(STATE))
    (data / "telemetry.json").write_text(json.dumps({"version": 2, "sharing": False, "installId": "99999999-2222-4333-8444-555555555555", "decidedAt": 1, "askDoneAt": 1, "epoch": "q", "crashCursor": 1}))
    control, child = start(data)
    for number in range(3):
        control("new_tab", url=f"{SITE}{number}")
    time.sleep(8)
    busy = [subprocess.Popen([sys.executable, "-c", "while True: pass"]) for _ in range(CPUS if load else 0)]
    time.sleep(3)
    family = kinds(child.pid)
    names.clear()
    for pid in list(family):
        for thread_id in snapshot().get(pid, (0, {}))[1]:
            name_of(thread_id)

    def ask():
        try:
            control("quit")
        except (OSError, RuntimeError):
            pass

    threading.Thread(target=ask, daemon=True).start()
    sent, gone, events, starved = watch(child, family, way)
    for one_busy in busy:
        one_busy.kill()
    for pid in family:
        subprocess.run(["taskkill", "/F", "/PID", str(pid)], capture_output=True)
    control.node.kill()
    said = [line[:200] for line in (OUT / f"{data.name}.log").read_text(errors="replace").splitlines() if "[quit]" in line or "engine is stopping" in line or "quit" in line.lower()]
    print("RESULT", json.dumps({"way": way, "load": load, "try": turn, "gone_s": gone, "sent": round(sent, 3), "processes": len(family)}), flush=True)
    for at, what in events:
        print(f"  EVENT {way} {turn} {at:7.3f} {what}")
    for label, times in sorted(starved.items(), key=lambda item: ("Network" not in item[0], "browser" not in item[0], -sum(t[1] for t in item[1])))[:24]:
        print(f"  STARVED {way} {turn} {label}: {times[:8]}")
    trace = OUT / f"{data.name}.trace"
    try:
        found = json.loads(trace.read_text(errors="replace"))
        found = found.get("traceEvents", found) if isinstance(found, dict) else found
        spans, opened = [], {}
        for item in found:
            key = (item.get("pid"), item.get("tid"))
            if item.get("ph") == "X" and item.get("dur", 0) >= 20000:
                spans.append((item["ts"], item["dur"], key, item["name"], json.dumps(item.get("args", {}))[:140]))
            elif item.get("ph") == "B":
                opened.setdefault(key, []).append(item)
            elif item.get("ph") == "E" and opened.get(key):
                began = opened[key].pop()
                if item["ts"] - began["ts"] >= 20000:
                    spans.append((began["ts"], item["ts"] - began["ts"], key, began["name"], json.dumps(began.get("args", {}))[:140]))
        first = min((item["ts"] for item in found if item.get("ts")), default=0)
        for ts, dur, key, name, args in sorted(spans)[:70]:
            print(f"  TRACE {way} {turn} {(ts - first) / 1e6:8.3f} +{dur / 1e6:7.3f} {key} {name} {args}")
        print(f"  TRACE {way} {turn} {len(found)} events from {first}")
    except (OSError, ValueError, KeyError) as problem:
        print(f"  TRACE {way} {turn} none: {problem!r}"[:300], trace.exists() and trace.stat().st_size)
    for line in said[-24:]:
        print(f"  APP {way} {turn} {line}")
    sys.stdout.flush()
    time.sleep(1)
    shutil.rmtree(data, ignore_errors=True)


print("CPUS", CPUS, flush=True)
try:
    one(0, "quit", 0)
except Exception as problem:
    print("CALM FAILED", repr(problem)[:300], flush=True)
    sys.exit(3)
for turn in range(1, ROUNDS + 1):
    for way in WAYS:
        try:
            one(turn, way, 1)
        except Exception as problem:
            print("RESULT", json.dumps({"way": way, "try": turn, "problem": repr(problem)[:300]}), flush=True)
