//! r36s-launcher — lightweight R36S native frontend.
//!
//! Draws the whole UI into a 640x480 software framebuffer and presents it
//! through a single SDL2 streaming texture (SDL2 loaded at runtime, no link
//! dependency beyond libc). Input comes from the r36s_Gamepad evdev device via
//! `r36s-input`. Games/ports/Moonlight scripts are launched using the
//! ROCKNIX `es_systems.cfg` command templates.
//!
//! While a game runs the launcher window is hidden so the game owns the screen
//! and compositor focus; it is shown again when the game exits. Rendering is
//! event-driven (input/state changes) plus a light clock/battery tick.

mod catalog;
mod font;
mod sdl;
mod state;
mod sysinfo;

use std::collections::HashSet;
use std::os::unix::process::CommandExt;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{self, Receiver, RecvTimeoutError, Sender};
use std::thread;
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use catalog::{build_command, Catalog, Game, SystemEntry};
use font::Fonts;
use r36s_input::code;
use sdl::{Sdl, H, W};
use state::{GameRef, UserState};
use sysinfo as si;

// Colours (0x00RRGGBB; stored in fb as 0xFFRRGGBB)
const BG: u32 = 0x0D1117;
const PANEL: u32 = 0x161B22;
const PANEL2: u32 = 0x21262D;
const BORDER: u32 = 0x30363D;
const ACCENT: u32 = 0x2DD4BF;
const ACCENT_DARK: u32 = 0x123B3A;
const AMBER: u32 = 0xF59E0B;
const TEXT: u32 = 0xE6EDF3;
const MUTED: u32 = 0x8B949E;
const WHITE: u32 = 0xFFFFFF;
const DANGER: u32 = 0xF87171;
const BLUE: u32 = 0x60A5FA;

const ICON_COLORS: [u32; 8] = [
    0x2DD4BF, 0xF59E0B, 0xA78BFA, 0xF472B6, 0x60A5FA, 0x34D399, 0xFBBF24, 0xFB7185,
];

#[derive(Debug, Clone, Copy)]
enum UiInput {
    Up,
    Down,
    Left,
    Right,
    Confirm,
    Back,
    Menu,
    Quit,
    Favorite,
    PageUp,
    PageDown,
}

enum UiEvent {
    Input(UiInput),
    OtaChecked(Result<Option<String>, String>),
    OtaInstalled(Result<(), String>),
    NetLoaded(Vec<String>),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PowerAction {
    Reboot,
    PowerOff,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum GameList {
    System(usize),
    Recent,
    Favorites,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum HomeKind {
    Recent,
    Favorites,
    System(usize),
    SystemMenu,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum SystemItem {
    Network,
    Update,
    Volume,
    Brightness,
    Info,
    Rescan,
    Suspend,
    Reboot,
    PowerOff,
    Es,
}

const SYSTEM_ITEMS: [(SystemItem, &str, &str, u32); 10] = [
    (SystemItem::Network, "Red", "Estado de Ethernet/Wi-Fi e IP", BLUE),
    (SystemItem::Update, "Actualización OTA", "Buscar/instalar actualización (reinicio)", ACCENT),
    (SystemItem::Volume, "Volumen", "Ajustar volumen de salida", AMBER),
    (SystemItem::Brightness, "Brillo", "Ajustar brillo de pantalla", 0xFBBF24),
    (SystemItem::Info, "Información", "Versión, red, batería, temperatura, RAM", 0xA78BFA),
    (SystemItem::Rescan, "Recargar catálogo", "Vuelve a escanear juegos y ports", 0x34D399),
    (SystemItem::Suspend, "Suspender", "Suspensión en RAM (Power para despertar)", BLUE),
    (SystemItem::Reboot, "Reiniciar", "Reinicia la consola", AMBER),
    (SystemItem::PowerOff, "Apagar", "Apaga la consola", DANGER),
    (
        SystemItem::Es,
        "Abrir EmulationStation",
        "Frontend clásico (al salir vuelve el launcher)",
        MUTED,
    ),
];

#[derive(Debug, Clone)]
enum OtaState {
    Idle,
    Checking,
    Available(String),
    UpToDate,
    Error(String),
    Installing(String),
    Installed(String),
    InstallError(String, String),
}

enum Screen {
    Home { sel: usize },
    Games { source: GameList, sel: usize },
    System { sel: usize },
    Confirm { action: PowerAction },
    Network,
    Update,
    Volume,
    Brightness,
    Info,
}

struct Running {
    child: Child,
    pgid: i32,
    title: String,
    started: Instant,
}

struct App {
    config_path: PathBuf,
    entries: Vec<SystemEntry>,
    state: UserState,
    screen: Screen,
    fonts: Fonts,
    running: Option<Running>,
    toast: Option<(String, Instant)>,
    quit: bool,
    es_requested: bool,
    last_home_sel: usize,
    kill_deadline: Option<(i32, Instant)>,
    tx: Sender<UiEvent>,
    sys_return: usize,
    ota: OtaState,
    net_lines: Vec<String>,
    net_loading: bool,
    volume: Option<u8>,
    volume_muted: bool,
    brightness: Option<(i32, i32)>,
    info: Vec<(String, String)>,
}

fn arg_value(args: &[String], name: &str) -> Option<String> {
    args.iter()
        .position(|a| a == name)
        .and_then(|i| args.get(i + 1))
        .cloned()
}

fn clock_hm() -> String {
    unsafe {
        let mut t: libc::time_t = 0;
        libc::time(&mut t);
        let mut tm: libc::tm = std::mem::zeroed();
        libc::localtime_r(&t, &mut tm);
        format!("{:02}:{:02}", tm.tm_hour, tm.tm_min)
    }
}

fn battery_percent() -> Option<u8> {
    si::battery_capacity()
}

fn game_ref(g: &Game) -> GameRef {
    GameRef {
        system: g.system.clone(),
        title: g.title.clone(),
        path: g.path.to_string_lossy().into_owned(),
    }
}

// ---------------------------------------------------------------- drawing

fn fill_rect(fb: &mut [u32], x: i32, y: i32, w: i32, h: i32, color: u32) {
    let px = 0xFF00_0000 | (color & 0x00FF_FFFF);
    let x0 = x.max(0) as usize;
    let y0 = y.max(0) as usize;
    let x1 = ((x + w).min(W as i32)).max(0) as usize;
    let y1 = ((y + h).min(H as i32)).max(0) as usize;
    if x0 >= x1 || y0 >= y1 {
        return;
    }
    for row in y0..y1 {
        let base = row * W;
        for col in x0..x1 {
            fb[base + col] = px;
        }
    }
}

fn fill_rect_alpha(fb: &mut [u32], x: i32, y: i32, w: i32, h: i32, color: u32, alpha: u8) {
    let r = (color >> 16) & 0xFF;
    let g = (color >> 8) & 0xFF;
    let b = color & 0xFF;
    let a = alpha as u32;
    let x0 = x.max(0) as usize;
    let y0 = y.max(0) as usize;
    let x1 = ((x + w).min(W as i32)).max(0) as usize;
    let y1 = ((y + h).min(H as i32)).max(0) as usize;
    if x0 >= x1 || y0 >= y1 {
        return;
    }
    for row in y0..y1 {
        let base = row * W;
        for col in x0..x1 {
            font::blend_px(&mut fb[base + col], r, g, b, a);
        }
    }
}

fn stroke_rect(fb: &mut [u32], x: i32, y: i32, w: i32, h: i32, color: u32) {
    fill_rect(fb, x, y, w, 1, color);
    fill_rect(fb, x, y + h - 1, w, 1, color);
    fill_rect(fb, x, y, 1, h, color);
    fill_rect(fb, x + w - 1, y, 1, h, color);
}

impl App {
    fn new(config_path: PathBuf, tx: Sender<UiEvent>) -> Result<Self> {
        let cat = Catalog::load(&config_path)?;
        let entries = cat.entries;
        eprintln!(
            "r36s-launcher: {} categorías con contenido ({})",
            entries.len(),
            entries
                .iter()
                .map(|e| format!("{}:{}", e.def.name, e.games.len()))
                .collect::<Vec<_>>()
                .join(" ")
        );
        let st = UserState::load(state::default_state_path());
        eprintln!(
            "r36s-launcher: estado {} (recientes:{}, favoritos:{})",
            st.path.display(),
            st.recents.len(),
            st.favorites.len()
        );
        Ok(Self {
            config_path,
            entries,
            state: st,
            screen: Screen::Home { sel: 0 },
            fonts: Fonts::new(),
            running: None,
            toast: None,
            quit: false,
            es_requested: false,
            last_home_sel: 0,
            kill_deadline: None,
            tx,
            sys_return: 0,
            ota: OtaState::Idle,
            net_lines: Vec::new(),
            net_loading: false,
            volume: None,
            volume_muted: false,
            brightness: None,
            info: Vec::new(),
        })
    }

    fn home_items(&self) -> Vec<(HomeKind, String, String, usize)> {
        let mut v = Vec::new();
        if !self.state.recents.is_empty() {
            v.push((
                HomeKind::Recent,
                "Recientes".into(),
                format!("{} juegos", self.state.recents.len()),
                5,
            ));
        }
        if !self.state.favorites.is_empty() {
            v.push((
                HomeKind::Favorites,
                "Favoritos".into(),
                format!("{} juegos", self.state.favorites.len()),
                6,
            ));
        }
        for (i, e) in self.entries.iter().enumerate() {
            v.push((
                HomeKind::System(i),
                e.def.fullname.clone(),
                format!("{} juegos", e.games.len()),
                i,
            ));
        }
        v.push((
            HomeKind::SystemMenu,
            "Sistema".into(),
            "Red, OTA, audio, energía".into(),
            7,
        ));
        v
    }

    fn resolve_ref(&self, r: &GameRef) -> Option<Game> {
        let entry = self.entries.iter().find(|e| e.def.name == r.system)?;
        Some(Game {
            title: r.title.clone(),
            path: PathBuf::from(&r.path),
            system: entry.def.name.clone(),
        })
    }

    fn list_games(&self, list: GameList) -> Vec<Game> {
        match list {
            GameList::System(i) => self
                .entries
                .get(i)
                .map(|e| e.games.clone())
                .unwrap_or_default(),
            GameList::Recent => self
                .state
                .recents
                .iter()
                .filter_map(|r| self.resolve_ref(r))
                .collect(),
            GameList::Favorites => self
                .state
                .favorites
                .iter()
                .filter_map(|r| self.resolve_ref(r))
                .collect(),
        }
    }

    fn rescan(&mut self) {
        if let Ok(cat) = Catalog::load(&self.config_path) {
            self.entries = cat.entries;
        }
    }

    fn toast(&mut self, msg: impl Into<String>) {
        self.toast = Some((msg.into(), Instant::now()));
    }

    fn start_net(&mut self) {
        self.net_loading = true;
        let tx = self.tx.clone();
        thread::spawn(move || {
            let lines = si::network_lines();
            let _ = tx.send(UiEvent::NetLoaded(lines));
        });
    }

    fn start_ota_check(&mut self) {
        self.ota = OtaState::Checking;
        let tx = self.tx.clone();
        thread::spawn(move || {
            let _ = tx.send(UiEvent::OtaChecked(si::ota_check()));
        });
    }

    fn start_ota_install(&mut self, version: String) {
        eprintln!("r36s-launcher: instalando OTA {version}");
        self.ota = OtaState::Installing(version.clone());
        let tx = self.tx.clone();
        thread::spawn(move || {
            let _ = tx.send(UiEvent::OtaInstalled(si::ota_install(&version)));
        });
    }

    fn volume_adjust(&mut self, delta: i32) {
        let current = match self.volume {
            Some(v) => v,
            None => match si::volume_get() {
                Some((v, m)) => {
                    self.volume_muted = m;
                    self.volume = Some(v);
                    v
                }
                None => return,
            },
        };
        let new = (current as i32 + delta).clamp(0, 100) as u8;
        if si::volume_set(new) {
            self.volume = Some(new);
        }
    }

    fn brightness_adjust(&mut self, delta_pct: i32) {
        let Some((raw, max)) = self.brightness else {
            return;
        };
        let pct = si::raw_to_pct(raw, max) as i32;
        let new = (pct + delta_pct).clamp(5, 100) as u8;
        if si::brightness_set_pct(new) {
            self.brightness = si::brightness_get().or(Some((raw, max)));
        }
    }

    fn update_confirm(&mut self) {
        match self.ota.clone() {
            OtaState::Available(v) => self.start_ota_install(v),
            OtaState::Idle | OtaState::UpToDate | OtaState::Error(_) => self.start_ota_check(),
            OtaState::Installed(_) => {
                self.sys_return = 1;
                self.screen = Screen::Confirm {
                    action: PowerAction::Reboot,
                };
            }
            OtaState::InstallError(v, _) => self.start_ota_install(v),
            OtaState::Checking | OtaState::Installing(_) => {}
        }
    }

    fn handle_input(&mut self, input: UiInput) {
        // Do not leave the launcher while an OTA download/verify is running.
        if matches!(input, UiInput::Quit) {
            if self.running.is_some() {
                self.stop_running();
            } else if !matches!(self.ota, OtaState::Installing(_)) {
                self.quit = true;
            }
            return;
        }
        if self.running.is_some() {
            return;
        }
        let screen = std::mem::replace(&mut self.screen, Screen::Home { sel: 0 });
        match screen {
            Screen::Home { sel } => {
                let items = self.home_items();
                let len = items.len().max(1);
                let sel = sel.min(len - 1);
                match input {
                    UiInput::Up => {
                        self.screen = Screen::Home {
                            sel: if sel == 0 { len - 1 } else { sel - 1 },
                        }
                    }
                    UiInput::Down => self.screen = Screen::Home { sel: (sel + 1) % len },
                    UiInput::PageUp => self.screen = Screen::Home { sel: sel.saturating_sub(6) },
                    UiInput::PageDown => {
                        self.screen = Screen::Home { sel: (sel + 6).min(len - 1) }
                    }
                    UiInput::Confirm => {
                        self.last_home_sel = sel;
                        match items[sel].0 {
                            HomeKind::Recent => {
                                self.screen = Screen::Games {
                                    source: GameList::Recent,
                                    sel: 0,
                                }
                            }
                            HomeKind::Favorites => {
                                self.screen = Screen::Games {
                                    source: GameList::Favorites,
                                    sel: 0,
                                }
                            }
                            HomeKind::System(i) => {
                                self.screen = Screen::Games {
                                    source: GameList::System(i),
                                    sel: 0,
                                }
                            }
                            HomeKind::SystemMenu => self.screen = Screen::System { sel: 0 },
                        }
                    }
                    UiInput::Menu => {
                        self.last_home_sel = sel;
                        self.screen = Screen::System { sel: 0 };
                    }
                    _ => self.screen = Screen::Home { sel },
                }
            }
            Screen::Games { source, sel } => {
                let len = self.list_games(source).len();
                let sel = if len == 0 { 0 } else { sel.min(len - 1) };
                match input {
                    UiInput::Up => {
                        self.screen = Screen::Games {
                            source,
                            sel: if len == 0 {
                                0
                            } else if sel == 0 {
                                len - 1
                            } else {
                                sel - 1
                            },
                        }
                    }
                    UiInput::Down => {
                        self.screen = Screen::Games {
                            source,
                            sel: if len == 0 { 0 } else { (sel + 1) % len },
                        }
                    }
                    UiInput::PageUp => {
                        self.screen = Screen::Games {
                            source,
                            sel: sel.saturating_sub(8),
                        }
                    }
                    UiInput::PageDown => {
                        self.screen = Screen::Games {
                            source,
                            sel: if len == 0 { 0 } else { (sel + 8).min(len - 1) },
                        }
                    }
                    UiInput::Confirm => {
                        self.screen = Screen::Games { source, sel };
                        let games = self.list_games(source);
                        if let Some(g) = games.get(sel).cloned() {
                            self.launch_game(&g);
                        }
                    }
                    UiInput::Favorite => {
                        let games = self.list_games(source);
                        if let Some(g) = games.get(sel) {
                            let r = game_ref(g);
                            let now_fav = self.state.toggle_favorite(&r);
                            self.toast(if now_fav {
                                "Añadido a favoritos"
                            } else {
                                "Quitado de favoritos"
                            });
                        }
                        let new_len = self.list_games(source).len();
                        let new_sel = if new_len == 0 {
                            0
                        } else {
                            sel.min(new_len - 1)
                        };
                        self.screen = Screen::Games {
                            source,
                            sel: new_sel,
                        };
                    }
                    UiInput::Back => {
                        self.screen = Screen::Home {
                            sel: self.last_home_sel,
                        }
                    }
                    UiInput::Menu => self.screen = Screen::System { sel: 0 },
                    _ => self.screen = Screen::Games { source, sel },
                }
            }
            Screen::System { sel } => {
                let len = SYSTEM_ITEMS.len();
                let sel = sel.min(len - 1);
                match input {
                    UiInput::Up => {
                        self.screen = Screen::System {
                            sel: if sel == 0 { len - 1 } else { sel - 1 },
                        }
                    }
                    UiInput::Down => self.screen = Screen::System { sel: (sel + 1) % len },
                    UiInput::PageUp => self.screen = Screen::System { sel: sel.saturating_sub(6) },
                    UiInput::PageDown => {
                        self.screen = Screen::System { sel: (sel + 6).min(len - 1) }
                    }
                    UiInput::Confirm => {
                        self.sys_return = sel;
                        match SYSTEM_ITEMS[sel].0 {
                            SystemItem::Network => {
                                self.net_lines.clear();
                                self.start_net();
                                self.screen = Screen::Network;
                            }
                            SystemItem::Update => {
                                self.screen = Screen::Update;
                                if matches!(
                                    self.ota,
                                    OtaState::Idle | OtaState::Error(_) | OtaState::UpToDate
                                ) {
                                    self.start_ota_check();
                                }
                            }
                            SystemItem::Volume => {
                                match si::volume_get() {
                                    Some((v, m)) => {
                                        self.volume = Some(v);
                                        self.volume_muted = m;
                                    }
                                    None => {
                                        self.volume = None;
                                        self.volume_muted = false;
                                    }
                                }
                                self.screen = Screen::Volume;
                            }
                            SystemItem::Brightness => {
                                self.brightness = si::brightness_get();
                                self.screen = Screen::Brightness;
                            }
                            SystemItem::Info => {
                                self.info = si::info_pairs();
                                self.screen = Screen::Info;
                            }
                            SystemItem::Rescan => {
                                self.rescan();
                                self.toast(format!(
                                    "Catálogo recargado: {} categorías",
                                    self.entries.len()
                                ));
                                self.screen = Screen::System { sel };
                            }
                            SystemItem::Suspend => {
                                self.screen = Screen::System { sel };
                                self.toast("Suspendiendo…");
                                let _ = Command::new("/usr/bin/systemctl")
                                    .args(["suspend"])
                                    .stdin(Stdio::null())
                                    .stdout(Stdio::null())
                                    .stderr(Stdio::null())
                                    .spawn();
                            }
                            SystemItem::Reboot => {
                                self.screen = Screen::Confirm {
                                    action: PowerAction::Reboot,
                                }
                            }
                            SystemItem::PowerOff => {
                                self.screen = Screen::Confirm {
                                    action: PowerAction::PowerOff,
                                }
                            }
                            SystemItem::Es => {
                                self.es_requested = true;
                                self.quit = true;
                            }
                        }
                    }
                    UiInput::Back => {
                        self.screen = Screen::Home {
                            sel: self.last_home_sel,
                        }
                    }
                    _ => self.screen = Screen::System { sel },
                }
            }
            Screen::Confirm { action } => match input {
                UiInput::Confirm => {
                    let cmd = match action {
                        PowerAction::Reboot => "reboot",
                        PowerAction::PowerOff => "poweroff",
                    };
                    let _ = Command::new("/usr/bin/systemctl")
                        .arg(cmd)
                        .stdin(Stdio::null())
                        .spawn();
                    self.quit = true;
                }
                UiInput::Back => self.screen = Screen::System { sel: self.sys_return },
                _ => self.screen = Screen::Confirm { action },
            },
            Screen::Network => match input {
                UiInput::Confirm => {
                    self.net_lines.clear();
                    self.start_net();
                    self.screen = Screen::Network;
                }
                UiInput::Back => self.screen = Screen::System { sel: self.sys_return },
                _ => self.screen = Screen::Network,
            },
            Screen::Info => match input {
                UiInput::Confirm => {
                    self.info = si::info_pairs();
                    self.screen = Screen::Info;
                }
                UiInput::Back => self.screen = Screen::System { sel: self.sys_return },
                _ => self.screen = Screen::Info,
            },
            Screen::Update => match input {
                UiInput::Confirm => {
                    self.screen = Screen::Update;
                    self.update_confirm();
                }
                UiInput::Back => {
                    if !matches!(self.ota, OtaState::Installing(_)) {
                        self.screen = Screen::System { sel: self.sys_return };
                    } else {
                        self.screen = Screen::Update;
                    }
                }
                _ => self.screen = Screen::Update,
            },
            Screen::Volume => match input {
                UiInput::Left | UiInput::Down => {
                    self.volume_adjust(-5);
                    self.screen = Screen::Volume;
                }
                UiInput::Right | UiInput::Up => {
                    self.volume_adjust(5);
                    self.screen = Screen::Volume;
                }
                UiInput::Confirm => {
                    if si::volume_toggle_mute() {
                        if let Some((v, m)) = si::volume_get() {
                            self.volume = Some(v);
                            self.volume_muted = m;
                        } else {
                            self.volume_muted = !self.volume_muted;
                        }
                    }
                    self.screen = Screen::Volume;
                }
                UiInput::Back => self.screen = Screen::System { sel: self.sys_return },
                _ => self.screen = Screen::Volume,
            },
            Screen::Brightness => match input {
                UiInput::Left | UiInput::Down => {
                    self.brightness_adjust(-5);
                    self.screen = Screen::Brightness;
                }
                UiInput::Right | UiInput::Up => {
                    self.brightness_adjust(5);
                    self.screen = Screen::Brightness;
                }
                UiInput::Back => self.screen = Screen::System { sel: self.sys_return },
                _ => self.screen = Screen::Brightness,
            },
        }
    }

    fn launch_game(&mut self, game: &Game) {
        let Some(sys) = self.entries.iter().find(|e| e.def.name == game.system) else {
            self.toast("Sistema no encontrado en el catálogo");
            return;
        };
        let cmd = build_command(&sys.def, &game.path);
        eprintln!("r36s-launcher: launch: {cmd}");
        match Command::new("/bin/sh")
            .arg("-c")
            .arg(&cmd)
            .stdin(Stdio::null())
            .process_group(0)
            .spawn()
        {
            Ok(child) => {
                let pgid = child.id() as i32;
                self.running = Some(Running {
                    child,
                    pgid,
                    title: game.title.clone(),
                    started: Instant::now(),
                });
                self.kill_deadline = None;
                self.state.record_recent(&game_ref(game));
            }
            Err(e) => self.toast(format!("No se pudo lanzar: {e}")),
        }
    }

    /// Returns true when the running state changed (game finished).
    fn poll_running(&mut self) -> bool {
        let finished = match &mut self.running {
            Some(run) => match run.child.try_wait() {
                Ok(Some(status)) => Some(status.code().unwrap_or(-1)),
                Ok(None) => None,
                Err(_) => Some(-1),
            },
            None => None,
        };
        if let Some(code) = finished {
            if let Some(run) = self.running.take() {
                eprintln!(
                    "r36s-launcher: '{}' terminó (rc={code}) tras {:.1}s",
                    run.title,
                    run.started.elapsed().as_secs_f32()
                );
            }
            self.kill_deadline = None;
            return true;
        }
        false
    }

    /// Ask the running game to stop: SIGTERM to its process group and stop
    /// ROCKNIX's games.slice (runemu.sh scopes). Escalates to SIGKILL after 3 s.
    fn stop_running(&mut self) {
        let Some(run) = &self.running else { return };
        eprintln!(
            "r36s-launcher: cerrando '{}' (pgid={})",
            run.title, run.pgid
        );
        unsafe {
            libc::kill(-run.pgid, libc::SIGTERM);
        }
        let _ = Command::new("/usr/bin/systemctl")
            .args(["--no-block", "stop", "games.slice"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
        if self.kill_deadline.is_none() {
            self.kill_deadline = Some((run.pgid, Instant::now()));
        }
    }

    fn check_kill_deadline(&mut self) {
        if self.running.is_none() {
            self.kill_deadline = None;
            return;
        }
        if let Some((pgid, at)) = self.kill_deadline {
            if at.elapsed() >= Duration::from_millis(3000) {
                eprintln!("r36s-launcher: SIGKILL al grupo {pgid} (no cerró en 3 s)");
                unsafe {
                    libc::kill(-pgid, libc::SIGKILL);
                }
                let _ = Command::new("/usr/bin/systemctl")
                    .args(["--no-block", "kill", "-s", "SIGKILL", "games.slice"])
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .spawn();
                self.kill_deadline = None;
            }
        }
    }

    // ------------------------------------------------------------ rendering

    fn draw(&mut self, fb: &mut [u32]) {
        fill_rect(fb, 0, 0, W as i32, H as i32, BG);
        match &self.screen {
            Screen::Home { sel } => {
                let sel = *sel;
                self.draw_home(fb, sel);
            }
            Screen::Games { source, sel } => {
                let (source, sel) = (*source, *sel);
                self.draw_games(fb, source, sel);
            }
            Screen::System { sel } => {
                let sel = *sel;
                self.draw_system(fb, sel);
            }
            Screen::Confirm { action } => {
                let action = *action;
                let sr = self.sys_return.min(SYSTEM_ITEMS.len() - 1);
                self.draw_system(fb, sr);
                self.draw_confirm(fb, action);
            }
            Screen::Network => self.draw_network(fb),
            Screen::Update => self.draw_update(fb),
            Screen::Volume => self.draw_volume(fb),
            Screen::Brightness => self.draw_brightness(fb),
            Screen::Info => self.draw_info(fb),
        }
        if let Some(run) = &self.running {
            let title = run.title.clone();
            let elapsed = run.started.elapsed();
            self.draw_running(fb, &title, elapsed);
        }
        self.draw_topbar(fb);
        self.draw_footer(fb);
        if let Some((msg, at)) = &self.toast {
            let msg = msg.clone();
            let alive = at.elapsed() < Duration::from_secs(3);
            if alive {
                let w = self.fonts.text_width(false, 14, &msg) + 24;
                let x = (W as i32 - w) / 2;
                fill_rect_alpha(fb, x, 392, w, 34, 0x000000, 190);
                stroke_rect(fb, x, 392, w, 34, ACCENT);
                self.fonts
                    .draw_text_mid(fb, W, H, false, 14, x + 12, 392, 34, TEXT, &msg);
            } else {
                self.toast = None;
            }
        }
    }

    fn draw_topbar(&mut self, fb: &mut [u32]) {
        fill_rect(fb, 0, 0, W as i32, 40, PANEL);
        fill_rect(fb, 0, 40, W as i32, 2, ACCENT);
        self.fonts.draw_text(fb, W, H, true, 19, 18, 28, ACCENT, "R36S-Dev");
        let hm = clock_hm();
        let bat = battery_percent();
        let bat_txt = bat.map(|b| format!("{b}%")).unwrap_or_else(|| "--%".into());

        // Right block laid out right-to-left with a 16 px margin:
        // [clock] 18px [battery %] 8px [battery icon] | 16px screen edge
        let right_edge = W as i32 - 16;
        let nub_w = 2;
        let body_w = 20;
        let body_h = 11;
        let body_y = 15;
        let nub_x = right_edge - nub_w;
        let body_x = nub_x - body_w;
        fill_rect(fb, nub_x, body_y + 3, nub_w, 5, MUTED);
        stroke_rect(fb, body_x, body_y, body_w, body_h, MUTED);
        if let Some(b) = bat {
            let inner_w = body_w - 4;
            let fill_w = ((b as i32 * inner_w) / 100).clamp(1, inner_w);
            let col = if b <= 15 {
                DANGER
            } else if b <= 30 {
                AMBER
            } else {
                ACCENT
            };
            fill_rect(fb, body_x + 2, body_y + 2, fill_w, body_h - 4, col);
        }
        let pct_right = body_x - 8;
        let pct_w = self
            .fonts
            .draw_text_right(fb, W, H, false, 14, pct_right, 26, TEXT, &bat_txt);
        let clock_right = pct_right - pct_w - 18;
        self.fonts
            .draw_text_right(fb, W, H, true, 16, clock_right, 27, TEXT, &hm);
    }

    fn footer_hint(&self) -> &'static str {
        match &self.screen {
            Screen::Home { .. } => "A Abrir   Start Sistema   Fn+Start Salir",
            Screen::Games { .. } => "A Jugar   X Favorito   L1/R1 Página   B Volver",
            Screen::System { .. } => "A Abrir   B Volver",
            Screen::Confirm { .. } => "A Confirmar   B Cancelar",
            Screen::Network | Screen::Info => "A Actualizar   B Volver",
            Screen::Volume => "< > Ajustar   A Silenciar   B Volver",
            Screen::Brightness => "< > Ajustar   B Volver",
            Screen::Update => match &self.ota {
                OtaState::Idle => "A Buscar   B Volver",
                OtaState::Checking => "Consultando…   B Volver",
                OtaState::Available(_) => "A Instalar   B Volver",
                OtaState::UpToDate | OtaState::Error(_) => "A Comprobar de nuevo   B Volver",
                OtaState::Installing(_) => "Instalando… no apagues la consola",
                OtaState::Installed(_) => "A Reiniciar ahora   B Volver",
                OtaState::InstallError(_, _) => "A Reintentar   B Volver",
            },
        }
    }

    fn draw_footer(&mut self, fb: &mut [u32]) {
        fill_rect(fb, 0, H as i32 - 34, W as i32, 34, PANEL);
        fill_rect(fb, 0, H as i32 - 34, W as i32, 1, BORDER);
        if self.running.is_some() {
            self.fonts.draw_text_mid(
                fb,
                W,
                H,
                false,
                13,
                18,
                H as i32 - 34,
                34,
                MUTED,
                "Juego en ejecución…  Fn+Start o L1+Select+Start: cerrar",
            );
        } else {
            let hint = self.footer_hint();
            self.fonts
                .draw_text_mid(fb, W, H, false, 13, 18, H as i32 - 34, 34, MUTED, hint);
        }
    }

    fn draw_icon(&mut self, fb: &mut [u32], x: i32, y: i32, size: i32, idx: usize, label: &str) {
        let col = ICON_COLORS[idx % ICON_COLORS.len()];
        fill_rect(fb, x, y, size, size, col);
        let ch: String = label
            .chars()
            .next()
            .map(|c| c.to_uppercase().to_string())
            .unwrap_or_else(|| "?".into());
        let tw = self.fonts.text_width(true, 15, &ch);
        let tx = x + (size - tw) / 2;
        self.fonts
            .draw_text_mid(fb, W, H, true, 15, tx, y, size, 0x0D1117, &ch);
    }

    fn draw_home(&mut self, fb: &mut [u32], sel: usize) {
        self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, "Inicio");
        let items = self.home_items();
        let len = items.len();
        let sel = if len == 0 { 0 } else { sel.min(len - 1) };
        self.fonts.draw_text(
            fb,
            W,
            H,
            false,
            13,
            100,
            77,
            MUTED,
            &format!("{} entradas · {} categorías", len, self.entries.len()),
        );

        // Right info panel
        let px = 396;
        let py = 94;
        let pw = 222;
        let ph = 336;
        fill_rect(fb, px, py, pw, ph, PANEL);
        stroke_rect(fb, px, py, pw, ph, BORDER);
        fill_rect(fb, px, py, pw, 3, ACCENT);
        if let Some((kind, _, _, _)) = items.get(sel) {
            match kind {
                HomeKind::System(i) => {
                    if let Some(e) = self.entries.get(*i) {
                        let name = self.fonts.fit_text(true, 19, &e.def.fullname, pw - 28);
                        self.fonts
                            .draw_text(fb, W, H, true, 19, px + 14, py + 36, WHITE, &name);
                        let count = format!("{} juegos", e.games.len());
                        self.fonts.draw_text(
                            fb, W, H, true, 15, px + 14, py + 64, ACCENT, &count,
                        );
                        let path = self.fonts.fit_text(false, 12, &e.def.path, pw - 28);
                        self.fonts
                            .draw_text(fb, W, H, false, 12, px + 14, py + 88, MUTED, &path);
                        let emu = match (&e.def.default_emulator, &e.def.default_core) {
                            (Some(em), Some(core)) => format!("{em} / {core}"),
                            _ => String::new(),
                        };
                        if !emu.is_empty() {
                            let emu = self.fonts.fit_text(false, 12, &emu, pw - 28);
                            self.fonts
                                .draw_text(fb, W, H, false, 12, px + 14, py + 108, MUTED, &emu);
                        }
                        for (n, g) in e.games.iter().take(4).enumerate() {
                            let t = self.fonts.fit_text(false, 12, &g.title, pw - 28);
                            self.fonts.draw_text(
                                fb,
                                W,
                                H,
                                false,
                                12,
                                px + 14,
                                py + 138 + n as i32 * 18,
                                TEXT,
                                &t,
                            );
                        }
                    }
                }
                HomeKind::Recent | HomeKind::Favorites => {
                    let (t, sub) = if *kind == HomeKind::Recent {
                        ("Recientes", "Últimos juegos lanzados")
                    } else {
                        ("Favoritos", "Juegos marcados con X")
                    };
                    self.fonts
                        .draw_text(fb, W, H, true, 19, px + 14, py + 36, WHITE, t);
                    self.fonts
                        .draw_text(fb, W, H, false, 12, px + 14, py + 62, MUTED, sub);
                }
                HomeKind::SystemMenu => {
                    self.fonts
                        .draw_text(fb, W, H, true, 19, px + 14, py + 36, WHITE, "Sistema");
                    for (n, (_, name, _, _)) in SYSTEM_ITEMS.iter().take(SYSTEM_ITEMS.len()).enumerate() {
                        self.fonts.draw_text(
                            fb,
                            W,
                            H,
                            false,
                            12,
                            px + 14,
                            py + 64 + n as i32 * 18,
                            MUTED,
                            name,
                        );
                    }
                }
            }
        }
        if let Some(b) = battery_percent() {
            let bat = format!("Batería {b}%");
            self.fonts.draw_text(
                fb,
                W,
                H,
                false,
                12,
                px + 14,
                py + ph - 16,
                TEXT,
                &bat,
            );
        }

        // Left list
        let lx = 20;
        let ly = 94;
        let lw = 360;
        let row_h = 46;
        let visible = 7usize;
        let start = if sel >= visible { sel + 1 - visible } else { 0 };
        for vi in 0..visible {
            let idx = start + vi;
            if idx >= len {
                break;
            }
            let (_, ref title, ref sub, icon_idx) = items[idx];
            let y = ly + (vi as i32) * row_h;
            let selected = idx == sel;
            if selected {
                fill_rect(fb, lx, y, lw, row_h - 4, ACCENT_DARK);
                fill_rect(fb, lx, y, 4, row_h - 4, ACCENT);
            } else {
                fill_rect_alpha(fb, lx, y, lw, row_h - 4, PANEL, 140);
            }
            self.draw_icon(fb, lx + 10, y + 5, 32, icon_idx, title);
            let t = self.fonts.fit_text(selected, 17, title, lw - 140);
            self.fonts.draw_text_mid(
                fb,
                W,
                H,
                selected,
                17,
                lx + 52,
                y,
                row_h - 4,
                if selected { WHITE } else { TEXT },
                &t,
            );
            self.fonts
                .draw_text_right(fb, W, H, false, 12, lx + lw - 14, y + 26, MUTED, sub);
        }
        if len > visible {
            let track_h = (visible as i32) * row_h - 4;
            let thumb_h = (track_h * visible as i32 / len as i32).max(16);
            let thumb_y = ly + ((track_h - thumb_h) * sel as i32 / (len as i32 - 1).max(1));
            fill_rect(fb, lx + lw + 4, ly, 3, track_h, PANEL2);
            fill_rect(fb, lx + lw + 4, thumb_y, 3, thumb_h, ACCENT);
        }
    }

    fn draw_games(&mut self, fb: &mut [u32], source: GameList, sel: usize) {
        let games = self.list_games(source);
        let count = games.len();
        let sel = if count == 0 { 0 } else { sel.min(count - 1) };
        let (title_full, sub) = match source {
            GameList::System(i) => match self.entries.get(i) {
                Some(e) => (
                    e.def.fullname.clone(),
                    format!("{count} juegos · {}", e.def.path),
                ),
                None => ("—".into(), String::new()),
            },
            GameList::Recent => ("Recientes".into(), format!("{count} juegos recientes")),
            GameList::Favorites => ("Favoritos".into(), format!("{count} juegos favoritos")),
        };
        let title = self.fonts.fit_text(true, 21, &title_full, 590);
        self.fonts
            .draw_text(fb, W, H, true, 21, 22, 78, TEXT, &title);
        let sub = self.fonts.fit_text(false, 13, &sub, 596);
        self.fonts
            .draw_text(fb, W, H, false, 13, 22, 100, MUTED, &sub);

        let fav_keys: HashSet<(String, String)> = self
            .state
            .favorites
            .iter()
            .map(|r| (r.system.clone(), r.path.clone()))
            .collect();

        let lx = 20;
        let ly = 114;
        let lw = 600;
        let row_h = 36;
        let visible = 9usize;
        let start = if sel >= visible { sel + 1 - visible } else { 0 };
        for vi in 0..visible {
            let idx = start + vi;
            if idx >= count {
                break;
            }
            let g = &games[idx];
            let y = ly + (vi as i32) * row_h;
            let selected = idx == sel;
            if selected {
                fill_rect(fb, lx, y, lw, row_h - 4, ACCENT_DARK);
                fill_rect(fb, lx, y, 4, row_h - 4, ACCENT);
            } else if vi % 2 == 1 {
                fill_rect_alpha(fb, lx, y, lw, row_h - 4, PANEL, 110);
            }
            self.fonts.draw_text_mid(
                fb,
                W,
                H,
                false,
                12,
                lx + 14,
                y,
                row_h - 4,
                MUTED,
                &format!("{:02}", idx + 1),
            );
            let gtitle = self.fonts.fit_text(selected, 16, &g.title, lw - 84);
            self.fonts.draw_text_mid(
                fb,
                W,
                H,
                selected,
                16,
                lx + 46,
                y,
                row_h - 4,
                if selected { WHITE } else { TEXT },
                &gtitle,
            );
            if fav_keys.contains(&(g.system.clone(), g.path.to_string_lossy().into_owned())) {
                let star = "*";
                let sw = self.fonts.text_width(true, 16, star);
                self.fonts.draw_text_mid(
                    fb,
                    W,
                    H,
                    true,
                    16,
                    lx + lw - 14 - sw,
                    y,
                    row_h - 4,
                    AMBER,
                    star,
                );
            }
        }
        if count > visible {
            let track_h = (visible as i32) * row_h - 4;
            let thumb_h = (track_h * visible as i32 / count as i32).max(16);
            let thumb_y = ly + ((track_h - thumb_h) * sel as i32 / (count as i32 - 1).max(1));
            fill_rect(fb, lx + lw + 4, ly, 3, track_h, PANEL2);
            fill_rect(fb, lx + lw + 4, thumb_y, 3, thumb_h, ACCENT);
        } else if count == 0 {
            let msg = match source {
                GameList::Favorites => "Sin favoritos. Pulsa X sobre un juego para añadirlo.",
                GameList::Recent => "Sin juegos recientes todavía.",
                GameList::System(_) => "Sin juegos en esta carpeta.",
            };
            self.fonts
                .draw_text(fb, W, H, false, 15, 22, 150, MUTED, msg);
        }
    }

    fn draw_system(&mut self, fb: &mut [u32], sel: usize) {
        self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, "Sistema");
        let len = SYSTEM_ITEMS.len();
        let sel = sel.min(len - 1);
        let lx = 20;
        let ly = 104;
        let lw = 600;
        let row_h = 46;
        let visible = 7usize;
        let start = if sel >= visible { sel + 1 - visible } else { 0 };
        for vi in 0..visible {
            let idx = start + vi;
            if idx >= len {
                break;
            }
            let (_, name, desc, col) = SYSTEM_ITEMS[idx];
            let y = ly + (vi as i32) * row_h;
            let selected = idx == sel;
            if selected {
                fill_rect(fb, lx, y, lw, row_h - 5, ACCENT_DARK);
                fill_rect(fb, lx, y, 4, row_h - 5, ACCENT);
            } else {
                fill_rect_alpha(fb, lx, y, lw, row_h - 5, PANEL, 140);
            }
            fill_rect(fb, lx + 14, y + 10, 20, 20, col);
            self.fonts.draw_text_mid(
                fb,
                W,
                H,
                selected,
                16,
                lx + 46,
                y - 3,
                row_h - 5,
                if selected { WHITE } else { TEXT },
                name,
            );
            self.fonts.draw_text_mid(
                fb,
                W,
                H,
                false,
                11,
                lx + 46,
                y + 13,
                row_h - 8,
                MUTED,
                desc,
            );
        }
        if len > visible {
            let track_h = (visible as i32) * row_h - 5;
            let thumb_h = (track_h * visible as i32 / len as i32).max(16);
            let thumb_y = ly + ((track_h - thumb_h) * sel as i32 / (len as i32 - 1).max(1));
            fill_rect(fb, lx + lw + 4, ly, 3, track_h, PANEL2);
            fill_rect(fb, lx + lw + 4, thumb_y, 3, thumb_h, ACCENT);
        }
    }

    fn draw_confirm(&mut self, fb: &mut [u32], action: PowerAction) {
        fill_rect_alpha(fb, 0, 40, W as i32, H as i32 - 40, 0x000000, 170);
        let bx = 120;
        let by = 168;
        let bw = 400;
        let bh = 150;
        fill_rect(fb, bx, by, bw, bh, PANEL);
        stroke_rect(fb, bx, by, bw, bh, ACCENT);
        fill_rect(fb, bx, by, bw, 4, ACCENT);
        let (title, msg) = match action {
            PowerAction::Reboot => ("¿Reiniciar la consola?", "Se cerrará la sesión actual."),
            PowerAction::PowerOff => ("¿Apagar la consola?", "Se cerrará la sesión actual."),
        };
        let tw = self.fonts.text_width(true, 20, title);
        self.fonts
            .draw_text(fb, W, H, true, 20, bx + (bw - tw) / 2, by + 52, WHITE, title);
        let mw = self.fonts.text_width(false, 14, msg);
        self.fonts
            .draw_text(fb, W, H, false, 14, bx + (bw - mw) / 2, by + 82, MUTED, msg);
        let hint = "A Sí    B No";
        let hw = self.fonts.text_width(true, 15, hint);
        self.fonts
            .draw_text(fb, W, H, true, 15, bx + (bw - hw) / 2, by + 122, ACCENT, hint);
    }

    fn draw_network(&mut self, fb: &mut [u32]) {
        self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, "Red");
        let mut y = 116;
        if self.net_loading && self.net_lines.is_empty() {
            self.fonts.draw_text(
                fb, W, H, false, 15, 22, y, MUTED, "Consultando interfaces…",
            );
            return;
        }
        for (i, line) in self.net_lines.iter().take(13).enumerate() {
            if line.is_empty() {
                y += 10;
                continue;
            }
            let bold = i == 0 || line.ends_with(':');
            let text = self.fonts.fit_text(bold, 14, line, 596);
            self.fonts.draw_text(
                fb,
                W,
                H,
                bold,
                14,
                22,
                y,
                if bold { TEXT } else { MUTED },
                &text,
            );
            y += 23;
        }
        if self.net_lines.is_empty() && !self.net_loading {
            self.fonts
                .draw_text(fb, W, H, false, 14, 22, y, MUTED, "Sin datos de red.");
        } else if self.net_lines.len() > 13 {
            self.fonts.draw_text(
                fb,
                W,
                H,
                false,
                12,
                22,
                420,
                MUTED,
                &format!("… {} líneas más", self.net_lines.len() - 13),
            );
        }
    }

    fn draw_update(&mut self, fb: &mut [u32]) {
        self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, "Actualización OTA");
        let ver = self.fonts.fit_text(
            false,
            15,
            &format!("Versión instalada: {}", si::current_version()),
            596,
        );
        self.fonts.draw_text(fb, W, H, false, 15, 22, 112, MUTED, &ver);

        let px = 20;
        let py = 140;
        let pw = 600;
        let ph = 250;
        fill_rect(fb, px, py, pw, ph, PANEL);
        stroke_rect(fb, px, py, pw, ph, BORDER);

        let dots = ".".repeat(1 + ((now_ms() / 400) % 3) as usize);
        let (title, desc, color): (String, String, u32) = match &self.ota {
            OtaState::Idle => ("Listo para comprobar".into(), "Pulsa A para buscar actualizaciones.".into(), MUTED),
            OtaState::Checking => ("Buscando actualizaciones…".into(), "Consultando releases del fork R36S-Dev.".into(), ACCENT),
            OtaState::Available(v) => (
                format!("Actualización disponible: {v}"),
                "Pulsa A para descargar (~1.4 GB) y verificar. Se aplica al reiniciar.".into(),
                ACCENT,
            ),
            OtaState::UpToDate => ("Al día".into(), "No hay una versión más nueva publicada.".into(), ACCENT),
            OtaState::Error(e) => (format!("Sin conexión o error{dots}"), format!("Detalle: {e}"), AMBER),
            OtaState::Installing(v) => (
                format!("Instalando {v}…"),
                "Descargando y verificando. No apagues ni cierres la consola.".into(),
                ACCENT,
            ),
            OtaState::Installed(v) => (
                format!("{v} instalada"),
                "Lista para aplicar. Pulsa A para reiniciar ahora o B para seguir.".into(),
                ACCENT,
            ),
            OtaState::InstallError(v, e) => (
                format!("Error instalando {v}"),
                format!("{e} — Pulsa A para reintentar."),
                DANGER,
            ),
        };
        let title_fit = self.fonts.fit_text(true, 18, &title, pw - 48);
        self.fonts.draw_text(fb, W, H, true, 18, px + 24, py + 56, color, &title_fit);
        // Wrap description into up to 3 lines of ~66 chars.
        let mut line = String::new();
        let mut ly = py + 94;
        for word in desc.split_whitespace() {
            if line.len() + word.len() + 1 > 62 {
                let t = self.fonts.fit_text(false, 14, &line, pw - 48);
                self.fonts.draw_text(fb, W, H, false, 14, px + 24, ly, MUTED, &t);
                ly += 22;
                line.clear();
            }
            if !line.is_empty() {
                line.push(' ');
            }
            line.push_str(word);
        }
        if !line.is_empty() {
            let t = self.fonts.fit_text(false, 14, &line, pw - 48);
            self.fonts.draw_text(fb, W, H, false, 14, px + 24, ly, MUTED, &t);
        }
        if matches!(self.ota, OtaState::Installing(_)) {
            let bar_y = py + ph - 44;
            fill_rect(fb, px + 24, bar_y, pw - 48, 10, PANEL2);
            let phase = ((now_ms() / 25) % 100) as i32;
            let w = (pw - 48) * 25 / 100;
            let x = px + 24 + ((pw - 48 - w) * phase / 100);
            fill_rect(fb, x, bar_y, w, 10, ACCENT);
        }
        if matches!(self.ota, OtaState::Checking) {
            let msg = format!("Espera{dots}");
            self.fonts.draw_text(fb, W, H, false, 13, px + 24, py + ph - 28, MUTED, &msg);
        }
    }

    fn draw_bar_screen(
        &mut self,
        fb: &mut [u32],
        title: &str,
        pct: u8,
        big: String,
        sub: String,
        color: u32,
    ) {
        self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, title);
        let bw = self.fonts.text_width(true, 40, &big);
        self.fonts
            .draw_text(fb, W, H, true, 40, (W as i32 - bw) / 2, 190, color, &big);
        let sx = 40;
        let sy = 240;
        let sw = 560;
        let sh = 24;
        fill_rect(fb, sx, sy, sw, sh, PANEL2);
        stroke_rect(fb, sx, sy, sw, sh, BORDER);
        let fill = (sw - 4) * pct as i32 / 100;
        fill_rect(fb, sx + 2, sy + 2, fill, sh - 4, color);
        let tw = self.fonts.text_width(false, 13, &sub);
        self.fonts
            .draw_text(fb, W, H, false, 13, (W as i32 - tw) / 2, 300, MUTED, &sub);
    }

    fn draw_volume(&mut self, fb: &mut [u32]) {
        match self.volume {
            Some(v) => {
                let big = if self.volume_muted {
                    "MUTE".to_string()
                } else {
                    format!("{v}%")
                };
                let sub = if self.volume_muted {
                    "Silenciado · A para quitar silencio".to_string()
                } else {
                    "Salida PipeWire (wpctl)".to_string()
                };
                let color = if self.volume_muted { MUTED } else { ACCENT };
                self.draw_bar_screen(fb, "Volumen", if self.volume_muted { 0 } else { v }, big, sub, color);
            }
            None => {
                self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, "Volumen");
                self.fonts.draw_text(
                    fb,
                    W,
                    H,
                    false,
                    15,
                    22,
                    130,
                    AMBER,
                    "Salida de audio no disponible (wpctl / PipeWire).",
                );
            }
        }
    }

    fn draw_brightness(&mut self, fb: &mut [u32]) {
        match self.brightness {
            Some((raw, max)) => {
                let pct = si::raw_to_pct(raw, max);
                let big = format!("{pct}%");
                let sub = format!("Backlight: {raw}/{max} (5% mínimo)");
                self.draw_bar_screen(fb, "Brillo", pct, big, sub, 0xFBBF24);
            }
            None => {
                self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, "Brillo");
                self.fonts.draw_text(
                    fb,
                    W,
                    H,
                    false,
                    15,
                    22,
                    130,
                    AMBER,
                    "Backlight no disponible en este dispositivo.",
                );
            }
        }
    }

    fn draw_info(&mut self, fb: &mut [u32]) {
        self.fonts.draw_text(fb, W, H, true, 21, 22, 78, TEXT, "Información");
        let px = 20;
        let py = 96;
        let pw = 600;
        let ph = 330;
        fill_rect(fb, px, py, pw, ph, PANEL);
        stroke_rect(fb, px, py, pw, ph, BORDER);
        let mut y = py + 32;
        for (label, value) in &self.info {
            self.fonts
                .draw_text(fb, W, H, true, 13, px + 16, y, MUTED, label);
            let t = self.fonts.fit_text(false, 14, value, pw - 132);
            self.fonts
                .draw_text(fb, W, H, false, 14, px + 116, y, TEXT, &t);
            y += 36;
        }
    }

    fn draw_running(&mut self, fb: &mut [u32], title: &str, elapsed: Duration) {
        fill_rect(fb, 0, 42, W as i32, H as i32 - 76, BG);
        let h = "Ejecutando";
        let hw = self.fonts.text_width(false, 16, h);
        self.fonts
            .draw_text(fb, W, H, false, 16, (W as i32 - hw) / 2, 200, MUTED, h);
        let t = self.fonts.fit_text(true, 23, title, 560);
        let tw = self.fonts.text_width(true, 23, &t);
        self.fonts
            .draw_text(fb, W, H, true, 23, (W as i32 - tw) / 2, 236, WHITE, &t);
        let dots = ".".repeat(1 + ((elapsed.as_millis() / 400) % 3) as usize);
        let dw = self.fonts.text_width(true, 24, &dots);
        self.fonts
            .draw_text(fb, W, H, true, 24, (W as i32 - dw) / 2, 280, ACCENT, &dots);
        let hint = "Fn+Start o L1+Select+Start: cerrar juego";
        let hw = self.fonts.text_width(false, 13, hint);
        self.fonts.draw_text(
            fb,
            W,
            H,
            false,
            13,
            (W as i32 - hw) / 2,
            330,
            MUTED,
            hint,
        );
    }
}

fn now_ms() -> u128 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0)
}

fn apply_event(app: &mut App, ev: UiEvent) {
    match ev {
        UiEvent::Input(i) => app.handle_input(i),
        UiEvent::NetLoaded(lines) => {
            app.net_lines = lines;
            app.net_loading = false;
        }
        UiEvent::OtaChecked(res) => {
            app.ota = match res {
                Ok(Some(v)) => OtaState::Available(v),
                Ok(None) => OtaState::UpToDate,
                Err(e) => OtaState::Error(e),
            };
        }
        UiEvent::OtaInstalled(res) => {
            let ver = match &app.ota {
                OtaState::Installing(v) => v.clone(),
                _ => String::new(),
            };
            app.ota = match res {
                Ok(()) => {
                    eprintln!("r36s-launcher: OTA {ver} instalada en /storage/.update");
                    OtaState::Installed(ver)
                }
                Err(e) => {
                    eprintln!("r36s-launcher: OTA {ver} falló: {e}");
                    OtaState::InstallError(ver, e)
                }
            };
        }
    }
}

// ---------------------------------------------------------------- input

fn spawn_input(
    tx: Sender<UiEvent>,
    device: Option<PathBuf>,
    grab: bool,
) -> Result<()> {
    let mut dev = r36s_input::open_gamepad(device.as_deref())?;
    if grab && !grab_ok(&mut dev) {
        eprintln!("r36s-launcher: aviso: no se pudo hacer EVIOCGRAB (¿otro lector?)");
    }
    thread::spawn(move || {
        let mut fn_down = false;
        let mut start_down = false;
        let mut select_down = false;
        let mut l1_down = false;
        let mut stick_x: i8 = 0;
        let mut stick_y: i8 = 0;
        loop {
            let events = match dev.fetch_events() {
                Ok(ev) => ev,
                Err(e) => {
                    eprintln!("r36s-launcher: error evdev: {e}");
                    thread::sleep(Duration::from_millis(200));
                    continue;
                }
            };
            for ev in events {
                let et = ev.event_type();
                let c = ev.code();
                let v = ev.value();
                let send = |i: UiInput| {
                    let _ = tx.send(UiEvent::Input(i));
                };
                if et == r36s_input::EventType::KEY {
                    match c {
                        code::BTN_A if v == 1 => send(UiInput::Confirm),
                        code::BTN_B if v == 1 => send(UiInput::Back),
                        code::BTN_X if v == 1 => send(UiInput::Favorite),
                        code::DPAD_UP if v == 1 => send(UiInput::Up),
                        code::DPAD_DOWN if v == 1 => send(UiInput::Down),
                        code::DPAD_LEFT if v == 1 => send(UiInput::Left),
                        code::DPAD_RIGHT if v == 1 => send(UiInput::Right),
                        code::BTN_START => {
                            start_down = v != 0;
                            if v == 1 {
                                if fn_down || (select_down && l1_down) {
                                    send(UiInput::Quit);
                                } else {
                                    send(UiInput::Menu);
                                }
                            }
                        }
                        code::BTN_FN => {
                            fn_down = v != 0;
                            if fn_down && start_down {
                                send(UiInput::Quit);
                            }
                        }
                        code::BTN_SELECT => {
                            select_down = v != 0;
                            if select_down && l1_down && start_down {
                                send(UiInput::Quit);
                            }
                        }
                        code::BTN_L1 => {
                            l1_down = v != 0;
                            if v == 1 {
                                send(UiInput::PageUp);
                            }
                            if select_down && l1_down && start_down {
                                send(UiInput::Quit);
                            }
                        }
                        code::BTN_R1 if v == 1 => send(UiInput::PageDown),
                        _ => {}
                    }
                } else if et == r36s_input::EventType::ABSOLUTE {
                    if c == code::ABS_Y {
                        let dir = if v <= -900 {
                            -1
                        } else if v >= 900 {
                            1
                        } else if v.abs() <= 450 {
                            0
                        } else {
                            stick_y
                        };
                        if dir != stick_y {
                            stick_y = dir;
                            match dir {
                                -1 => send(UiInput::Up),
                                1 => send(UiInput::Down),
                                _ => {}
                            }
                        }
                    } else if c == code::ABS_X {
                        let dir = if v <= -900 {
                            -1
                        } else if v >= 900 {
                            1
                        } else if v.abs() <= 450 {
                            0
                        } else {
                            stick_x
                        };
                        if dir != stick_x {
                            stick_x = dir;
                            match dir {
                                -1 => send(UiInput::Left),
                                1 => send(UiInput::Right),
                                _ => {}
                            }
                        }
                    }
                }
            }
        }
    });
    Ok(())
}

fn grab_ok(dev: &mut r36s_input::Device) -> bool {
    dev.grab().is_ok()
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let config_path = PathBuf::from(
        arg_value(&args, "--config")
            .unwrap_or_else(|| "/usr/config/emulationstation/es_systems.cfg".into()),
    );

    if args.iter().any(|a| a == "--list") {
        let cat = Catalog::load(&config_path)?;
        for e in &cat.entries {
            println!("{:<12} {:>4} juegos  {}", e.def.name, e.games.len(), e.def.fullname);
            for g in e.games.iter().take(3) {
                println!("    - {}  [{}]", g.title, build_command(&e.def, &g.path));
            }
        }
        return Ok(());
    }

    let device = arg_value(&args, "--device").map(PathBuf::from);
    let grab = args.iter().any(|a| a == "--grab");

    let (tx, rx): (Sender<UiEvent>, Receiver<UiEvent>) = mpsc::channel();
    let mut app = App::new(config_path, tx.clone())?;
    spawn_input(tx, device, grab).context("iniciando lectura del gamepad (r36s_Gamepad)")?;

    let mut sdl = Sdl::new("R36S-Dev")?;

    // Draw the first frame before entering the loop.
    app.draw(&mut sdl.fb);
    sdl.present()?;

    // Event-driven redraw: only draw on input/state change, plus a light
    // clock/battery poll. While a game runs the window is hidden and we only
    // poll its child process (no rendering, idle CPU near zero).
    let mut dirty = true;
    let mut visible = true;
    let mut last_clock = clock_hm();
    let mut last_bat = battery_percent();
    let mut last_tick = Instant::now();

    while !app.quit {
        let busy = app.running.is_some()
            || app.toast.is_some()
            || app.net_loading
            || matches!(app.ota, OtaState::Checking | OtaState::Installing(_));
        let timeout = if busy {
            Duration::from_millis(150)
        } else {
            Duration::from_millis(500)
        };
        match rx.recv_timeout(timeout) {
            Ok(ev) => {
                apply_event(&mut app, ev);
                dirty = true;
                while let Ok(ev) = rx.try_recv() {
                    apply_event(&mut app, ev);
                }
            }
            Err(RecvTimeoutError::Timeout) => {}
            Err(RecvTimeoutError::Disconnected) => break,
        }
        if app.quit {
            break;
        }

        if app.poll_running() {
            dirty = true;
        }
        app.check_kill_deadline();

        if let Some((_, at)) = &app.toast {
            if at.elapsed() >= Duration::from_secs(3) {
                app.toast = None;
                dirty = true;
            }
        }

        // Visibility follows game state: hide the launcher while a game or
        // port owns the screen, then show it again when the game exits.
        let want_visible = app.running.is_none();
        if want_visible != visible {
            visible = want_visible;
            eprintln!(
                "r36s-launcher: ventana {}",
                if visible {
                    "visible"
                } else {
                    "oculta (juego en curso)"
                }
            );
            sdl.set_visible(visible);
            if visible {
                dirty = true;
                last_clock = clock_hm();
                last_bat = battery_percent();
            }
            last_tick = Instant::now();
        }

        if !visible {
            continue;
        }

        if last_tick.elapsed() >= Duration::from_millis(500) {
            last_tick = Instant::now();
            let c = clock_hm();
            let b = battery_percent();
            if c != last_clock || b != last_bat {
                last_clock = c;
                last_bat = b;
                dirty = true;
            }
            // Animated elements only while the window is actually visible.
            if app.toast.is_some() || app.running.is_some() || busy {
                dirty = true;
            }
        }

        if dirty {
            app.draw(&mut sdl.fb);
            sdl.present()?;
            dirty = false;
        }
    }

    if let Some(mut run) = app.running.take() {
        let _ = run.child.wait();
    }
    drop(sdl);
    if app.es_requested {
        eprintln!("r36s-launcher: solicitado arranque de EmulationStation (exit 42)");
        std::process::exit(42);
    }
    eprintln!("r36s-launcher: saliendo");
    Ok(())
}
