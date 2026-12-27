set -uo pipefail
W=$(mktemp -d); true
python3 - <<'P'
import re
now='std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_millis() % 1_000_000'
M='crates/ardia-webkit/src/page/macos/'
def edit(p,*pairs):
    s=open(p).read()
    for a,b in pairs:
        assert s.count(a)==1,(p,s.count(a),a[:70]); s=s.replace(a,b)
    open(p,'w').write(s)
say=lambda t,*a: 'eprintln!("AT {} '+t+'", '+', '.join([now,*a])+');'
edit(M+'lost_steps.rs',
('    let steps = unsafe { action.navigationType() } == WKNavigationType::BackForward;\n','    let steps = unsafe { action.navigationType() } == WKNavigationType::BackForward;\n    '+say('question step={steps} main={}','main_frame_url(action).is_some()')+'\n'),
('            .allowed(|navigation| is(navigation, asked));\n','            .allowed(|navigation| is(navigation, asked));\n        '+say('allowed watched={}','wait.is_some()')+'\n'),
('    lost_step.started(|asked| is(asked, navigation));\n','    '+say('start')+'\n    lost_step.started(|asked| is(asked, navigation));\n'),
('    lost_step.settled(|asked| is(asked, navigation));\n','    '+say('commit or fail')+'\n    lost_step.settled(|asked| is(asked, navigation));\n'),
('    if main {\n','    '+say('response main={main}')+'\n    if main {\n'),
('    if progress > PROGRESS_BEFORE_START {\n','    '+say('progress {progress:.2}')+'\n    if progress > PROGRESS_BEFORE_START {\n'),
('    if !still_loading(&web) || another_runs || stop_waits || newer_waits {\n','    '+say('look again loading={} another={another_runs} stop={stop_waits} newer={newer_waits} progress={:.2}','still_loading(&web)','unsafe { web.estimatedProgress() }')+'\n    if !still_loading(&web) || another_runs || stop_waits || newer_waits {\n'),
('        queue_delegate_step(delegate, Step::RepeatLost);\n','        '+say('second try')+'\n        queue_delegate_step(delegate, Step::RepeatLost);\n'))
edit(M+'gate.rs',('                    lost_step.went_again(sent.clone());\n','                    '+say('went again sent={}','sent.is_some()')+'\n                    lost_step.went_again(sent.clone());\n'))
edit(M+'delegate.rs',('                lost_step.heading_for(entry.retain(), kept.as_bool());','                '+say('heading kept={}','kept.as_bool()')+'\n                lost_step.heading_for(entry.retain(), kept.as_bool());'))
edit('crates/ardia-app/tests/macos_harnesses/webkit_native.rs',
('            wait(60, || {\n                page::document_count(&tab) > before && settled_on(path)','            wait(12, || {\n                page::document_count(&tab) > before && settled_on(path)'),
('            let came = placed && arrives(path, &|| step(&tab, &web));\n',"""            eprintln!("STEP {name}");
            let began = Instant::now();
            let came = placed && arrives(path, &|| step(&tab, &web));
            eprintln!("TOOK lost {name} {:.1} s came={came}", began.elapsed().as_secs_f64());
            if placed && !came {
                let process: i32 = unsafe { msg_send![&*web, _webProcessIdentifier] };
                let ps = std::process::Command::new("/bin/ps").args(["-o", "state=,pri=,pcpu=,time=", "-p", &process.to_string()]).output();
                eprintln!("DIAG process {process}: {}", ps.map(|o| String::from_utf8_lossy(&o.stdout).trim().to_owned()).unwrap_or_default());
                let sample = std::process::Command::new("/usr/bin/sample").args([&process.to_string(), "1", "-mayDie"]).output();
                for line in sample.map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default().lines().skip_while(|l| !l.contains("Call graph")).take(34) { eprintln!("DIAG {}", line.chars().take(150).collect::<String>()); }
                let answered = Arc::new(std::sync::atomic::AtomicBool::new(false));
                let told = answered.clone();
                page::evaluate(&tab, "1", Box::new(move |_| told.store(true, std::sync::atomic::Ordering::Release)));
                eprintln!("DIAG page answers script={}", wait(5, || answered.load(std::sync::atomic::Ordering::Acquire)));
                eprintln!("DIAG now {}", load_state(&tab));
                let again = arrives(path, &|| { if let Some(entry) = &target { let _: Option<Retained<AnyObject>> = unsafe { msg_send![&*web, goToBackForwardListItem: &**entry] }; } });
                eprintln!("DIAG third try came={again} {}", load_state(&tab));
                if !again {
                    let loaded = arrives(path, &|| page::load(&tab, &format!("{base}{path}")));
                    eprintln!("DIAG loading the address came={loaded} {}", load_state(&tab));
                }
            }
"""))
P
cat > "$W/cut.py" <<'P'
import sys
L=open(sys.argv[1],errors="replace").read().split("\n")
bad=next((i for i,l in enumerate(L) if (l.startswith("TOOK lost") and "came=false" in l) or "lost=false, came=true" in l),None)
if bad is not None:
    start=max([i for i in range(bad) if L[i].startswith("STEP ")] or [0])
    print("\n".join(l[:170] for l in L[start:] if l.startswith(("STEP","AT","DIAG","TOOK")) or "came=true," in l )[:9000])
P
run() { ARDIA_WEBKIT_NATIVE_PART=last perl -e 'alarm shift; exec @ARGV' 700 "$BIN" webkit_native --only=lost_the_copy > "$W/log" 2>&1; }
cargo test --locked -p ardia-app --test macos_harnesses --no-run --message-format=json > "$W/build" 2> "$W/err" || { tail -40 "$W/err"; exit 1; }
BIN=$(python3 -c 'import json,sys
for l in open(sys.argv[1]):
    try: d=json.loads(l)
    except ValueError: continue
    if d.get("executable") and d["target"]["name"]=="macos_harnesses": print(d["executable"])' "$W/build" | tail -1); echo "binary $BIN"
cd crates/ardia-app
for load in half; do
  N=$(sysctl -n hw.ncpu); for i in $(seq $([ $load = half ] && echo $N || echo $N)); do yes > /dev/null & done
  ok=0; no=0
  for i in $(seq 40); do if run; ! grep -q "^FAIL" "$W/log"; then ok=$((ok+1)); else no=$((no+1)); echo "-- $load run $i FAILED"; python3 "$W/cut.py" "$W/log"; fi; [ $i = 1 ] && { echo "-- $load run 1"; grep -E "^AT|^ok|^FAIL" "$W/log" | tail -12; }; done
  echo "RESULT six kinds of steps, $load: $ok passed, $no failed"
done
pkill yes; exit 0
