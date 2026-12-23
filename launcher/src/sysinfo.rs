//! System helpers used by the launcher menus: version/identity, battery,
//! audio (wpctl/PipeWire), backlight, network status (NetworkManager) and OTA
//! updates through our own `/usr/bin/rocknix-update`.

use std::fs;
use std::path::Path;
use std::process::Command;

pub fn os_release_value(key: &str) -> Option<String> {
    let text = fs::read_to_string("/etc/os-release").ok()?;
    parse_os_release_value(&text, key)
}

pub fn parse_os_release_value(text: &str, key: &str) -> Option<String> {
    let prefix = format!("{key}=");
    for line in text.lines() {
        if let Some(v) = line.strip_prefix(&prefix) {
            return Some(v.trim().trim_matches('"').to_string());
        }
    }
    None
}

pub fn current_version() -> String {
    os_release_value("OS_VERSION").unwrap_or_else(|| "desconocida".into())
}

pub fn local_ipv4() -> Option<String> {
    unsafe {
        let fd = libc::socket(libc::AF_INET, libc::SOCK_DGRAM, 0);
        if fd < 0 {
            return None;
        }
        let mut addr: libc::sockaddr_in = std::mem::zeroed();
        addr.sin_family = libc::AF_INET as libc::sa_family_t;
        addr.sin_port = 80u16.to_be();
        // 192.168.10.1: UDP connect does not send packets, just picks the route.
        addr.sin_addr = libc::in_addr {
            s_addr: u32::from_ne_bytes([192, 168, 10, 1]),
        };
        let rc = libc::connect(
            fd,
            &addr as *const libc::sockaddr_in as *const libc::sockaddr,
            std::mem::size_of::<libc::sockaddr_in>() as libc::socklen_t,
        );
        if rc != 0 {
            libc::close(fd);
            return None;
        }
        let mut out: libc::sockaddr_in = std::mem::zeroed();
        let mut len = std::mem::size_of::<libc::sockaddr_in>() as libc::socklen_t;
        let rc = libc::getsockname(
            fd,
            &mut out as *mut libc::sockaddr_in as *mut libc::sockaddr,
            &mut len,
        );
        libc::close(fd);
        if rc != 0 {
            return None;
        }
        let b = out.sin_addr.s_addr.to_ne_bytes();
        Some(format!("{}.{}.{}.{}", b[0], b[1], b[2], b[3]))
    }
}

pub fn cpu_temp_c() -> Option<f32> {
    for i in 0..4 {
        let p = format!("/sys/class/thermal/thermal_zone{i}/temp");
        if let Ok(s) = fs::read_to_string(&p) {
            if let Ok(v) = s.trim().parse::<i32>() {
                return Some(v as f32 / 1000.0);
            }
        }
    }
    None
}

pub fn mem_available_mb() -> Option<u64> {
    let text = fs::read_to_string("/proc/meminfo").ok()?;
    parse_meminfo_mb(&text, "MemAvailable")
}

pub fn parse_meminfo_mb(text: &str, key: &str) -> Option<u64> {
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix(key) {
            let rest = rest.trim_start_matches(':').trim();
            let kb: u64 = rest.split_whitespace().next()?.parse().ok()?;
            return Some(kb / 1024);
        }
    }
    None
}

pub fn uptime_text() -> String {
    let Ok(text) = fs::read_to_string("/proc/uptime") else {
        return "--".into();
    };
    let secs = text
        .split_whitespace()
        .next()
        .and_then(|s| s.parse::<f64>().ok())
        .unwrap_or(0.0) as u64;
    format_uptime(secs)
}

pub fn format_uptime(secs: u64) -> String {
    let h = secs / 3600;
    let m = (secs % 3600) / 60;
    if h > 0 {
        format!("{h} h {m} min")
    } else {
        format!("{m} min")
    }
}

pub fn battery_capacity() -> Option<u8> {
    fs::read_to_string("/sys/class/power_supply/battery/capacity")
        .ok()?
        .trim()
        .parse::<u8>()
        .ok()
        .filter(|v| *v <= 100)
}

pub fn battery_status() -> Option<String> {
    fs::read_to_string("/sys/class/power_supply/battery/status")
        .ok()
        .map(|s| s.trim().to_string())
}

pub fn kernel_release() -> String {
    fs::read_to_string("/proc/sys/kernel/osrelease")
        .map(|s| s.trim().to_string())
        .unwrap_or_else(|_| "--".into())
}

pub fn hostname() -> String {
    let mut buf = [0u8; 128];
    unsafe {
        if libc::gethostname(buf.as_mut_ptr() as *mut libc::c_char, buf.len()) == 0 {
            let end = buf.iter().position(|b| *b == 0).unwrap_or(buf.len());
            let s = String::from_utf8_lossy(&buf[..end]).into_owned();
            if !s.is_empty() {
                return s;
            }
        }
    }
    "--".into()
}

/// Returns label/value pairs for the Info screen.
pub fn info_pairs() -> Vec<(String, String)> {
    let mut v = Vec::new();
    v.push((
        "Versión".into(),
        format!(
            "ROCKNIX {} · build {}",
            current_version(),
            os_release_value("BUILD_ID")
                .map(|b| b.chars().take(7).collect::<String>())
                .unwrap_or_else(|| "--".into())
        ),
    ));
    v.push(("Kernel".into(), format!("{} ({})", kernel_release(), hostname())));
    if let Some(ip) = local_ipv4() {
        v.push(("Red".into(), format!("IP local {ip}")));
    }
    if let Some(b) = battery_capacity() {
        let st = battery_status().unwrap_or_default();
        let st = match st.as_str() {
            "Charging" => "cargando",
            "Discharging" => "descargando",
            "Full" => "llena",
            "Not charging" => "sin carga",
            _ => "",
        };
        v.push((
            "Batería".into(),
            if st.is_empty() {
                format!("{b}%")
            } else {
                format!("{b}% · {st}")
            },
        ));
    }
    if let Some(t) = cpu_temp_c() {
        v.push(("Temperatura".into(), format!("{:.0} °C", t)));
    }
    if let Some(m) = mem_available_mb() {
        v.push(("RAM libre".into(), format!("{m} MB")));
    }
    v.push(("Encendida".into(), uptime_text()));
    v
}

// ------------------------------------------------------------------ audio

pub fn parse_volume(text: &str) -> Option<(u8, bool)> {
    let idx = text.find("Volume:")?;
    let rest = text[idx + "Volume:".len()..].trim_start();
    let num: String = rest
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '.' || *c == '-')
        .collect();
    let v: f32 = num.parse().ok()?;
    let pct = (v * 100.0).round().clamp(0.0, 100.0) as u8;
    Some((pct, text.contains("[MUTED]")))
}

pub fn volume_get() -> Option<(u8, bool)> {
    let out = Command::new("wpctl")
        .args(["get-volume", "@DEFAULT_AUDIO_SINK@"])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    parse_volume(&String::from_utf8_lossy(&out.stdout))
}

pub fn volume_set(pct: u8) -> bool {
    Command::new("wpctl")
        .args([
            "set-volume",
            "@DEFAULT_AUDIO_SINK@",
            &format!("{}%", pct.min(100)),
        ])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

pub fn volume_toggle_mute() -> bool {
    Command::new("wpctl")
        .args(["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

// -------------------------------------------------------------- backlight

const BACKLIGHT_DIR: &str = "/sys/class/backlight/backlight";

pub fn brightness_get() -> Option<(i32, i32)> {
    let b = fs::read_to_string(Path::new(BACKLIGHT_DIR).join("brightness"))
        .ok()?
        .trim()
        .parse::<i32>()
        .ok()?;
    let m = fs::read_to_string(Path::new(BACKLIGHT_DIR).join("max_brightness"))
        .ok()?
        .trim()
        .parse::<i32>()
        .ok()?;
    if m <= 0 {
        return None;
    }
    Some((b, m))
}

pub fn pct_to_raw(pct: u8, max: i32) -> i32 {
    let clamped = pct.min(100) as i32;
    ((max * clamped) + 50) / 100
}

pub fn raw_to_pct(raw: i32, max: i32) -> u8 {
    if max <= 0 {
        return 0;
    }
    ((raw as i64 * 100 + (max as i64 / 2)) / max as i64).clamp(0, 100) as u8
}

pub fn brightness_set_pct(pct: u8) -> bool {
    let Some((_, max)) = brightness_get() else {
        return false;
    };
    // Keep at least 5% so the panel never goes fully black accidentally.
    let pct = pct.clamp(5, 100);
    let raw = pct_to_raw(pct, max).clamp(1, max);
    fs::write(Path::new(BACKLIGHT_DIR).join("brightness"), raw.to_string()).is_ok()
}

// ---------------------------------------------------------------- network

/// Split an `nmcli -t` line into fields: `:` separates fields, `\:` is a
/// literal colon inside a field, `\\` a literal backslash.
pub fn split_nmcli_terse(line: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut chars = line.chars();
    while let Some(c) = chars.next() {
        match c {
            '\\' => {
                if let Some(n) = chars.next() {
                    cur.push(n);
                }
            }
            ':' => {
                out.push(std::mem::take(&mut cur));
            }
            other => cur.push(other),
        }
    }
    out.push(cur);
    out
}

pub fn network_lines() -> Vec<String> {
    let mut lines = Vec::new();
    if let Ok(out) = Command::new("nmcli")
        .args(["-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device", "status"])
        .output()
    {
        if out.status.success() {
            let mut wifi = false;
            for line in String::from_utf8_lossy(&out.stdout).lines() {
                let f = split_nmcli_terse(line);
                if f.len() < 4 || f[1] == "loopback" {
                    continue;
                }
                if f[1] == "wifi" {
                    wifi = true;
                }
                let state = f[2].replace(" (externally)", "");
                lines.push(format!("{} ({}): {} · {}", f[0], f[1], state, f[3]));
            }
            if lines.is_empty() {
                lines.push("Sin interfaces activas (NetworkManager)".into());
            }
            if wifi {
                lines.push(String::new());
                lines.push("Redes Wi-Fi:".into());
                match Command::new("nmcli")
                    .args([
                        "-t",
                        "-f",
                        "SSID,SIGNAL,SECURITY",
                        "device",
                        "wifi",
                        "list",
                        "--rescan",
                        "yes",
                    ])
                    .output()
                {
                    Ok(w) if w.status.success() => {
                        let mut seen = std::collections::HashSet::new();
                        for l in String::from_utf8_lossy(&w.stdout).lines() {
                            let f = split_nmcli_terse(l);
                            if f.len() >= 3 && !f[0].is_empty() && seen.insert(f[0].clone()) {
                                let sec = if f[2].is_empty() {
                "abierta"
            } else {
                f[2].as_str()
            };
                                lines.push(format!("  {} · {}% · {}", f[0], f[1], sec));
                            }
                        }
                        if seen.is_empty() {
                            lines.push("  (ninguna red detectada)".into());
                        }
                    }
                    _ => lines.push("  (error escaneando Wi-Fi)".into()),
                }
            } else {
                lines.push(String::new());
                lines.push("Wi-Fi: sin adaptador Wi-Fi conectado".into());
            }
        }
    } else {
        lines.push("NetworkManager no disponible".into());
    }
    if let Some(ip) = local_ipv4() {
        lines.push(format!("IP local: {ip}"));
    }
    lines
}

// -------------------------------------------------------------------- OTA

fn update_bin() -> String {
    std::env::var("R36S_UPDATE_BIN")
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/usr/bin/rocknix-update".into())
}

pub fn ota_check() -> Result<Option<String>, String> {
    let out = Command::new(update_bin())
        .arg("check")
        .output()
        .map_err(|e| format!("no se pudo ejecutar rocknix-update: {e}"))?;
    let stdout = String::from_utf8_lossy(&out.stdout).trim().to_string();
    let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
    if out.status.success() {
        if stdout.is_empty() {
            Ok(None)
        } else {
            Ok(Some(stdout))
        }
    } else if stdout.contains("No update available") || stdout.is_empty() && stderr.is_empty() {
        Ok(None)
    } else {
        let msg = if !stderr.is_empty() { stderr } else { stdout };
        Err(msg.lines().last().unwrap_or("error desconocido").to_string())
    }
}

pub fn ota_install(version: &str) -> Result<(), String> {
    let out = Command::new(update_bin())
        .arg(version)
        .output()
        .map_err(|e| format!("no se pudo ejecutar rocknix-update: {e}"))?;
    let mut log = String::from_utf8_lossy(&out.stdout).into_owned();
    log.push_str(&String::from_utf8_lossy(&out.stderr));
    let _ = fs::write("/tmp/r36s-launcher-update.log", &log);
    if out.status.success() {
        Ok(())
    } else {
        let last = log
            .lines()
            .rev()
            .map(|l| l.trim())
            .find(|l| !l.is_empty() && !l.chars().all(|c| c == '#'))
            .unwrap_or("error desconocido");
        Err(last.to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn volume_parser() {
        assert_eq!(parse_volume("Volume: 0.60\n"), Some((60, false)));
        assert_eq!(parse_volume("Volume: 0.45 [MUTED]\n"), Some((45, true)));
        assert_eq!(parse_volume("Volume: 1.00"), Some((100, false)));
        assert_eq!(parse_volume("garbage"), None);
    }

    #[test]
    fn backlight_percent_math() {
        assert_eq!(pct_to_raw(100, 255), 255);
        assert_eq!(pct_to_raw(50, 255), 128);
        assert_eq!(pct_to_raw(0, 255), 0);
        assert_eq!(pct_to_raw(150, 255), 255);
        assert_eq!(raw_to_pct(127, 255), 50);
        assert_eq!(raw_to_pct(255, 255), 100);
        assert_eq!(raw_to_pct(0, 255), 0);
    }

    #[test]
    fn os_release_parser() {
        let t = "OS_NAME=\"ROCKNIX\"\nOS_VERSION=\"20261223\"\nOS_BUILD=\"nightly\"\n";
        assert_eq!(parse_os_release_value(t, "OS_VERSION").as_deref(), Some("20261223"));
        assert_eq!(parse_os_release_value(t, "MISSING"), None);
    }

    #[test]
    fn meminfo_parser() {
        let t = "MemTotal:        1005128 kB\nMemAvailable:     720812 kB\n";
        assert_eq!(parse_meminfo_mb(t, "MemAvailable"), Some(703));
        assert_eq!(parse_meminfo_mb(t, "MemFree"), None);
    }

    #[test]
    fn uptime_format() {
        assert_eq!(format_uptime(59), "0 min");
        assert_eq!(format_uptime(3660), "1 h 1 min");
        assert_eq!(format_uptime(7200), "2 h 0 min");
    }

    #[test]
    fn nmcli_terse_split() {
        assert_eq!(
            split_nmcli_terse("My\\:Net:80:WPA2"),
            vec!["My:Net".to_string(), "80".to_string(), "WPA2".to_string()]
        );
        assert_eq!(
            split_nmcli_terse("eth0:ethernet:connected:Wired connection 1"),
            vec![
                "eth0".to_string(),
                "ethernet".to_string(),
                "connected".to_string(),
                "Wired connection 1".to_string()
            ]
        );
        assert_eq!(split_nmcli_terse("a\\\\b:c"), vec!["a\\b".to_string(), "c".to_string()]);
    }
}
