use std::collections::BTreeSet;
use std::sync::Arc;

use ardia_state::actions::{Action, GroupPatch, NewTab};
use ardia_state::groups::{TabGroup, pinned_group_members};
use ardia_state::model::TabPin;
use ardia_state::sync_engine::IndexSet;
use ardia_state::sync_engine::scope::{ApplyRecords, ScopeState, SyncRecord};
use ardia_state::{BrowserState, GroupId, TabId, WindowId};
use serde_json::{Value, json};

use super::apply::pinned_state;
use super::{PIN_GROUP, PIN_HOME, PIN_NEST_GROUP, PIN_NEST_TAB, PIN_TAB};
use crate::rebase_tests::default_profile;
use crate::tests::{Mac, mac, open_win, pstr, tmp};

const MAIL: &str = "https://mail.example/";
const DOCS: &str = "https://docs.example/";
const NEWS: &str = "https://news.example/";
const CHANGED: &str = "https://changed.example/";
const OTHER: &str = "https://other.example/";

fn edit(m: &Mac, action: Action) {
    let before = m.store.snapshot();
    m.store.dispatch(action).unwrap();
    m.engine.note_pin_choices(&before, &m.store.snapshot());
}

fn open(m: &Mac, window: &WindowId, url: &str) -> TabId {
    let tab = NewTab {
        url: Some(url.into()),
        ..NewTab::default()
    };
    let window = window.clone();
    let made = m.store.dispatch(Action::NewTab { window, tab }).unwrap();
    made.tab.unwrap()
}

fn pin_and_folder(m: &Mac) {
    let window = open_win(&m.store, &default_profile(), Some(OTHER));
    let tab = open(m, &window, MAIL);
    let pin = Some(TabPin::Row);
    edit(m, Action::SetPin { tab, pin });
    let group = Action::GroupTabs {
        tabs: vec![open(m, &window, DOCS)],
        name: "Work".into(),
        pinned: true,
    };
    edit(m, group);
}

fn folder_inside_work(m: &Mac) {
    let s = m.store.snapshot();
    let work = s.groups.values().find(|g| g.pinned).unwrap();
    let group = Action::GroupTabs {
        tabs: vec![open(m, &work.window_id, NEWS)],
        name: "Inside".into(),
        pinned: true,
    };
    let made = m.store.dispatch(group).unwrap();
    let group = made.group.unwrap();
    let parent = Some(work.id.clone());
    let nest = Action::MoveGroup {
        group,
        before: None,
        pinned: true,
        parent,
    };
    edit(m, nest);
}

fn settle(macs: &[&Mac]) {
    for _ in 0..6 {
        for m in macs {
            m.cycles(1);
        }
    }
}

fn pins(s: &BrowserState) -> Vec<String> {
    let members = pinned_group_members(&s.groups);
    let pinned = |id: &TabId, pin: bool| pin || members.contains(id);
    let mut seen = BTreeSet::new();
    let mut pins = Vec::new();
    for t in s.tabs.values().filter(|t| pinned(&t.id, t.pin.is_some())) {
        if seen.insert(t.pin_key()) {
            let groups = s.groups.values().filter(|g| g.pinned);
            let holding = groups.filter(|g| g.tab_ids.contains(&t.id));
            let folder = holding.min_by_key(|g| g.tab_ids.len());
            let folder = folder.map_or("", |g| g.name.as_str());
            pins.push(format!("{folder} {}", t.pin_home()));
        }
    }
    pins.sort();
    pins
}

struct Joined {
    macs: [Mac; 3],
    _folders: [tempfile::TempDir; 2],
}

fn pinned_tab(m: &Mac, home: &str) -> TabId {
    let s = m.store.snapshot();
    let members = pinned_group_members(&s.groups);
    let pinned = s
        .tabs
        .values()
        .filter(|t| t.pin.is_some() || members.contains(&t.id));
    let mut mine = pinned.filter(|t| t.pin_home() == home);
    mine.next().expect(home).id.clone()
}

fn change_mail_and_work(m: &Mac) {
    let tab = pinned_tab(m, MAIL);
    let url = Some(CHANGED.to_owned());
    edit(m, Action::SetPinnedUrl { tab, url });
    let s = m.store.snapshot();
    let mut folders = s.groups.values();
    let work = folders.find(|g| g.pinned && g.name == "Work");
    let group = work.expect("Work came along").id.clone();
    let patch = GroupPatch {
        name: Some("Team".into()),
        ..GroupPatch::default()
    };
    edit(m, Action::UpdateGroup { group, patch });
}

fn move_mail_into_a_folder(m: &Mac) {
    let group = Action::GroupTabs {
        tabs: vec![pinned_tab(m, MAIL)],
        name: "Later".into(),
        pinned: true,
    };
    edit(m, group);
}

fn third_computer_joins(while_away: impl Fn(&[Mac; 3])) -> Joined {
    let folders = [tmp(), tmp()];
    let [first, second] = folders.each_ref().map(|folder| pstr(folder.path()));
    let macs = [mac("pc-a"), mac("pc-b"), mac("pc-c")];
    let [a, b, c] = &macs;
    for m in [a, b] {
        pin_and_folder(m);
        folder_inside_work(m);
    }
    open_win(&c.store, &default_profile(), Some(OTHER));
    b.engine.turn_on(&first).unwrap();
    b.cycles(2);
    c.engine.enter_phrase(&first, &b.words()).unwrap();
    settle(&[c, b]);
    b.engine.stop(false);
    c.engine.stop(false);
    while_away(&macs);
    a.engine.turn_on(&second).unwrap();
    a.cycles(2);
    b.engine.enter_phrase(&second, &a.words()).unwrap();
    settle(&[b, a]);
    c.engine.enter_phrase(&second, &a.words()).unwrap();
    settle(&[c, b, a]);
    Joined {
        macs,
        _folders: folders,
    }
}

#[test]
fn what_a_computer_changed_before_it_joins_last_replaces_nothing_and_doubles_nothing() {
    type Change = fn(&Mac);
    let work = format!("Work {DOCS}");
    let inside = format!("Inside {NEWS}");
    let nothing: Change = |_| ();
    let cases: [(&str, Change, Vec<String>); 3] = [
        (
            "nothing",
            nothing,
            vec![format!(" {MAIL}"), inside.clone(), work.clone()],
        ),
        (
            "changed",
            change_mail_and_work,
            vec![
                format!(" {CHANGED}"),
                format!(" {MAIL}"),
                inside.clone(),
                format!("Team {DOCS}"),
            ],
        ),
        (
            "moved",
            move_mail_into_a_folder,
            vec![inside, format!("Later {MAIL}"), work],
        ),
    ];
    for (name, change, want) in cases {
        let all = third_computer_joins(|macs| change(&macs[2]));
        for m in &all.macs {
            assert_eq!(pins(&m.store.snapshot()), want, "{name}, {}", m.name);
        }
    }
}

#[test]
fn a_folder_with_another_name_and_other_pages_is_another_folder() {
    const PLAN: &str = "https://plan.example/";
    let all = third_computer_joins(|macs| {
        let c = &macs[2];
        change_mail_and_work(c);
        let s = c.store.snapshot();
        let team = s.groups.values().find(|g| g.name == "Team").unwrap();
        let tabs = vec![open(c, &team.window_id, PLAN)];
        let group = team.id.clone();
        edit(c, Action::DropIntoGroup { group, tabs });
        for home in [NEWS, NEWS, DOCS] {
            let tabs = vec![pinned_tab(c, home)];
            edit(c, Action::RemoveFromGroups { tabs });
        }
        let left = [format!(" {CHANGED}"), format!("Team {PLAN}")];
        assert_eq!(pins(&c.store.snapshot()), left);
    });
    let want = [
        format!(" {CHANGED}"),
        format!(" {MAIL}"),
        format!("Inside {NEWS}"),
        format!("Team {PLAN}"),
        format!("Work {DOCS}"),
    ];
    for m in &all.macs {
        assert_eq!(pins(&m.store.snapshot()), want, "{}", m.name);
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Held {
    Synced,
    Removed,
    NeverSynced,
}

fn synced(s: &BrowserState, records: &[(String, Value)], changed: &[String]) -> BrowserState {
    let mut scope = ScopeState::default();
    for (key, v) in records {
        let record = SyncRecord {
            h: "0000000000002-0000-other".into(),
            v: v.clone(),
            o: ("other".into(), 2),
        };
        scope.records.insert(key.clone(), record);
    }
    let held = || false;
    let records = ApplyRecords::new(&scope, 2, 0, true, &held);
    let visible = scope.visible("pin");
    let changed: IndexSet<String> = changed.iter().cloned().collect();
    let applied = pinned_state(s, &default_profile(), &visible, &changed, &records);
    applied.expect("a window to put pins in").state
}

fn one_pin_with_another_key() -> (BrowserState, TabId) {
    let m = mac("pc-held");
    let window = open_win(&m.store, &default_profile(), Some(OTHER));
    let tab = open(&m, &window, MAIL);
    let pin = Some(TabPin::Row);
    let id = tab.clone();
    edit(&m, Action::SetPin { tab, pin });
    let mut s = (*m.store.snapshot()).clone();
    let tabs = Arc::make_mut(&mut s.tabs);
    Arc::make_mut(tabs.get_mut(&id).unwrap()).pin_key = Some("held".into());
    (s, id)
}

fn held_record(held: Held, prefix: &str, value: Value) -> Vec<(String, Value)> {
    let key = format!("{prefix}held");
    match held {
        Held::Synced => vec![(key, value)],
        Held::Removed => vec![(key, Value::Null)],
        Held::NeverSynced => Vec::new(),
    }
}

#[test]
fn a_pin_under_an_old_key_reuses_a_tab_only_if_the_pin_it_holds_was_removed() {
    for held in [Held::Synced, Held::Removed, Held::NeverSynced] {
        let (s, id) = one_pin_with_another_key();
        let pin = |url: &str| json!({"u": url, "ti": "Page", "pos": "a0"});
        let arrives = format!("{PIN_TAB}{id}");
        let mut records = held_record(held, PIN_TAB, pin(MAIL));
        records.push((arrives.clone(), pin(CHANGED)));
        let after = synced(&s, &records, &[arrives]);
        let pinned = after.tabs.values().filter(|t| t.pin.is_some());
        let keys: BTreeSet<&str> = pinned.map(|t| t.pin_key()).collect();
        if held == Held::Removed {
            assert_eq!(keys.len(), 1, "{held:?}: {keys:?}");
        } else {
            assert_eq!(keys, BTreeSet::from(["held", id.as_str()]), "{held:?}");
            assert_eq!(after.tabs[&id].pin_home(), MAIL, "{held:?}");
        }
    }
}

#[test]
fn a_pin_under_an_old_key_with_the_same_address_is_the_same_pin() {
    let (s, id) = one_pin_with_another_key();
    let pin = json!({"u": MAIL, "ti": "Mail", "pos": "a0"});
    let arrives = format!("{PIN_TAB}{id}");
    let records = [
        (format!("{PIN_TAB}held"), pin.clone()),
        (arrives.clone(), pin),
    ];
    let after = synced(&s, &records, &[arrives]);
    let pinned = after.tabs.values().filter(|t| t.pin.is_some());
    assert_eq!(pinned.count(), 1);
}

#[test]
fn a_page_in_a_folder_that_was_browsed_on_from_is_still_the_same_pin() {
    let (s, group, docs) = one_folder_with_another_key();
    let mut s = s;
    let tabs = Arc::make_mut(&mut s.tabs);
    Arc::make_mut(tabs.get_mut(&docs).unwrap()).pin_key = Some("page".into());
    let folder = json!({"n": "Work", "pos": "a1"});
    let page = |url: &str| json!({"u": url, "ti": "Docs", "pos": "a0", "g": "held"});
    let arrives = format!("{PIN_TAB}{docs}");
    let records = [
        (format!("{PIN_GROUP}held"), folder),
        (format!("{PIN_TAB}page"), page(DOCS)),
        (arrives.clone(), page("https://docs.example/read/7")),
        (format!("{PIN_HOME}{docs}"), json!(DOCS)),
    ];
    let after = synced(&s, &records, &[arrives]);
    assert_eq!(after.groups[&group].tab_ids, [docs]);
}

#[test]
fn an_old_key_that_is_removed_leaves_the_pin_in_its_tab_alone() {
    let (s, id) = one_pin_with_another_key();
    let mail = json!({"u": MAIL, "ti": "Mail", "pos": "a0"});
    let old = format!("{PIN_TAB}{id}");
    let records = [(format!("{PIN_TAB}held"), mail), (old.clone(), Value::Null)];
    let after = synced(&s, &records, &[old]);
    assert!(after.tabs[&id].pin.is_some());
    assert_eq!(after.tabs[&id].pin_key(), "held");
}

fn one_folder_with_another_key() -> (BrowserState, GroupId, TabId) {
    let m = mac("pc-held");
    pin_and_folder(&m);
    let mut s = (*m.store.snapshot()).clone();
    let id: GroupId = s.groups.keys().next().unwrap().clone();
    let docs = s.groups[&id].tab_ids[0].clone();
    let groups = Arc::make_mut(&mut s.groups);
    Arc::make_mut(groups.get_mut(&id).unwrap()).pin_key = Some("held".into());
    (s, id, docs)
}

#[test]
fn a_folder_under_an_old_key_reuses_a_folder_only_if_the_one_it_holds_was_removed() {
    for held in [Held::Synced, Held::Removed, Held::NeverSynced] {
        let (s, id, docs) = one_folder_with_another_key();
        let look = |name: &str| json!({"n": name, "pos": "a1"});
        let member =
            |url: &str, group: &str| json!({"u": url, "ti": "Page", "pos": "a0", "g": group});
        let arrives = [format!("{PIN_GROUP}{id}"), format!("{PIN_TAB}arrives")];
        let mut records = held_record(held, PIN_GROUP, look("Work"));
        if held == Held::Synced {
            records.push((format!("{PIN_TAB}{docs}"), member(DOCS, "held")));
        }
        records.push((arrives[0].clone(), look("Team")));
        records.push((arrives[1].clone(), member(NEWS, id.as_str())));
        let after = synced(&s, &records, &arrives);
        let names: BTreeSet<&str> = after.groups.values().map(|g| g.name.as_str()).collect();
        if held == Held::Removed {
            assert_eq!(names, BTreeSet::from(["Team"]), "{held:?}");
        } else {
            assert_eq!(names, BTreeSet::from(["Team", "Work"]), "{held:?}");
            assert_eq!(after.groups[&id].name, "Work", "{held:?}");
        }
    }
}

#[test]
fn a_folder_under_an_old_key_with_the_same_name_or_a_page_in_common_is_the_same_folder() {
    for (name, url, nested) in [
        ("Work", NEWS, false),
        ("Team", DOCS, false),
        ("Team", DOCS, true),
    ] {
        let (s, id, docs) = one_folder_with_another_key();
        let look = |name: &str| json!({"n": name, "pos": "a1"});
        let arrives = format!("{PIN_GROUP}{id}");
        let page =
            |group: &str, url: &str| json!({"u": url, "ti": "Page", "pos": "a0", "g": group});
        let outer = if nested { "outer" } else { id.as_str() };
        let mut records = vec![
            (format!("{PIN_GROUP}held"), look("Work")),
            (format!("{PIN_TAB}{docs}"), page("held", DOCS)),
            (format!("{PIN_TAB}arrives"), page(outer, url)),
        ];
        if nested {
            records.push((format!("{PIN_GROUP}outer"), look("Outer")));
            let inner = json!({"n": name, "p": "outer", "pos": "a1"});
            records.push((format!("{PIN_NEST_GROUP}{id}"), inner));
            let member = json!({"g": id.as_str(), "pos": "a0"});
            records.push((format!("{PIN_NEST_TAB}arrives"), member));
        } else {
            records.push((arrives, look(name)));
        }
        let changed: Vec<String> = records.iter().skip(2).map(|r| r.0.clone()).collect();
        let after = synced(&s, &records, &changed);
        let named = |g: &&Arc<TabGroup>| g.name == "Work" || g.name == "Team";
        let found: Vec<&str> = after
            .groups
            .values()
            .filter(named)
            .map(|g| g.name.as_str())
            .collect();
        assert_eq!(found.len(), 1, "{name}, {url}, nested {nested}: {found:?}");
    }
}
