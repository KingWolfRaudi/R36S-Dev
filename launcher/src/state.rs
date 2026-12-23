//! Persistent user state: recently played games and favorites.
//!
//! Stored as a small TSV file so it can be inspected/repaired from a shell:
//!   recent<TAB>system<TAB>title<TAB>path
//!   fav<TAB>system<TAB>title<TAB>path

use std::fs;
use std::path::{Path, PathBuf};

pub const MAX_RECENTS: usize = 20;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GameRef {
    pub system: String,
    pub title: String,
    pub path: String,
}

#[derive(Debug, Default)]
pub struct UserState {
    pub path: PathBuf,
    pub recents: Vec<GameRef>,
    pub favorites: Vec<GameRef>,
}

impl UserState {
    pub fn load(path: PathBuf) -> Self {
        let mut st = Self {
            path,
            recents: Vec::new(),
            favorites: Vec::new(),
        };
        if let Ok(text) = fs::read_to_string(&st.path) {
            let (recents, favorites) = parse_state(&text);
            st.recents = recents;
            st.favorites = favorites;
        }
        st
    }

    pub fn save(&self) {
        if let Some(parent) = self.path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let _ = fs::write(&self.path, encode_state(&self.recents, &self.favorites));
    }

    pub fn record_recent(&mut self, g: &GameRef) {
        self.recents
            .retain(|r| !(r.system == g.system && r.path == g.path));
        self.recents.insert(0, g.clone());
        self.recents.truncate(MAX_RECENTS);
        self.save();
    }

    /// Returns true if the game is now a favorite, false if it was removed.
    pub fn toggle_favorite(&mut self, g: &GameRef) -> bool {
        if self.is_favorite(g) {
            self.favorites
                .retain(|r| !(r.system == g.system && r.path == g.path));
            self.save();
            false
        } else {
            self.favorites.insert(0, g.clone());
            self.save();
            true
        }
    }

    pub fn is_favorite(&self, g: &GameRef) -> bool {
        self.favorites
            .iter()
            .any(|r| r.system == g.system && r.path == g.path)
    }
}

fn encode_state(recents: &[GameRef], favorites: &[GameRef]) -> String {
    let mut out = String::new();
    for (tag, list) in [("recent", recents), ("fav", favorites)] {
        for g in list {
            out.push_str(tag);
            out.push('\t');
            out.push_str(&g.system);
            out.push('\t');
            out.push_str(&g.title.replace(['\t', '\n'], " "));
            out.push('\t');
            out.push_str(&g.path.replace(['\t', '\n'], " "));
            out.push('\n');
        }
    }
    out
}

fn parse_state(text: &str) -> (Vec<GameRef>, Vec<GameRef>) {
    let mut recents = Vec::new();
    let mut favorites = Vec::new();
    for line in text.lines() {
        let mut parts = line.splitn(4, '\t');
        let (Some(tag), Some(system), Some(title), Some(path)) =
            (parts.next(), parts.next(), parts.next(), parts.next())
        else {
            continue;
        };
        if system.is_empty() || path.is_empty() {
            continue;
        }
        let g = GameRef {
            system: system.to_string(),
            title: title.to_string(),
            path: path.to_string(),
        };
        match tag {
            "recent" => {
                if recents.len() < MAX_RECENTS && !recents.contains(&g) {
                    recents.push(g);
                }
            }
            "fav" => {
                if !favorites.contains(&g) {
                    favorites.push(g);
                }
            }
            _ => {}
        }
    }
    (recents, favorites)
}

/// Default state file location, overridable with `R36S_LAUNCHER_STATE`.
pub fn default_state_path() -> PathBuf {
    if let Ok(p) = std::env::var("R36S_LAUNCHER_STATE") {
        if !p.is_empty() {
            return PathBuf::from(p);
        }
    }
    PathBuf::from("/storage/.config/r36s-launcher/state.tsv")
}

#[allow(dead_code)]
pub fn exists(p: &Path) -> bool {
    p.exists()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn g(n: &str) -> GameRef {
        GameRef {
            system: "ports".into(),
            title: format!("Game {n}"),
            path: format!("/storage/roms/ports/Game {n}.sh"),
        }
    }

    #[test]
    fn roundtrip_state() {
        let recents = vec![g("1"), g("2")];
        let favorites = vec![g("3")];
        let text = encode_state(&recents, &favorites);
        let (r, f) = parse_state(&text);
        assert_eq!(r, recents);
        assert_eq!(f, favorites);
    }

    #[test]
    fn parse_skips_garbage_and_handles_tabs_in_title() {
        let text = "garbage\nrecent\tports\tT\t/storage/x.sh\nfav\t\tT\t/p\nfav\tports\ttitle\t/path\n";
        let (r, f) = parse_state(text);
        assert_eq!(r.len(), 1);
        assert_eq!(r[0].title, "T");
        assert_eq!(f.len(), 1);
        assert_eq!(f[0].title, "title");
        assert_eq!(f[0].path, "/path");
    }

    #[test]
    fn recents_move_to_front_and_dedupe() {
        let dir = std::env::temp_dir().join(format!("r36s-state-test-{}", std::process::id()));
        let path = dir.join("state.tsv");
        let _ = fs::remove_file(&path);
        let mut st = UserState::load(path.clone());
        st.record_recent(&g("1"));
        st.record_recent(&g("2"));
        st.record_recent(&g("1"));
        assert_eq!(st.recents.len(), 2);
        assert_eq!(st.recents[0], g("1"));
        let reloaded = UserState::load(path.clone());
        assert_eq!(reloaded.recents, st.recents);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn recents_capped_at_max() {
        let dir = std::env::temp_dir().join(format!("r36s-state-cap-{}", std::process::id()));
        let path = dir.join("state.tsv");
        let _ = fs::remove_file(&path);
        let mut st = UserState::load(path.clone());
        for i in 0..(MAX_RECENTS + 5) {
            st.record_recent(&g(&i.to_string()));
        }
        assert_eq!(st.recents.len(), MAX_RECENTS);
        assert_eq!(st.recents[0], g("24"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn favorite_toggle() {
        let dir = std::env::temp_dir().join(format!("r36s-state-fav-{}", std::process::id()));
        let path = dir.join("state.tsv");
        let _ = fs::remove_file(&path);
        let mut st = UserState::load(path.clone());
        assert!(!st.is_favorite(&g("1")));
        assert!(st.toggle_favorite(&g("1")));
        assert!(st.is_favorite(&g("1")));
        let reloaded = UserState::load(path.clone());
        assert!(reloaded.is_favorite(&g("1")));
        assert!(!st.toggle_favorite(&g("1")));
        assert!(!st.is_favorite(&g("1")));
        let _ = fs::remove_dir_all(&dir);
    }
}
