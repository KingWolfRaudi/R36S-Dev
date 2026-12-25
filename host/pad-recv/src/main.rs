//! r36s-pad-recv - host receiver for the R36S pad agent.
//!
//! Listens for `StatePacket` UDP datagrams and feeds a virtual Xbox 360
//! controller through ViGEmBus (Windows) or /dev/uinput (Linux). With
//! `--print` (or on other non-Windows platforms) it only prints state changes
//! and link statistics.
//!
//! Watchdog: if no valid packet arrives for `--timeout-ms`, the virtual pad is
//! reset to neutral so buttons never stay stuck.

use std::net::{SocketAddr, UdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::Result;
use clap::Parser;
use r36s_transport::{StatePacket, DEFAULT_PORT, FLAG_EVIOCGRAB};

#[derive(Parser, Debug)]
#[command(name = "r36s-pad-recv", version, about)]
struct Args {
    /// UDP port to listen on.
    #[arg(long, default_value_t = DEFAULT_PORT)]
    port: u16,

    /// Address to bind (default: all interfaces).
    #[arg(long, default_value = "0.0.0.0")]
    bind: String,

    /// Print incoming state changes and stats; do not create a virtual pad.
    #[arg(long)]
    print: bool,

    /// Watchdog timeout in milliseconds: release all inputs after this silence.
    #[arg(long, default_value_t = 1000)]
    timeout_ms: u64,

    /// Socket poll interval in milliseconds.
    #[arg(long, default_value_t = 100)]
    poll_ms: u64,

    /// Optional run time in seconds (then exit cleanly, releasing the virtual pad).
    #[arg(long)]
    duration: Option<u64>,
}

#[cfg(windows)]
struct Backend {
    target: vigem_client::Xbox360Wired<vigem_client::Client>,
}

#[cfg(windows)]
impl Backend {
    fn new() -> Result<Self> {
        let client = vigem_client::Client::connect()
            .map_err(|e| anyhow::anyhow!("ViGEmBus connect failed (is ViGEmBus installed/running?): {e}"))?;
        let mut target = vigem_client::Xbox360Wired::new(client, vigem_client::TargetId::XBOX360_WIRED);
        target
            .plugin()
            .map_err(|e| anyhow::anyhow!("ViGEm plug-in failed: {e}"))?;
        target
            .wait_ready()
            .map_err(|e| anyhow::anyhow!("ViGEm target not ready: {e}"))?;
        Ok(Self { target })
    }

    fn update(&mut self, p: &StatePacket) -> Result<()> {
        let gamepad = vigem_client::XGamepad {
            buttons: vigem_client::XButtons(p.buttons),
            left_trigger: p.left_trigger,
            right_trigger: p.right_trigger,
            thumb_lx: p.lx,
            thumb_ly: p.ly,
            thumb_rx: p.rx,
            thumb_ry: p.ry,
        };
        self.target
            .update(&gamepad)
            .map_err(|e| anyhow::anyhow!("ViGEm update failed: {e}"))?;
        Ok(())
    }
}

#[cfg(target_os = "linux")]
struct Backend {
    device: evdev::uinput::VirtualDevice,
    last: Option<StatePacket>,
}

#[cfg(target_os = "linux")]
impl Backend {
    fn new() -> Result<Self> {
        use evdev::{
            uinput::VirtualDevice, AbsInfo, AbsoluteAxisCode, AttributeSet, BusType, InputId,
            KeyCode, UinputAbsSetup,
        };

        let mut keys = AttributeSet::<KeyCode>::new();
        for key in [
            KeyCode::BTN_SOUTH,
            KeyCode::BTN_EAST,
            KeyCode::BTN_WEST,
            KeyCode::BTN_NORTH,
            KeyCode::BTN_TL,
            KeyCode::BTN_TR,
            KeyCode::BTN_SELECT,
            KeyCode::BTN_START,
            KeyCode::BTN_MODE,
            KeyCode::BTN_THUMBL,
            KeyCode::BTN_THUMBR,
        ] {
            keys.insert(key);
        }

        let stick = |code| {
            UinputAbsSetup::new(code, AbsInfo::new(0, -32767, 32767, 0, 0, 0))
        };
        let trigger = |code| UinputAbsSetup::new(code, AbsInfo::new(0, 0, 255, 0, 0, 0));
        let hat = |code| UinputAbsSetup::new(code, AbsInfo::new(0, -1, 1, 0, 0, 0));

        let device = VirtualDevice::builder()?
            .name("R36S Virtual Gamepad")
            .input_id(InputId::new(BusType::BUS_USB, 0x045e, 0x028e, 0x0114))
            .with_keys(&keys)?
            .with_absolute_axis(&stick(AbsoluteAxisCode::ABS_X))?
            .with_absolute_axis(&stick(AbsoluteAxisCode::ABS_Y))?
            .with_absolute_axis(&stick(AbsoluteAxisCode::ABS_RX))?
            .with_absolute_axis(&stick(AbsoluteAxisCode::ABS_RY))?
            .with_absolute_axis(&trigger(AbsoluteAxisCode::ABS_Z))?
            .with_absolute_axis(&trigger(AbsoluteAxisCode::ABS_RZ))?
            .with_absolute_axis(&hat(AbsoluteAxisCode::ABS_HAT0X))?
            .with_absolute_axis(&hat(AbsoluteAxisCode::ABS_HAT0Y))?
            .build()?;
        Ok(Self { device, last: None })
    }

    fn update(&mut self, p: &StatePacket) -> Result<()> {
        use evdev::{AbsoluteAxisCode as Abs, EventType, InputEvent, KeyCode as Key};

        let prev = self.last.unwrap_or_default();
        let mut events = Vec::with_capacity(32);
        for (xbit, key) in [
            (r36s_input::x360::A, Key::BTN_SOUTH),
            (r36s_input::x360::B, Key::BTN_EAST),
            (r36s_input::x360::X, Key::BTN_WEST),
            (r36s_input::x360::Y, Key::BTN_NORTH),
            (r36s_input::x360::LEFT_SHOULDER, Key::BTN_TL),
            (r36s_input::x360::RIGHT_SHOULDER, Key::BTN_TR),
            (r36s_input::x360::BACK, Key::BTN_SELECT),
            (r36s_input::x360::START, Key::BTN_START),
            (r36s_input::x360::GUIDE, Key::BTN_MODE),
            (r36s_input::x360::LEFT_THUMB, Key::BTN_THUMBL),
            (r36s_input::x360::RIGHT_THUMB, Key::BTN_THUMBR),
        ] {
            let old = prev.buttons & xbit != 0;
            let new = p.buttons & xbit != 0;
            if old != new {
                events.push(InputEvent::new(EventType::KEY.0, key.0, new as i32));
            }
        }
        let mut axis = |code: Abs, old: i32, new: i32| {
            if old != new {
                events.push(InputEvent::new(EventType::ABSOLUTE.0, code.0, new));
            }
        };
        axis(Abs::ABS_X, prev.lx as i32, p.lx as i32);
        axis(Abs::ABS_Y, -(prev.ly as i32), -(p.ly as i32));
        axis(Abs::ABS_RX, prev.rx as i32, p.rx as i32);
        axis(Abs::ABS_RY, -(prev.ry as i32), -(p.ry as i32));
        axis(Abs::ABS_Z, prev.left_trigger as i32, p.left_trigger as i32);
        axis(Abs::ABS_RZ, prev.right_trigger as i32, p.right_trigger as i32);

        let hat = |buttons: u16| -> (i32, i32) {
            let x = if buttons & r36s_input::x360::DPAD_RIGHT != 0 {
                1
            } else if buttons & r36s_input::x360::DPAD_LEFT != 0 {
                -1
            } else {
                0
            };
            let y = if buttons & r36s_input::x360::DPAD_DOWN != 0 {
                1
            } else if buttons & r36s_input::x360::DPAD_UP != 0 {
                -1
            } else {
                0
            };
            (x, y)
        };
        let (ox, oy) = hat(prev.buttons);
        let (nx, ny) = hat(p.buttons);
        axis(Abs::ABS_HAT0X, ox, nx);
        axis(Abs::ABS_HAT0Y, oy, ny);

        if !events.is_empty() {
            self.device.emit(&events)?;
        }
        self.last = Some(*p);
        Ok(())
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
struct Backend;

#[cfg(not(any(windows, target_os = "linux")))]
impl Backend {
    fn new() -> Result<Self> {
        Ok(Backend)
    }
    fn update(&mut self, _p: &StatePacket) -> Result<()> {
        Ok(())
    }
}

fn neutral() -> StatePacket {
    StatePacket::default()
}

/// Compare only user-visible input state (ignore sequence number and timestamp).
fn same_inputs(a: &StatePacket, b: &StatePacket) -> bool {
    a.buttons == b.buttons
        && a.left_trigger == b.left_trigger
        && a.right_trigger == b.right_trigger
        && a.lx == b.lx
        && a.ly == b.ly
        && a.rx == b.rx
        && a.ry == b.ry
        && a.battery == b.battery
        && a.flags == b.flags
}

fn main() -> Result<()> {
    let mut args = Args::parse();
    if args.timeout_ms == 0 {
        args.timeout_ms = 1000;
    }
    if args.poll_ms == 0 {
        args.poll_ms = 100;
    }

    #[cfg(not(any(windows, target_os = "linux")))]
    if !args.print {
        eprintln!("r36s-pad-recv: no virtual pad backend on this OS; falling back to --print");
        args.print = true;
    }

    let sock = UdpSocket::bind((args.bind.as_str(), args.port))
        .map_err(|e| anyhow::anyhow!("cannot bind UDP {}:{}: {e}", args.bind, args.port))?;
    sock.set_read_timeout(Some(Duration::from_millis(args.poll_ms)))?;
    let mode = if args.print {
        "print"
    } else if cfg!(windows) {
        "ViGEm"
    } else {
        "uinput"
    };
    eprintln!(
        "r36s-pad-recv: listening on {}:{} ({} mode, watchdog {} ms)",
        args.bind, args.port, mode, args.timeout_ms
    );

    let stop = Arc::new(AtomicBool::new(false));
    {
        let stop = stop.clone();
        let _ = ctrlc::set_handler(move || stop.store(true, Ordering::SeqCst));
    }

    let mut backend: Option<Backend> = if args.print {
        None
    } else {
        Some(Backend::new()?)
    };
    if backend.is_some() {
        eprintln!("r36s-pad-recv: virtual Xbox 360 controller plugged in");
    }

    let mut buf = [0u8; 64];
    let mut last_valid: Option<Instant> = None;
    let mut last_seq: Option<u16> = None;
    let mut last_state: Option<StatePacket> = None;
    let mut link_up = false;
    let mut total: u64 = 0;
    let mut bad: u64 = 0;
    let mut lost: u64 = 0;
    let mut update_errors: u64 = 0;
    let mut window_count: u64 = 0;
    let mut window_start = Instant::now();
    let mut last_src: Option<SocketAddr> = None;
    let start = Instant::now();

    while !stop.load(Ordering::SeqCst) {
        if let Some(d) = args.duration {
            if start.elapsed() >= Duration::from_secs(d) {
                break;
            }
        }
        match sock.recv_from(&mut buf) {
            Ok((n, src)) => match StatePacket::decode(&buf[..n]) {
                Ok(p) => {
                    total += 1;
                    window_count += 1;
                    last_src = Some(src);
                    if let Some(prev) = last_seq {
                        let expected = prev.wrapping_add(1);
                        if p.seq != expected {
                            lost += p.seq.wrapping_sub(expected) as u64;
                        }
                    }
                    last_seq = Some(p.seq);
                    last_valid = Some(Instant::now());

                    if !link_up {
                        link_up = true;
                        if args.print {
                            println!("[link] up from {src}");
                        }
                    }
                    let changed = last_state.as_ref().map_or(true, |prev| !same_inputs(prev, &p));
                    if args.print && changed {
                        println!(
                            "[{}] btn=0x{:04X} lt={:3} rt={:3} l=({:6},{:6}) r=({:6},{:6}) batt={} flags=0x{:02X} t={}ms",
                            src,
                            p.buttons,
                            p.left_trigger,
                            p.right_trigger,
                            p.lx,
                            p.ly,
                            p.rx,
                            p.ry,
                            if p.battery == r36s_transport::BATTERY_UNKNOWN {
                                String::from("?")
                            } else {
                                format!("{}%", p.battery)
                            },
                            p.flags,
                            p.timestamp_ms
                        );
                    }
                    if let Some(b) = backend.as_mut() {
                        if let Err(e) = b.update(&p) {
                            update_errors += 1;
                            if update_errors <= 3 || update_errors % 500 == 0 {
                                eprintln!("r36s-pad-recv: {e}");
                            }
                        }
                    }
                    last_state = Some(p);
                }
                Err(e) => {
                    bad += 1;
                    if bad <= 5 {
                        eprintln!("r36s-pad-recv: bad packet from {src}: {e}");
                    }
                }
            },
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut | std::io::ErrorKind::Interrupted
                ) => {}
            Err(e) => {
                eprintln!("r36s-pad-recv: recv error: {e}");
            }
        }

        // Watchdog: silence releases everything (buttons must never stick).
        if link_up && last_valid.map_or(false, |t| t.elapsed() >= Duration::from_millis(args.timeout_ms)) {
            link_up = false;
            last_seq = None;
            let n = neutral();
            if args.print {
                println!("[link] timeout ({} ms) -> neutral state", args.timeout_ms);
            }
            if let Some(b) = backend.as_mut() {
                if let Err(e) = b.update(&n) {
                    eprintln!("r36s-pad-recv: watchdog update failed: {e}");
                }
            }
            last_state = Some(n);
        }

        if window_start.elapsed() >= Duration::from_secs(5) {
            let secs = window_start.elapsed().as_secs_f64();
            let updown = if last_state.map_or(false, |s| s.flags & FLAG_EVIOCGRAB != 0) {
                "grab"
            } else {
                "no-grab"
            };
            eprintln!(
                "r36s-pad-recv: {:.1} pkt/s total={} bad={} lost={} upd_err={} link={} {} src={}",
                window_count as f64 / secs,
                total,
                bad,
                lost,
                update_errors,
                if link_up { "up" } else { "down" },
                updown,
                last_src.map_or_else(|| String::from("-"), |a| a.to_string())
            );
            window_count = 0;
            window_start = Instant::now();
        }
    }

    // Graceful shutdown: neutral state, then drop the backend (unplugs the pad).
    if let Some(b) = backend.as_mut() {
        let _ = b.update(&neutral());
    }
    if args.print {
        println!("[exit] total={total} bad={bad} lost={lost}");
    }
    Ok(())
}
