
#[test]
fn trace_unsplit() {
    let mut scene = Scene::with_a_pinned_folder();
    for turn in [(Step::Split, OUTER, 0), (Step::MovePageOut, OUTER, 0), (Step::SplitWithTabOutside, OUTER, 1), (Step::Unsplit, OUTER, 1)] {
        scene = scene.after(turn).unwrap();
        println!("TRACE == {turn:?}");
        for g in scene.w.state.groups.values() { println!("TRACE   {} {} pinned={} key={} {:?}", g.window_id, g.id, g.pinned, g.pin_key(), g.tab_ids); }
        for w in scene.w.state.windows.values() { for t in &w.tab_ids { let t = &scene.w.state.tabs[t]; println!("TRACE     {} {} key={} url={:?} {:?}", w.id, t.id, t.pin_key(), t.url, t.page.kind); } }
        for v in scene.w.state.splits.values() { println!("TRACE   split {:?} origins {:?}", v.tab_ids(), v.origins); }
    }
}
