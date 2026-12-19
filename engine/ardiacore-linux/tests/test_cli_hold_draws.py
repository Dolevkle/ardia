import pathlib
import tempfile
import unittest

from support import LINUX, compile_and_run

PROGRAM = r"""
#include <cassert>
#include <cstdio>
#include <map>
#include <string>
#include <utility>

namespace content { struct WebContents { bool held = false; }; }
namespace ardia { inline bool HasOwnVisibleCapture(content::WebContents* contents) { return contents->held; } }

bool g_wayland = false;
bool IsRunningOnWayland() { return g_wayland; }

struct Compositor {
  bool visible = false;
  int redraws = 0;
  bool IsVisible() const { return visible; }
  void SetVisible(bool now) { visible = now; }
  void ScheduleFullRedraw() { assert(visible); ++redraws; }
};
struct TabStripModel {
  content::WebContents tabs[2];
  int count() const { return 2; }
  content::WebContents* GetWebContentsAt(int index) { return &tabs[index]; }
};
namespace views {
struct DesktopWindowTreeHostPlatform {
  Compositor layers;
  bool window_visible = false;
  bool paused = false;
  Compositor* compositor() { return &layers; }
  void SetPagePaused(bool now) {
    if (paused == now || (now && !layers.visible)) return;
    paused = now;
    layers.SetVisible(!now);
    if (!now) layers.ScheduleFullRedraw();
  }
  bool IsVisible() const { return window_visible; }
  void ShowInactive() { window_visible = true; layers.SetVisible(true); }
  void Hide() { window_visible = false; layers.SetVisible(false); }
};
}
struct Browser {
  TabStripModel model;
  views::DesktopWindowTreeHostPlatform window;
  bool attached = false;
  TabStripModel* GetTabStripModel() { return &model; }
  views::DesktopWindowTreeHostPlatform* GetWindow() { return &window; }
};
struct HostedBrowser {
  std::string shown;
  bool app_owned_placement = false;
  bool drawn_for_cli_hold = false;
};
struct Host {
  static views::DesktopWindowTreeHostPlatform* PageWindowHost(Browser* browser) { return &browser->window; }
  bool AttachedToApp(Browser* browser) const { return browser->attached; }
METHODS
};

int main() {
  constexpr int kSteps = 7;
  constexpr int kChoices = 5;
  int orders = 1;
  for (int step = 0; step < kSteps; ++step) orders *= kChoices;
  int checked = 0;
  for (bool wayland : {false, true}) {
    g_wayland = wayland;
    for (bool app_owned : {false, true}) {
      for (int order = 0; order < orders; ++order) {
        Host host;
        Browser browser;
        HostedBrowser hosted;
        hosted.app_owned_placement = app_owned;
        for (int step = 0, rest = order; step < kSteps; ++step, rest /= kChoices) {
          const int choice = rest % kChoices;
          if (choice < 2) {
            browser.model.tabs[choice].held = !browser.model.tabs[choice].held;
            host.SyncCliHold(&browser, hosted);
          } else if (choice == 2 && hosted.shown.empty()) {
            browser.window.ShowInactive();
            browser.window.SetPagePaused(false);
            browser.attached = wayland && app_owned;
            hosted.shown = "tab";
            hosted.drawn_for_cli_hold = false;
          } else if (choice == 3 && !hosted.shown.empty()) {
            if (app_owned) {
              browser.window.SetPagePaused(true);
            }
            hosted.shown.clear();
            if (!app_owned) {
              browser.window.Hide();
            }
            host.SyncCliHold(&browser, hosted);
          } else if (choice == 4 && browser.attached && hosted.shown.empty()) {
            browser.attached = false;
            host.SyncCliHold(&browser, hosted);
          }
          const bool held = browser.model.tabs[0].held || browser.model.tabs[1].held;
          const bool wanted = !hosted.shown.empty() || (held && !browser.attached);
          assert(browser.window.layers.visible == wanted);
          assert(!wanted || !browser.window.paused);
          assert(!hosted.drawn_for_cli_hold || (held && hosted.shown.empty()));
          ++checked;
        }
      }
    }
  }
  assert(checked == 4 * orders * kSteps);
  std::puts("ok");
}
"""


def body(text, start, end):
    begin = text.index(start)
    return text[begin:text.index(end, begin)]


class CliHoldTests(unittest.TestCase):
    host = (LINUX / 'ac_linux_app_host.cc').read_text()

    def test_a_hidden_page_draws_exactly_while_the_command_line_holds_it(self):
        methods = body(self.host, '  static bool HeldByCli(', '  bool AttachedToApp(') + body(self.host, '  void SyncCliHold(', '  void NoteShownTabLeft(')
        with tempfile.TemporaryDirectory(prefix='ardia-cli-hold-') as directory:
            source = pathlib.Path(directory) / 'hold.cc'
            source.write_text(PROGRAM.replace('METHODS', methods))
            self.assertEqual(compile_and_run(self, 'cli-hold', [source]), 'ok\n')

    def test_every_change_that_can_start_or_end_the_drawing_is_followed(self):
        self.assertEqual(self.host.count('ardia::SetCliVisibleHoldObserver(&LinuxAppHost::OnCliHoldChanged);'), 1)
        stops = self.host.split('TheLifecycle().FinishStop();\n')[1:]
        self.assertEqual(len(stops), 2)
        for stop in stops:
            self.assertTrue(stop.startswith('    ardia::SetCliVisibleHoldObserver(nullptr);\n'))
        hide = body(self.host, '  void HidePage(', '  bool PlacePage(')
        self.assertTrue(hide.rstrip().endswith('if (!reparent_to_root) {\n      SyncCliHold(browser, hosted);\n    }\n  }'))
        for start, end in (('  static void OnCliHoldChanged(', '  static bool HeldByCli('),
                           ('  void NoteAppAttachedPage(', '  Browser* HostedBrowserWithSurface('),
                           ('  bool PlaceTabInParent(', '  void ApplyPageHoles(')):
            self.assertIn('SyncCliHold(', body(self.host, start, end))


if __name__ == '__main__':
    unittest.main()
