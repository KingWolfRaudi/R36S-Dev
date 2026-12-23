//! Catalog: reads ROCKNIX EmulationStation system definitions
//! (/usr/config/emulationstation/es_systems.cfg) and scans the ROM directories.
//! Games are launched using the same command template EmulationStation uses
//! (`runemu.sh ...` / `es-run ...`), filling %ROM%, %SYSTEM%, %CORE%, %EMULATOR%.

use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};

#[derive(Debug, Clone)]
pub struct SystemDef {
    pub name: String,
    pub fullname: String,
    pub path: String,
    pub extensions: Vec<String>,
    pub command: String,
    pub default_emulator: Option<String>,
    pub default_core: Option<String>,
}

#[derive(Debug, Clone)]
pub struct Game {
    pub title: String,
    pub path: PathBuf,
    /// `name` of the system definition that owns this game (recents/favorites).
    pub system: String,
}

#[derive(Debug, Clone)]
pub struct SystemEntry {
    pub def: SystemDef,
    pub games: Vec<Game>,
}

pub fn load_systems(cfg_path: &Path) -> Result<Vec<SystemDef>> {
    let text = fs::read_to_string(cfg_path)
        .with_context(|| format!("reading {}", cfg_path.display()))?;
    let doc = roxmltree::Document::parse(&text).context("parsing es_systems.cfg")?;
    let mut out = Vec::new();
    for sys in doc
        .descendants()
        .filter(|n| n.has_tag_name("system"))
    {
        let child_text = |tag: &str| -> Option<String> {
            sys.children()
                .find(|c| c.has_tag_name(tag))
                .and_then(|c| c.text())
                .map(|s| s.trim().to_string())
        };
        let name = match child_text("name") {
            Some(n) if !n.is_empty() => n,
            _ => continue,
        };
        let fullname = child_text("fullname").unwrap_or_else(|| name.clone());
        let path = child_text("path").unwrap_or_default();
        let command = child_text("command").unwrap_or_default();
        let extensions = child_text("extension")
            .unwrap_or_default()
            .split_whitespace()
            .map(|e| {
                let e = e.to_ascii_lowercase();
                if e.starts_with('.') {
                    e
                } else {
                    format!(".{e}")
                }
            })
            .collect();

        // Pick default emulator/core: first emulator, its default core or first core.
        let mut default_emulator = None;
        let mut default_core = None;
        if let Some(emulators) = sys.children().find(|c| c.has_tag_name("emulators")) {
            for emu in emulators.children().filter(|c| c.has_tag_name("emulator")) {
                let emu_name = emu.attribute("name").unwrap_or("").to_string();
                let mut cores: Vec<(bool, String)> = Vec::new();
                if let Some(cores_node) = emu.children().find(|c| c.has_tag_name("cores")) {
                    for core in cores_node.children().filter(|c| c.has_tag_name("core")) {
                        if let Some(t) = core.text() {
                            let is_default = core.attribute("default") == Some("true");
                            cores.push((is_default, t.trim().to_string()));
                        }
                    }
                }
                if cores.is_empty() {
                    continue;
                }
                let chosen = cores
                    .iter()
                    .find(|(d, _)| *d)
                    .or_else(|| cores.first())
                    .map(|(_, c)| c.clone())
                    .unwrap_or_default();
                default_emulator = Some(emu_name);
                default_core = Some(chosen);
                break;
            }
        }

        out.push(SystemDef {
            name,
            fullname,
            path,
            extensions,
            command,
            default_emulator,
            default_core,
        });
    }
    Ok(out)
}

fn has_wanted_extension(path: &Path, extensions: &[String]) -> bool {
    let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
        return false;
    };
    let ext = format!(".{}", ext.to_ascii_lowercase());
    extensions.iter().any(|e| *e == ext)
}

fn scan_dir(
    dir: &Path,
    system: &str,
    extensions: &[String],
    depth: usize,
    out: &mut Vec<Game>,
) {
    let Ok(rd) = fs::read_dir(dir) else {
        return;
    };
    for entry in rd.flatten() {
        let path = entry.path();
        let name = entry.file_name();
        let name_str = name.to_string_lossy();
        if name_str.starts_with('.') {
            continue;
        }
        let is_dir = entry.file_type().map(|t| t.is_dir()).unwrap_or(false);
        if is_dir {
            if depth > 0 {
                scan_dir(&path, system, extensions, depth - 1, out);
            }
        } else if has_wanted_extension(&path, extensions) {
            let title = path
                .file_stem()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_else(|| name_str.into_owned());
            out.push(Game {
                title,
                path,
                system: system.to_string(),
            });
        }
    }
}

pub fn scan_system(sys: &SystemDef) -> Vec<Game> {
    if sys.path.is_empty() || sys.extensions.is_empty() {
        return Vec::new();
    }
    let root = Path::new(&sys.path);
    if !root.is_dir() {
        return Vec::new();
    }
    let mut games = Vec::new();
    scan_dir(root, &sys.name, &sys.extensions, 2, &mut games);
    games.sort_by(|a, b| a.title.to_lowercase().cmp(&b.title.to_lowercase()));
    games
}

fn shell_quote(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('\'');
    for ch in s.chars() {
        if ch == '\'' {
            out.push_str("'\\''");
        } else {
            out.push(ch);
        }
    }
    out.push('\'');
    out
}

/// Build the shell command for a system entry, replacing the EmulationStation
/// placeholders used by ROCKNIX es_systems.cfg.
pub fn build_command(sys: &SystemDef, rom: &Path) -> String {
    let rom_q = shell_quote(&rom.to_string_lossy());
    let platform = sys.name.replace(' ', "_");
    let core = sys.default_core.clone().unwrap_or_default();
    let emulator = sys.default_emulator.clone().unwrap_or_default();
    sys.command
        .replace("%ROM%", &rom_q)
        .replace("%SYSTEM%", &platform)
        .replace("%CORE%", &core)
        .replace("%EMULATOR%", &emulator)
        .replace("%CONTROLLERSCONFIG%", "")
}

/// Build the ordered catalog: ports, moonlight, rest of systems with games, "system".
pub struct Catalog {
    pub entries: Vec<SystemEntry>,
}

impl Catalog {
    pub fn load(cfg_path: &Path) -> Result<Self> {
        let defs = load_systems(cfg_path)?;
        let mut entries: Vec<SystemEntry> = Vec::new();
        for def in defs {
            let games = scan_system(&def);
            if !games.is_empty() {
                entries.push(SystemEntry { def, games });
            }
        }
        // Preferred order: ports, moonlight first, then alphabetical by fullname.
        entries.sort_by(|a, b| {
            let rank = |n: &str| match n {
                "ports" => 0,
                "moonlight" => 1,
                _ => 2,
            };
            rank(&a.def.name)
                .cmp(&rank(&b.def.name))
                .then_with(|| a.def.fullname.to_lowercase().cmp(&b.def.fullname.to_lowercase()))
        });
        Ok(Self { entries })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shell_quote_handles_spaces_and_quotes() {
        assert_eq!(shell_quote("/storage/roms/psx/My Game.cue"), "'/storage/roms/psx/My Game.cue'");
        assert_eq!(shell_quote("it's"), "'it'\\''s'");
    }

    #[test]
    fn build_command_substitutes() {
        let sys = SystemDef {
            name: "psx".into(),
            fullname: "PlayStation".into(),
            path: "/storage/roms/psx".into(),
            extensions: vec![".cue".into(), ".bin".into()],
            command: "/usr/bin/runemu.sh %ROM% -P%SYSTEM% --core=%CORE% --emulator=%EMULATOR% --controllers=\"%CONTROLLERSCONFIG%\"".into(),
            default_emulator: Some("retroarch".into()),
            default_core: Some("pcsx_rearmed32".into()),
        };
        let cmd = build_command(&sys, Path::new("/storage/roms/psx/game one.cue"));
        assert_eq!(
            cmd,
            "/usr/bin/runemu.sh '/storage/roms/psx/game one.cue' -Ppsx --core=pcsx_rearmed32 --emulator=retroarch --controllers=\"\""
        );
    }

    #[test]
    fn parse_minimal_es_systems() {
        let xml = r#"<systemList>
            <system><name>psx</name><fullname>PlayStation</fullname><path>/storage/roms/psx</path>
            <extension>.cue .bin</extension><command>/usr/bin/runemu.sh %ROM% -P%SYSTEM% --core=%CORE% --emulator=%EMULATOR%</command>
            <emulators><emulator name="retroarch"><cores><core default="true">pcsx_rearmed32</core><core>swanstation</core></cores></emulator></emulators></system></systemList>"#;
        let doc = roxmltree::Document::parse(xml).unwrap();
        let sys = doc.descendants().find(|n| n.has_tag_name("system")).unwrap();
        assert_eq!(sys.children().find(|c| c.has_tag_name("name")).unwrap().text(), Some("psx"));
    }
}
