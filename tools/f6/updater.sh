set -uo pipefail
bad=0; W=$(mktemp -d); limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }; show() { grep -E "^test .*(FAILED|settings_answer|settings_service)|^test result|panicked|^error|^  [a-z]" "$1" | cut -c1-220; }
app() { limit 1500 cargo test --locked -p ardia-app --lib -- "$@" > "$W/log" 2>&1; }
GPUI_CHECKS_HERE=1 scripts/gpui-checks.sh --crates ardia-app fmt lint clippy > "$W/lint" 2>&1 && echo "lint clean" || { grep -A16 -E "^error|^Diff|^warning: unused" "$W/lint" | head -80; bad=1; }
if [ "$(uname)" = Darwin ] && [ "${GITHUB_ACTIONS:-}" = true ]; then
  cat >> crates/ardia-app/src/updater/tests/mod.rs <<'R'

#[cfg(target_os = "macos")]
#[test]
fn f6_real_settings_service() {
    use super::schedule::{on_worker, when_settings_answer};
    use objc2::{class, msg_send, rc::Retained, runtime::AnyObject};
    use objc2_foundation::NSString;
    use std::time::Instant;
    let service = |signal: &str| {
        let _ = std::process::Command::new("/bin/sh").args(["-c", &format!("pkill -{signal} -u $(id -u) -x cfprefsd; sleep 0.3")]).status();
    };
    struct Back;
    impl Drop for Back { fn drop(&mut self) { let _ = std::process::Command::new("/bin/sh").args(["-c", "pkill -CONT -u $(id -u) -x cfprefsd"]).status(); } }
    let _back = Back;
    let defaults = || -> Retained<AnyObject> { unsafe { msg_send![class!(NSUserDefaults), standardUserDefaults] } };
    let write = move |value: &str| { let (key, value) = (NSString::from_str("f6"), NSString::from_str(value)); let _: () = unsafe { msg_send![&*defaults(), setObject: &*value, forKey: &*key] }; };
    let read = move || { let _: Option<Retained<NSString>> = unsafe { msg_send![&*defaults(), stringForKey: &*NSString::from_str("f6")] }; };
    write("0"); read(); std::thread::sleep(Duration::from_millis(300));
    thread_local! { static RAN: std::cell::Cell<u64> = const { std::cell::Cell::new(0) }; }
    let (back, handed) = std::sync::mpsc::channel::<Box<dyn FnOnce() + Send>>();
    service("STOP");
    let from = Instant::now();
    when_settings_answer(9, platform::ASK_SETTINGS, on_worker, move |job| back.send(job).unwrap(), |due| RAN.set(due));
    println!("  new code: the due check returned after {:.2} ms", from.elapsed().as_secs_f64() * 1e3);
    let from = Instant::now(); read(); println!("  new code: reading a setting meanwhile took {:.2} ms", from.elapsed().as_secs_f64() * 1e3);
    assert!(handed.recv_timeout(Duration::from_secs(4)).is_err()); assert_eq!(RAN.get(), 0);
    println!("  new code: after 4 s without an answer the check has not started");
    service("CONT");
    handed.recv_timeout(Duration::from_secs(5)).expect("answered")(); assert_eq!(RAN.get(), 9);
    println!("  new code: the check runs once the service answers");
    service("STOP");
    let (done, saved) = std::sync::mpsc::channel(); let from = Instant::now();
    std::thread::spawn(move || { write("1"); let _ = done.send(()); });
    println!("  old code: saving the check's time {}", if saved.recv_timeout(Duration::from_secs(4)).is_err() { "still waits after 4 s".to_owned() } else { format!("took {:.2} ms", from.elapsed().as_secs_f64() * 1e3) });
}
R
  limit 1500 cargo test --locked -p ardia-app --lib -- f6_real_settings_service --nocapture > "$W/log" 2>&1 || bad=1; show "$W/log"; pkill -CONT -u "$(id -u)" -x cfprefsd; git checkout -q -- crates
fi
app updater || bad=1; show "$W/log"
broken() { echo "## $1 (has to fail)"; perl -0pi -e "$2" crates/ardia-app/src/updater/schedule.rs; git diff --quiet -- crates && { echo "NOT CHANGED"; bad=1; }; app settings_answer && { echo "PASSED WHILE BROKEN"; bad=1; }; grep -q "^test result" "$W/log" || { echo "DID NOT RUN"; bad=1; }; show "$W/log"; git checkout -q -- crates; }
broken "two questions at once" 's/if ASKING_SETTINGS\.replace\(true\) \{\s*return;\s*\}/ASKING_SETTINGS.set(true);/'
broken "a later check is forgotten" 's/DUE_TICK\.set\(Some\(generation\)\);\s*if ASKING_SETTINGS\.replace\(true\) \{\s*return;\s*\}/if ASKING_SETTINGS.replace(true) { return; } DUE_TICK.set(Some(generation));/'
broken "dropping a rejected update waits for the settings" 's/ask\.filter\(\|_\| !staged_action_waiting\(\)\)/ask/'
echo "bad $bad"; exit $bad
