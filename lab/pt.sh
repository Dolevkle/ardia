set -uo pipefail
tr() { cat lab/trace.rs >> crates/ardia-state/tests/integration/one_folder_per_window.rs; cargo test -p ardia-state --test integration -- trace_unsplit --nocapture > /tmp/tr.log 2>&1; grep -a TRACE /tmp/tr.log | cut -c1-300 | sed "s/^/RESULT $1 /"; git checkout -q -- crates/ardia-state/tests; }
t() { k=$1; shift; cargo test -p ardia-state "$@" > /tmp/$k.log 2>&1; echo "STEP $k exit $?"; grep -aE "^(error|warning: unused)" -A9 /tmp/$k.log | head -50 | cut -c1-200 | sed "s/^/RESULT $k /"; grep -aE "^test .* FAILED$|^test result: .*(FAILED|[1-9][0-9]* passed)|steps walked|[0-9]+ faults|different entries|^  (left|right): |panicked|: \[TabGroup" /tmp/$k.log | sort -u | cut -c1-260 | head -24 | sed "s/^/RESULT $k /"; }
paths() { python3 - "$1" <<'P'
import re,sys
s=open("/tmp/%s.log"%sys.argv[1]).read()
for i in [m.start() for m in re.finditer(r"\d+ faults: \[",s)]:
    for body in re.split(r"\n    \),?\n", s[i:i+60000])[:4]:
        steps=[(a+" "+n,w) for a,n,w in re.findall(r'\n\s+(\w+),\s+"(Outer|Inner)",\s+(\d),',body)]; said=re.search(r"(one folder twice|two folders that look the same) in window \d|\"tab .{0,160}|\"[a-z].{0,160}",body)
        print("RESULT",sys.argv[1],"PATH"," > ".join(f"{a} in {b}" for a,b in steps),"=>",said and said[0][:200])
P
}
d=crates/ardia-state/src/actions; t new --test integration -- one_folder across_200 shared_keys --nocapture; paths new
tr newtrace
t all --no-fail-fast; paths all
cp $d/tab_mirror.rs /tmp/a; cp $d/tab_mirror/list_folders.rs /tmp/b; cp lab/tab_mirror.old $d/tab_mirror.rs; cp lab/list_folders.old $d/tab_mirror/list_folders.rs
t old --test integration -- one_folder --nocapture; paths old; tr oldtrace; cp /tmp/a $d/tab_mirror.rs; cp /tmp/b $d/tab_mirror/list_folders.rs
cargo test -p ardia-sync > /tmp/s.log 2>&1; echo "STEP sync exit $?"; grep -aE " FAILED$|^test result: .*[1-9][0-9]* passed" /tmp/s.log | cut -c1-160 | sed "s/^/RESULT sync /"
rm -rf lab; scripts/gpui-checks.sh --touched fmt lint clippy > /tmp/c.log 2>&1; echo "STEP checks exit $?"; grep -aE "^error" -A8 /tmp/c.log | head -30 | sed "s/^/RESULT checks /"
