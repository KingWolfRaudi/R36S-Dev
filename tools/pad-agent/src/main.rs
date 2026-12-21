//! r36s-pad-agent — stream the R36S gamepad to a host receiver as a virtual Xbox 360 pad.
//!
//! Dedicated mode: grabs the evdev device exclusively (EVIOCGRAB) so
//! EmulationStation does not react to input while the console acts as a gamepad.
//! Exit combo: Fn+Start (or Ctrl-C / SIGTERM).

use std::fs;
use std::net::{SocketAddr, ToSocketAddrs, UdpSocket};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use anyhow::{Context, Result};
use clap::Parser;
use r36s_input::{open_gamepad, AxisConfig, EventType, Mapper};
use r36s_transport::{StatePacket, BATTERY_UNKNOWN, DEFAULT_PORT, FLAG_EVIOCGRAB};

#[derive(Parser, Debug)]
#[command(name = "r36s-pad-agent", version, about)]
struct Args {
    /// Host receiver IP or hostname (UDP packets are sent to <host>:<port>).
    #[arg(long)]
    host: String,

    /// UDP destination port.
    #[arg(long, default_value_t = DEFAULT_PORT)]
    port: u16,

    /// Packet rate in Hz.
    #[arg(long, default_value_t = 125)]
    rate: u32,

    /// evdev device path (default: auto-detect the device named r36s_Gamepad).
    #[arg(long)]
    device: Option<PathBuf>,

    /// Do not grab the evdev device exclusively (ES keeps receiving input).
    #[arg(long)]
    no_grab: bool,

    /// Do not invert Y / RY when mapping to XInput (send raw Y direction).
    #[arg(long)]
    no_invert_y: bool,

    /// Raw deadzone in evdev units (kernel default is 64).
    #[arg(long)]
    deadzone: Option<i32>,

    /// Raw full-scale axis value (kernel reports -1800..1800).
    #[arg(long)]
    raw_max: Option<i32>,
}

fn read_u64(path: &str) -> Option<u64> {
    fs::read_to_string(path).ok()?.trim().parse().ok()
}

fn read_battery_percent() -> u8 {
    if let Ok(s) = fs::read_to_string("/sys/class/power_supply/battery/capacity") {
        if let Ok(v) = s.trim().parse::<u8>() {
            if v <= 100 {
                return v;
            }
        }
    }
    if let (Some(now), Some(full)) = (
        read_u64("/sys/class/power_supply/battery/charge_now"),
        read_u64("/sys/class/power_supply/battery/charge_full"),
    ) {
        if full > 0 {
            return ((now.saturating_mul(100) / full).min(100)) as u8;
        }
    }
    BATTERY_UNKNOWN
}

fn resolve_dest(host: &str, port: u16) -> Result<SocketAddr> {
    let mut addrs = (host, port)
        .to_socket_addrs()
        .with_context(|| format!("cannot resolve {host}:{port}"))?;
    let addrs: Vec<SocketAddr> = addrs.by_ref().collect();
    addrs
        .iter()
        .find(|a| a.is_ipv4())
        .or_else(|| addrs.first())
        .copied()
        .ok_or_else(|| anyhow::anyhow!("no addresses resolved for {host}:{port}"))
}

fn main() -> Result<()> {
    let args = Args::parse();
    if args.rate == 0 || args.rate > 1000 {
        anyhow::bail!("--rate must be between 1 and 1000 Hz");
    }

    let dest = resolve_dest(&args.host, args.port)?;
    let mut cfg = AxisConfig::default();
    if args.no_invert_y {
        cfg.invert_y = false;
        cfg.invert_ry = false;
    }
    if let Some(dz) = args.deadzone {
        cfg.deadzone = dz.max(0);
    }
    if let Some(m) = args.raw_max {
        if m > 0 {
            cfg.raw_max = m;
        }
    }

    let mut device = open_gamepad(args.device.as_deref())?;
    let grabbed = if args.no_grab {
        false
    } else {
        device
            .grab()
            .with_context(|| "failed to grab evdev device (EVIOCGRAB) - is another reader grabbing it?")?;
        true
    };
    eprintln!(
        "r36s-pad-agent: dest={} rate={}Hz grab={} cfg={:?}",
        dest, args.rate, grabbed, cfg
    );

    let mapper = Arc::new(Mutex::new(Mapper::new(cfg)));
    let exit_combo = Arc::new(AtomicBool::new(false));
    let stop = Arc::new(AtomicBool::new(false));

    // Ctrl-C / SIGTERM -> graceful exit (drops device, which ungrabs it).
    {
        let stop = stop.clone();
        let _ = ctrlc::set_handler(move || {
            stop.store(true, Ordering::SeqCst);
        });
    }

    // Reader thread: blocking evdev loop updating shared state.
    {
        let mapper = mapper.clone();
        let exit_combo = exit_combo.clone();
        let stop = stop.clone();
        thread::spawn(move || {
            'outer: loop {
                if stop.load(Ordering::SeqCst) {
                    break;
                }
                let events = match device.fetch_events() {
                    Ok(ev) => ev,
                    Err(e) => {
                        eprintln!("r36s-pad-agent: fetch_events error: {e}");
                        thread::sleep(Duration::from_millis(200));
                        continue;
                    }
                };
                for ev in events {
                    let et = ev.event_type();
                    let code = ev.code();
                    let value = ev.value();
                    let mut m = match mapper.lock() {
                        Ok(m) => m,
                        Err(poisoned) => poisoned.into_inner(),
                    };
                    if et == EventType::KEY {
                        if m.feed_key(code, value) {
                            exit_combo.store(true, Ordering::SeqCst);
                        }
                    } else if et == EventType::ABSOLUTE {
                        m.feed_abs(code, value);
                    }
                    drop(m);
                    if exit_combo.load(Ordering::SeqCst) {
                        break 'outer;
                    }
                }
            }
        });
    }

    let sock = UdpSocket::bind(("0.0.0.0", 0)).context("failed to bind UDP socket")?;
    sock.set_nonblocking(true)?;

    let start = Instant::now();
    let interval = Duration::from_nanos(1_000_000_000u64 / args.rate as u64);
    let mut next = Instant::now();
    let mut seq: u16 = 0;
    let mut sent: u64 = 0;
    let mut errors: u64 = 0;
    let mut window_start = Instant::now();
    let mut window_sent: u64 = 0;
    let mut battery = read_battery_percent();
    let mut last_battery_read = Instant::now();

    while !exit_combo.load(Ordering::SeqCst) && !stop.load(Ordering::SeqCst) {
        next += interval;
        let now = Instant::now();
        if next > now {
            thread::sleep(next - now);
        } else if now.duration_since(next) > Duration::from_millis(100) {
            // We fell behind (e.g. system suspend): resync the schedule.
            next = now;
        }

        if last_battery_read.elapsed() >= Duration::from_secs(2) {
            battery = read_battery_percent();
            last_battery_read = Instant::now();
        }

        let state = match mapper.lock() {
            Ok(m) => m.state(),
            Err(poisoned) => poisoned.into_inner().state(),
        };
        let flags = if grabbed { FLAG_EVIOCGRAB } else { 0 };
        let packet = StatePacket {
            seq,
            timestamp_ms: start.elapsed().as_millis() as u32,
            buttons: state.buttons,
            left_trigger: state.left_trigger,
            right_trigger: state.right_trigger,
            lx: state.lx,
            ly: state.ly,
            rx: state.rx,
            ry: state.ry,
            battery,
            flags,
        };
        let bytes = packet.encode();
        match sock.send_to(&bytes, dest) {
            Ok(_) => {
                sent += 1;
                window_sent += 1;
            }
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
            Err(e) => {
                errors += 1;
                if errors <= 3 || errors % 500 == 0 {
                    eprintln!("r36s-pad-agent: send error ({errors}): {e}");
                }
            }
        }
        seq = seq.wrapping_add(1);

        if window_start.elapsed() >= Duration::from_secs(5) {
            let secs = window_start.elapsed().as_secs_f64();
            eprintln!(
                "r36s-pad-agent: sent={} rate={:.1}Hz errors={} battery={}% grab={}",
                sent,
                window_sent as f64 / secs,
                errors,
                if battery == BATTERY_UNKNOWN { String::from("?") } else { battery.to_string() },
                grabbed
            );
            window_start = Instant::now();
            window_sent = 0;
        }
    }

    // Best-effort neutral state so the host releases any held buttons.
    let neutral = StatePacket {
        seq,
        timestamp_ms: start.elapsed().as_millis() as u32,
        buttons: 0,
        left_trigger: 0,
        right_trigger: 0,
        lx: 0,
        ly: 0,
        rx: 0,
        ry: 0,
        battery,
        flags: 0,
    };
    let _ = sock.send_to(&neutral.encode(), dest);

    let reason = if exit_combo.load(Ordering::SeqCst) {
        "Fn+Start combo"
    } else {
        "signal"
    };
    eprintln!("r36s-pad-agent: exiting ({reason}); sent {sent} packets, {errors} errors");
    Ok(())
}
