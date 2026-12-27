set -uo pipefail
W=$(mktemp -d); git apply tools/f6/flake/old.patch || exit 1
python3 - <<'P'
def edit(p,*pairs):
    s=open(p).read()
    for a,b in pairs:
        assert s.count(a)==1,(p,a[:60]); s=s.replace(a,b)
    open(p,'w').write(s)
now='std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_millis() % 1_000_000'
M='crates/ardia-webkit/src/page/macos/'
edit(M+'lost_steps.rs',('        queue_delegate_step(delegate, Step::RepeatLost);','        eprintln!("AT {} second try", '+now+');\n        queue_delegate_step(delegate, Step::RepeatLost);'),
('pub(super) fn note_settled(','pub(super) fn note_settled_was('),)
s=open(M+'lost_steps.rs').read(); s+='\npub(super) fn note_settled(delegate: &PageDelegate, navigation: Option<&WKNavigation>) {\n    eprintln!("AT {} page shown or failed", '+now+');\n    note_settled_was(delegate, navigation);\n}\n'; open(M+'lost_steps.rs','w').write(s)
edit(M+'delegate.rs',('                lost_step.heading_for(entry.retain(), kept.as_bool());','                eprintln!("AT {} heading kept={}", '+now+', kept.as_bool());\n                lost_step.heading_for(entry.retain(), kept.as_bool());'))
H='crates/ardia-app/tests/macos_harnesses/webkit_native.rs'
s=open(H).read(); i=s.index('fn a_lost_history_step_is_not_repeated_after_stop'); t=s[i:]
a='        page::stop(&tab);\n'; assert a in t
t=t.replace(a,'        eprintln!("AT {} Stop, stuck={stuck}", '+now+');\n'+a,1).replace('        page::go_back(&tab);\n','        eprintln!("AT {} Back", '+now+');\n        page::go_back(&tab);\n',1)
s=s[:i]+t; a='            unsafe { notify_post('; assert s.count(a)==1
s=s.replace(a,'            eprintln!("AT {} low memory posted", '+now+');\n'+a); open(H,'w').write(s)
P
run() { ARDIA_WEBKIT_NATIVE_PART=last perl -e 'alarm shift; exec @ARGV' 150 "$BIN" webkit_native --only=lost_ > "$W/log" 2>&1; }
cargo test --locked -p ardia-app --test macos_harnesses --no-run --message-format=json > "$W/build" 2> "$W/err" || { tail -40 "$W/err"; exit 1; }
BIN=$(python3 -c 'import json,sys
for l in open(sys.argv[1]):
    try: d=json.loads(l)
    except ValueError: continue
    if d.get("executable") and d["target"]["name"]=="macos_harnesses": print(d["executable"])' "$W/build" | tail -1); echo "binary $BIN"
cd crates/ardia-app
for load in idle busy; do
  [ $load = busy ] && for i in $(seq $((2 * $(sysctl -n hw.ncpu)))); do yes > /dev/null & done
  ok=0; no=0
  for i in $(seq 25); do if run; then ok=$((ok+1)); else no=$((no+1)); echo "-- $load run $i FAILED"; grep -E "^AT|^FAIL|after Stop" "$W/log" | tail -14; fi; [ $i = 1 ] && { echo "-- $load run 1"; grep -E "^AT|^ok|^FAIL" "$W/log" | tail -12; }; done
  echo "RESULT old test, $load: $ok passed, $no failed"
done
pkill yes; exit 0
