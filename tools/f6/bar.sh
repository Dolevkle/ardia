set -uo pipefail
sw_vers -productVersion; W=$(mktemp -d); F=crates/ardia-engine/tests/appkit_main_thread/cases.rs
python3 - <<'P'
import re
p='crates/ardia-engine/tests/appkit_main_thread/cases.rs'; s=open(p).read()
a='    fn menu_items_are_greyed_in_place(mtm: MainThreadMarker) -> Result<(), String> {\n'; assert s.count(a)==1
probe='''    fn f6_time(_: MainThreadMarker) -> Result<(), String> {
        use std::time::Instant;
        let ms = |from: Instant| from.elapsed().as_secs_f64() * 1e3;
        for (total, folders) in [(0usize, 1usize), (300, 15), (1000, 40), (3000, 100), (10000, 300)] {
            let make = |edited: usize| {
                let per = total.div_ceil(folders.max(1));
                let mut id = 0;
                let bar: Vec<MenuBookmark> = (0..folders).filter(|_| total > 0).map(|f| MenuBookmark {
                    id: format!("f{f}"), title: format!("Folder {f}"), url: None,
                    children: Some((0..per).map(|_| { id += 1; MenuBookmark { id: format!("b{id}"), title: if id == edited { "Edited".into() } else { format!("A saved page with a usual title {id}") }, url: Some(format!("https://example.com/path/{id}")), children: None } }).collect()),
                }).collect();
                MenuContext { bookmarks: MenuBookmarks { bar, ..MenuBookmarks::default() }.into(), ..context() }
            };
            let first = dia_menu_bar(&make(0)); first.install().map_err(|e| e.to_string())?;
            let mut rows = Vec::new();
            for round in 0..5usize {
                let contextual = make(round + 1);
                let t = Instant::now(); let edited = dia_menu_bar(&contextual); let model = ms(t);
                let t = Instant::now(); edited.install().map_err(|e| e.to_string())?; let install = ms(t);
                let mut other = contextual.clone(); other.recently_closed = vec![ardia_engine::macos::menu::MenuEntry { id: format!("c{round}"), title: format!("Closed {round}"), current: false }];
                let changed = dia_menu_bar(&other); let t = Instant::now(); changed.install().map_err(|e| e.to_string())?; let closed = ms(t);
                rows.push((model, install, closed));
            }
            let mid = |pick: fn(&(f64, f64, f64)) -> f64| { let mut all: Vec<f64> = rows.iter().map(pick).collect(); all.sort_by(f64::total_cmp); (all[2], all[4]) };
            let (m, i, c) = (mid(|r| r.0), mid(|r| r.1), mid(|r| r.2));
            println!("F6 {total:>6} bookmarks | build the list {:.1} (max {:.1}) | install after a bookmark edit {:.1} (max {:.1}) | install after a tab closed {:.1} (max {:.1}) ms", m.0, m.1, i.0, i.1, c.0, c.1);
        }
        Ok(())
    }

'''
s=s.replace(a,probe+a)
m=re.search(r'\n[ \t]*\(\s*"menu items are greyed in place",\s*menu_items_are_greyed_in_place,\s*\),',s); assert m,'no list entry'
s=s.replace(m[0],m[0].replace('menu_items_are_greyed_in_place','f6_time').replace('greyed in place','timed')+m[0],1); n='let checks: [(&str, Check); 26] = ['; assert s.count(n)==1; s=s.replace(n,n.replace('26','27')); open(p,'w').write(s)
P
run() { perl -e 'alarm shift; exec @ARGV' 1500 cargo test --locked -p ardia-engine --release --test appkit_main_thread > "$W/log" 2>&1; echo "exit $?"; grep -E "^F6" "$W/log" >> "$W/seen"; grep -E "^F6|^error|FAIL|panicked|-->" "$W/log" | cut -c1-260 | head -30; }
echo "== calm"; run
echo "== busy"; n=$(sysctl -n hw.ncpu); for i in $(seq $((n * 2))); do yes > /dev/null & done; run; kill $(jobs -p) 2>/dev/null; [ "$(cat "$W/seen" 2>/dev/null | wc -l)" -ge 10 ] || { echo "NOTHING MEASURED"; exit 1; }; exit 0
