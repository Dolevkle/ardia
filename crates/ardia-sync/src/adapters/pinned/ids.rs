use std::collections::HashMap;
use std::sync::Arc;

use ardia_state::actions::same_address;
use ardia_state::groups::TabGroup;
use ardia_state::sync_engine::IndexMap;
use ardia_state::sync_engine::scope::ApplyRecords;
use ardia_state::tabs::Tab;
use ardia_state::{BrowserState, ProfileId};
use serde_json::Value;

use super::{PIN_GROUP, PIN_HOME, PIN_NEST_GROUP, PIN_NEST_TAB, PIN_TAB, new_group_id, new_tab_id};

pub(super) struct Ids<'a> {
    visible: &'a IndexMap<String, Value>,
    records: &'a ApplyRecords<'a>,
    pub(super) tab_of_key: HashMap<String, String>,
    pub(super) group_of_key: HashMap<String, String>,
    pub(super) key_of_local: [HashMap<String, String>; 2],
}

impl<'a> Ids<'a> {
    pub(super) fn new(visible: &'a IndexMap<String, Value>, records: &'a ApplyRecords<'a>) -> Self {
        Ids {
            visible,
            records,
            tab_of_key: HashMap::new(),
            group_of_key: HashMap::new(),
            key_of_local: Default::default(),
        }
    }

    fn was_removed(&self, prefixes: &[&str], key: &str) -> bool {
        let mut names = prefixes.iter().map(|prefix| format!("{prefix}{key}"));
        names.any(|name| self.records.known(&name) && !self.visible.contains_key(&name))
    }

    fn arrives_with(&self, prefixes: &[&str], key: &str, field: &str) -> Option<&str> {
        let mut names = prefixes.iter().map(|prefix| format!("{prefix}{key}"));
        let value = names.find_map(|name| self.visible.get(&name))?;
        value.get(field).and_then(Value::as_str)
    }

    fn is_at(&self, key: &str, home: &str) -> bool {
        let page = self.arrives_with(&[PIN_TAB], key, "u");
        let saved = self.records.record(&format!("{PIN_HOME}{key}"));
        let saved = saved.and_then(|record| record.v.as_str());
        let mut addresses = page.into_iter().chain(saved);
        addresses.any(|address| same_address(home, address))
    }

    fn is_another_pin(&self, held: &Tab, key: &str) -> bool {
        held.pin_key() != key
            && !self.was_removed(&[PIN_TAB], held.pin_key())
            && !self.is_at(key, held.pin_home())
    }

    fn is_another_folder(&self, s: &BrowserState, held: &TabGroup, key: &str) -> bool {
        let folders = [PIN_GROUP, PIN_NEST_GROUP];
        held.pin_key() != key
            && !self.was_removed(&folders, held.pin_key())
            && self.arrives_with(&folders, key, "n") != Some(held.name.as_str())
            && !self.shares_a_page(s, held, key)
    }

    fn shares_a_page(&self, s: &BrowserState, held: &TabGroup, key: &str) -> bool {
        let tabs = held.tab_ids.iter().filter_map(|id| s.tabs.get(id));
        let homes: Vec<&str> = tabs.map(|t| t.pin_home()).collect();
        let is_inside = |v: &Value| v.get("g").and_then(Value::as_str) == Some(key);
        let inside = self.visible.iter().filter(|(_, v)| is_inside(v));
        let mut pages = inside.filter_map(|(name, _)| {
            let page = name.strip_prefix(PIN_TAB);
            page.or_else(|| name.strip_prefix(PIN_NEST_TAB))
        });
        pages.any(|page| homes.iter().any(|home| self.is_at(page, home)))
    }

    fn local(&mut self, groups: bool, taken: bool, key: &str) -> String {
        let map = if groups {
            &mut self.group_of_key
        } else {
            &mut self.tab_of_key
        };
        let id = match (taken, groups) {
            (true, true) => new_group_id().to_string(),
            (true, false) => new_tab_id().to_string(),
            (false, _) => key.to_owned(),
        };
        map.insert(key.to_owned(), id.clone());
        if id != key {
            self.key_of_local[usize::from(groups)].insert(id.clone(), key.to_owned());
        }
        id
    }

    pub(super) fn key_of<'b>(&'b self, groups: bool, id: &'b str) -> &'b str {
        self.key_of_local[usize::from(groups)]
            .get(id)
            .map_or(id, String::as_str)
    }
}

pub(super) fn tid(ids: &mut Ids, s: &BrowserState, profile: &ProfileId, key: &str) -> String {
    if let Some(known) = ids.tab_of_key.get(key) {
        return known.clone();
    }
    let is_other = |t: &Arc<Tab>| t.profile_id != *profile || ids.is_another_pin(t, key);
    let taken = s.tabs.get(key).is_some_and(is_other);
    ids.local(false, taken, key)
}

pub(super) fn gid(ids: &mut Ids, s: &BrowserState, profile: &ProfileId, key: &str) -> String {
    if let Some(known) = ids.group_of_key.get(key) {
        return known.clone();
    }
    let is_other = |g: &Arc<TabGroup>| {
        g.profile_id != *profile || !g.pinned || ids.is_another_folder(s, g, key)
    };
    let taken = s.groups.get(key).is_some_and(is_other);
    ids.local(true, taken, key)
}
