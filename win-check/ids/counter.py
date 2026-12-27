import subprocess
import sys

I = "crates/ardia-sync/src/adapters/pinned/ids.rs"
CASES = [
    ("a tab with another pin is reused", " || ids.is_another_pin(t, key);", ";"),
    ("a folder that is another one is reused", " || ids.is_another_folder(s, g, key)", ""),
    ("a removed pin still counts", "            && !self.was_removed(&[PIN_TAB], held.pin_key())\n", ""),
    ("a removed folder still counts", "            && !self.was_removed(&folders, held.pin_key())\n", ""),
    ("a pin that was never synced counts as removed", "self.records.known(&name) && !self.visible", "!self.visible"),
    ("the same address is another pin", "            && !self.is_at(key, held.pin_home())\n", ""),
    ("the saved address isn't looked at", "page.into_iter().chain(saved)", "page.into_iter().chain(saved.filter(|_| false))"),
    ("the folder's name doesn't count", '            && self.arrives_with(&folders, key, "n") != Some(held.name.as_str())\n', ""),
    ("a page in common doesn't count", "            && !self.shares_a_page(s, held, key)\n", ""),
    ("pages of nested folders don't count", "page.or_else(|| name.strip_prefix(PIN_NEST_TAB))", "page"),
]
bad = [n for n, a, b in CASES if open(I).read().count(a) != 1]
if bad or "--list" in sys.argv:
    print(bad or "all patterns match")
    sys.exit(bool(bad))
for n, a, b in CASES:
    s = open(I).read()
    open(I, "w").write(s.replace(a, b))
    r = subprocess.run(["cargo", "test", "-p", "ardia-sync", "--lib", "--", "old_key_tests", "last_pin_tests", "join_claims_tests", "shared_key_tests"], capture_output=True, text=True)
    open(I, "w").write(s)
    failed = sorted({x.split()[1].split("::")[-1] for x in r.stdout.splitlines() if x.startswith("test ") and x.endswith("FAILED")})
    print(("CAUGHT  " if failed else "MISSED  " if "running " in r.stdout else "NOBUILD ") + n, failed[:3], flush=True)
    if not failed:
        bad.append(n)
        print("\n".join(x for x in r.stderr.splitlines() if x.startswith("error"))[:400])
sys.exit(bool(bad))
