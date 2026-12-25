//! r36s-pad-hid: expose the R36S gamepad as a USB HID gamepad gadget.
//!
//! Reads the `r36s_Gamepad` evdev device (EVIOCGRAB by default) and writes
//! HID input reports to `/dev/hidg0` created by the `usb_f_hid` configfs
//! gadget. Exit combo: Fn+Start (or Ctrl-C / SIGTERM).

mod hid;

use std::fs::{File, OpenOptions};
use std::io::{ErrorKind, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

#[cfg(unix)]
use std::os::unix::fs::OpenOptionsExt;

#[cfg(unix)]
const O_NONBLOCK: i32 = 0x800;

use anyhow::{Context, Result};
use clap::Parser;
use r36s_input::{open_gamepad, AxisConfig, EventType, Mapper, PadState};

#[derive(Parser, Debug)]
#[command(name = "r36s-pad-hid", version, about)]
struct Args {
    /// HID gadget device created by the kernel HID function.
    #[arg(long, default_value = "/dev/hidg0")]
    hidg: PathBuf,

    /// Report rate in Hz.
    #[arg(long, default_value_t = 125)]
    rate: u32,

    /// evdev device path (default: auto-detect the device named r36s_Gamepad).
    #[arg(long)]
    device: Option<PathBuf>,

    /// Do not grab the evdev device exclusively (frontend keeps receiving input).
    #[arg(long)]
    no_grab: bool,

    /// Do not invert Y / RY when mapping the raw evdev axes.
    #[arg(long)]
    no_invert_y: bool,

    /// Raw deadzone in evdev units (kernel default is 64).
    #[arg(long)]
    deadzone: Option<i32>,

    /// Print the binary HID report descriptor and exit (used by the gadget script).
    #[arg(long)]
    dump_descriptor: bool,

    /// Raw full-scale axis value (kernel reports -1800..1800).
    #[arg(long)]
    raw_max: Option<i32>,
}

fn write_report(file: &mut File, report: &[u8; hid::REPORT_LEN]) -> std::io::Result<()> {
    file.write_all(report)
}

fn main() -> Result<()> {
    let args = Args::parse();
    if args.dump_descriptor {
        std::io::stdout().write_all(hid::REPORT_DESCRIPTOR)?;
        return Ok(());
    }
    if args.rate == 0 || args.rate > 1000 {
        anyhow::bail!("--rate must be between 1 and 1000 Hz");
    }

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
        "r36s-pad-hid: hidg={} rate={}Hz grab={} cfg={:?}",
        args.hidg.display(),
        args.rate,
        grabbed,
        cfg
    );

    let state = Arc::new(Mutex::new(PadState::default()));
    let exit_combo = Arc::new(AtomicBool::new(false));
    let stop = Arc::new(AtomicBool::new(false));

    {
        let stop = stop.clone();
        let _ = ctrlc::set_handler(move || stop.store(true, Ordering::SeqCst));
    }

    // Reader thread: blocking evdev loop updating shared state.
    {
        let state = state.clone();
        let exit_combo = exit_combo.clone();
        let stop = stop.clone();
        thread::spawn(move || {
            let mut mapper = Mapper::new(cfg);
            'outer: loop {
                if stop.load(Ordering::SeqCst) {
                    break;
                }
                let events = match device.fetch_events() {
                    Ok(ev) => ev,
                    Err(e) => {
                        eprintln!("r36s-pad-hid: fetch_events error: {e}");
                        thread::sleep(Duration::from_millis(200));
                        continue;
                    }
                };
                for ev in events {
                    let et = ev.event_type();
                    let code = ev.code();
                    let value = ev.value();
                    if et == EventType::KEY {
                        if mapper.feed_key(code, value) {
                            exit_combo.store(true, Ordering::SeqCst);
                        }
                    } else if et == EventType::ABSOLUTE {
                        mapper.feed_abs(code, value);
                    }
                    *state.lock().unwrap_or_else(|p| p.into_inner()) = mapper.state();
                    if exit_combo.load(Ordering::SeqCst) {
                        break 'outer;
                    }
                }
            }
        });
    }

    // Writer thread: own the hidg file so a blocked USB write cannot stop
    // reading the physical gamepad or handling signals.
    let hidg_path = args.hidg.clone();
    let writer_stop = stop.clone();
    let writer_state = state.clone();
    let rate = args.rate;
    let (done_tx, done_rx) = mpsc::channel();
    thread::spawn(move || {
        let interval = Duration::from_nanos(1_000_000_000u64 / rate as u64);
        let mut next = Instant::now();
        let mut file: Option<File> = None;
        let mut writes: u64 = 0;
        let mut errors: u64 = 0;
        let mut window_start = Instant::now();
        let mut window_writes: u64 = 0;

        while !writer_stop.load(Ordering::SeqCst) {
            next += interval;
            let now = Instant::now();
            if next > now {
                thread::sleep(next - now);
            } else if now.duration_since(next) > Duration::from_millis(100) {
                next = now;
            }

            if file.is_none() {
                let mut options = OpenOptions::new();
                options.write(true);
                #[cfg(unix)]
                options.custom_flags(O_NONBLOCK);
                match options.open(&hidg_path) {
                    Ok(f) => {
                        eprintln!("r36s-pad-hid: opened {}", hidg_path.display());
                        file = Some(f);
                    }
                    Err(e) => {
                        if errors == 0 || errors % 250 == 0 {
                            eprintln!("r36s-pad-hid: waiting for {} ({e})", hidg_path.display());
                        }
                        errors += 1;
                        continue;
                    }
                }
            }

            let current = *writer_state.lock().unwrap_or_else(|p| p.into_inner());
            let report = hid::encode_report(&current);
            if let Some(f) = file.as_mut() {
                match write_report(f, &report) {
                    Ok(()) => {
                        writes += 1;
                        window_writes += 1;
                    }
                    Err(e)
                        if matches!(e.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted) => {}
                    Err(e) => {
                        errors += 1;
                        if errors <= 3 || errors % 500 == 0 {
                            eprintln!("r36s-pad-hid: hidg write error ({errors}): {e}");
                        }
                        file = None;
                    }
                }
            }

            if window_start.elapsed() >= Duration::from_secs(5) {
                let secs = window_start.elapsed().as_secs_f64();
                eprintln!(
                    "r36s-pad-hid: writes={} rate={:.1}Hz errors={} grab={}",
                    writes,
                    window_writes as f64 / secs,
                    errors,
                    grabbed
                );
                window_start = Instant::now();
                window_writes = 0;
            }
        }

        // Best effort: release all inputs before exiting.
        if let Some(f) = file.as_mut() {
            let _ = write_report(f, &hid::encode_report(&PadState::default()));
        }
        let _ = writes;
        let _ = done_tx.send(());
    });

    while !exit_combo.load(Ordering::SeqCst) && !stop.load(Ordering::SeqCst) {
        thread::sleep(Duration::from_millis(50));
    }

    stop.store(true, Ordering::SeqCst);
    // Do not let a stuck USB write block shutdown: the wrapper tears the
    // gadget down immediately after this process exits.
    let _ = done_rx.recv_timeout(Duration::from_millis(300));
    let reason = if exit_combo.load(Ordering::SeqCst) {
        "Fn+Start combo"
    } else {
        "signal"
    };
    eprintln!("r36s-pad-hid: exiting ({reason})");
    Ok(())
}
