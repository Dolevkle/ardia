import json, os, socket, subprocess, sys, time
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gio, GLib, Gtk
side, pdf, out = sys.argv[1:]
data = os.environ["ARDIA_DATA_DIR"]
os.makedirs(data, exist_ok=True)
json.dump({"version": 1, "completedAt": 1}, open(data + "/onboarding.json", "w"))
json.dump({"sharing": False, "installId": None, "decidedAt": 1, "askDoneAt": 1}, open(data + "/telemetry.json", "w"))
subprocess.Popen(["openbox"]); time.sleep(1)
film = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-y", "-f", "x11grab", "-framerate", "30", "-video_size", "1280x800", "-i", os.environ["DISPLAY"], "-c:v", "libx264", "-crf", "16", "-pix_fmt", "yuv420p", f"{out}/{side}.mp4"], stdin=subprocess.PIPE)
def turn(seconds):
    end = time.time() + seconds
    while time.time() < end:
        while Gtk.events_pending(): Gtk.main_iteration()
        time.sleep(0.02)
names = [app.get_name() for app in Gio.AppInfo.get_all_for_type("application/pdf")]
print(side, "apps the desktop offers for PDFs:", names)
print(subprocess.run(["gio", "mime", "application/pdf"], capture_output=True, text=True).stdout)
dialog = Gtk.AppChooserDialog.new_for_content_type(None, 0, "application/pdf")
dialog.set_heading("Open “Quarterly report.pdf” with")
widget = dialog.get_widget(); widget.set_show_default(True); widget.set_show_recommended(True); widget.set_show_other(False); widget.set_show_fallback(False)
dialog.set_default_size(560, 420); dialog.set_position(Gtk.WindowPosition.CENTER); dialog.show_all(); turn(4)
def tree(node):
    if isinstance(node, Gtk.TreeView): return node
    for child in (node.get_children() if isinstance(node, Gtk.Container) else []):
        found = tree(child)
        if found: return found
view = tree(dialog); model = view.get_model(); row = None
for n, item in enumerate(model):
    if any(isinstance(cell, str) and "Ardia" in cell for cell in item): row = n
subprocess.run(["scrot", "-o", f"{out}/{side}-picker.png"]) if subprocess.run(["which", "scrot"], capture_output=True).returncode == 0 else subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "x11grab", "-video_size", "1280x800", "-i", os.environ["DISPLAY"], "-frames:v", "1", f"{out}/{side}-picker.png"])
opened = None
if row is not None:
    area = view.get_cell_area(Gtk.TreePath(row), view.get_column(0)); x, y = view.convert_bin_window_to_widget_coords(area.x + 80, area.y + area.height // 2)
    _, ox, oy = view.get_window().get_origin()
    subprocess.run(["xdotool", "mousemove", str(ox + x), str(oy + y), "click", "1"]); turn(1.5)
    chosen = dialog.get_app_info(); print(side, "clicked:", chosen.get_name(), chosen.get_commandline())
    button = dialog.get_widget_for_response(Gtk.ResponseType.OK); a = button.get_allocation(); _, bx, by = button.get_window().get_origin()
    answer = []; dialog.connect("response", lambda _, r: answer.append(r))
    subprocess.run(["xdotool", "mousemove", str(bx + a.x + a.width // 2 if button.get_has_window() is False else bx + a.width // 2), str(by + a.y + a.height // 2 if button.get_has_window() is False else by + a.height // 2), "click", "1"]); turn(1)
    print(side, "answer:", answer); dialog.hide(); turn(0.3)
    chosen.set_as_default_for_type("application/pdf")
    print(side, "default is now:", subprocess.run(["xdg-mime", "query", "default", "application/pdf"], capture_output=True, text=True).stdout.strip())
    subprocess.Popen(["xdg-open", pdf], stdout=open(f"{out}/{side}-open.log", "w"), stderr=subprocess.STDOUT)
    def ask():
        s = socket.socket(socket.AF_UNIX); s.settimeout(10); s.connect(data + "/ArdiaControl.sock"); f = s.makefile("rw")
        def call(n, method, params): f.write(json.dumps({"id": n, "method": method, "params": params}) + "\n"); f.flush(); return json.loads(f.readline())
        call(1, "hello", {"protocol": 4}); tabs = call(2, "list_tabs", {}); s.close(); return tabs.get("result") or []
    end = time.time() + 90
    while time.time() < end and not opened:
        turn(1)
        try: opened = next((tab for tab in ask() if tab.get("url", "").endswith("Quarterly%20report.pdf") and not tab.get("loading")), None)
        except Exception as error: last = error
    print(side, "Ardia's tab:", json.dumps(opened)); turn(8)
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "x11grab", "-video_size", "1280x800", "-i", os.environ["DISPLAY"], "-frames:v", "1", f"{out}/{side}-opened.png"])
else:
    print(side, "Ardia isn't offered"); dialog.set_heading("Open “Quarterly report.pdf” with: Ardia isn't offered"); turn(5)
film.communicate(b"q", timeout=30)
subprocess.run(["pkill", "-f", "/usr/lib/ardia/"])
sys.exit(0 if (row is None) == (side == "before") and (side == "before" or opened) else 1)
