//! R36S input support: evdev reader, physical-to-Xbox key mapping, axis
//! calibration and dedicated-mode exit combo (Fn+Start).
//!
//! Hardware facts (verified on an original R36S with ROCKNIX 20261201):
//! - The kernel exposes one evdev device named `r36s_Gamepad` (driver
//!   `rocknix-singleadc-joypad`, DT node `odroidgo3-joypad`), usually
//!   `/dev/input/event3`, plus `/dev/input/js0`.
//! - Axes range nominally -1800..1800 (fuzz 32, flat 32, deadzone 64).
//!   Observed travel is not always full-scale, so the normalization can be
//!   re-calibrated with [`AxisConfig`].
//! - Face buttons follow the *physical* labels of the shell: physical A is
//!   `BTN_EAST` (305), physical B is `BTN_SOUTH` (304), physical X is
//!   `BTN_NORTH` (307), physical Y is `BTN_WEST` (308).

use std::path::{Path, PathBuf};

pub use evdev::{Device, EventType, InputEvent};

/// Kernel input device name of the R36S gamepad.
pub const R36S_GAMEPAD_NAME: &str = "r36s_Gamepad";

/// Linux evdev key/axis codes emitted by the R36S gamepad (verified with evtest).
pub mod code {
    // Face buttons (physical labels on the R36S shell)
    pub const BTN_B: u16 = 304; // BTN_SOUTH
    pub const BTN_A: u16 = 305; // BTN_EAST
    pub const BTN_X: u16 = 307; // BTN_NORTH
    pub const BTN_Y: u16 = 308; // BTN_WEST
    // Shoulders / triggers
    pub const BTN_L1: u16 = 310; // BTN_TL
    pub const BTN_R1: u16 = 311; // BTN_TR
    pub const BTN_L2: u16 = 312; // BTN_TL2 (digital on R36S)
    pub const BTN_R2: u16 = 313; // BTN_TR2 (digital on R36S)
    // System buttons
    pub const BTN_SELECT: u16 = 314;
    pub const BTN_START: u16 = 315;
    pub const BTN_FN: u16 = 316; // BTN_MODE, reserved for hotkeys/exit combo
    pub const BTN_L3: u16 = 317; // BTN_THUMBL
    pub const BTN_R3: u16 = 318; // BTN_THUMBR
    // D-pad
    pub const DPAD_UP: u16 = 544;
    pub const DPAD_DOWN: u16 = 545;
    pub const DPAD_LEFT: u16 = 546;
    pub const DPAD_RIGHT: u16 = 547;
    // Absolute axes (Linux input-event-codes.h: ABS_X=0, ABS_Y=1, ABS_Z=2,
    // ABS_RX=3, ABS_RY=4, ABS_RZ=5; verified on-device with evtest).
    pub const ABS_X: u16 = 0;
    pub const ABS_Y: u16 = 1;
    pub const ABS_RX: u16 = 3;
    pub const ABS_RY: u16 = 4;
}

/// Xbox 360 / XInput compatible button bitmask (matches ViGEm `XButtons`).
pub mod x360 {
    pub const DPAD_UP: u16 = 0x0001;
    pub const DPAD_DOWN: u16 = 0x0002;
    pub const DPAD_LEFT: u16 = 0x0004;
    pub const DPAD_RIGHT: u16 = 0x0008;
    pub const START: u16 = 0x0010;
    pub const BACK: u16 = 0x0020;
    pub const LEFT_THUMB: u16 = 0x0040;
    pub const RIGHT_THUMB: u16 = 0x0080;
    pub const LEFT_SHOULDER: u16 = 0x0100;
    pub const RIGHT_SHOULDER: u16 = 0x0200;
    pub const GUIDE: u16 = 0x0400;
    pub const A: u16 = 0x1000;
    pub const B: u16 = 0x2000;
    pub const X: u16 = 0x4000;
    pub const Y: u16 = 0x8000;
}

/// Axis normalization configuration.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AxisConfig {
    /// Raw deadzone radius (evdev units). Values with |raw| <= deadzone map to 0.
    pub deadzone: i32,
    /// Raw full-scale value (the kernel reports -1800..1800 on the R36S).
    pub raw_max: i32,
    /// Invert Y (left stick). Linux evdev Y is down-positive, XInput Y is up-positive.
    pub invert_y: bool,
    /// Invert RY (right stick).
    pub invert_ry: bool,
}

impl Default for AxisConfig {
    fn default() -> Self {
        Self {
            deadzone: 64,
            raw_max: 1800,
            invert_y: true,
            invert_ry: true,
        }
    }
}

/// Normalize and clamp one raw axis value into the i16 range used by XInput.
///
/// Applies deadzone, deadzone rescaling (edge of deadzone = 0, raw_max = 32767),
/// optional inversion, and saturates on overflow.
pub fn normalize_axis(raw: i32, invert: bool, cfg: &AxisConfig) -> i16 {
    if cfg.raw_max <= 0 {
        return 0;
    }
    let raw_max = cfg.raw_max;
    let deadzone = cfg.deadzone.abs().min(raw_max - 1).max(0);
    let v = raw.clamp(-raw_max, raw_max);
    if v.abs() <= deadzone {
        return 0;
    }
    let magnitude = (v.abs() - deadzone) as i64 * 32767 / (raw_max - deadzone) as i64;
    let magnitude = magnitude.clamp(0, 32767) as i32;
    let signed = if v < 0 { -magnitude } else { magnitude };
    let out = if invert { -signed } else { signed };
    out.clamp(i16::MIN as i32, i16::MAX as i32) as i16
}

/// Logical gamepad state, already in Xbox 360 layout.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct PadState {
    pub buttons: u16,
    pub left_trigger: u8,
    pub right_trigger: u8,
    pub lx: i16,
    pub ly: i16,
    pub rx: i16,
    pub ry: i16,
}

impl PadState {
    fn set_button(&mut self, bit: u16, pressed: bool) {
        if pressed {
            self.buttons |= bit;
        } else {
            self.buttons &= !bit;
        }
    }
}

/// Map a Linux key code to an Xbox button bit. Returns `None` for keys that are
/// not forwarded (Fn is a hotkey, unknown codes are ignored).
pub fn map_key_to_button(code: u16) -> Option<u16> {
    use crate::code as c;
    use crate::x360 as x;
    Some(match code {
        c::BTN_A => x::A,
        c::BTN_B => x::B,
        c::BTN_X => x::X,
        c::BTN_Y => x::Y,
        c::BTN_L1 => x::LEFT_SHOULDER,
        c::BTN_R1 => x::RIGHT_SHOULDER,
        c::BTN_SELECT => x::BACK,
        c::BTN_START => x::START,
        c::BTN_L3 => x::LEFT_THUMB,
        c::BTN_R3 => x::RIGHT_THUMB,
        c::DPAD_UP => x::DPAD_UP,
        c::DPAD_DOWN => x::DPAD_DOWN,
        c::DPAD_LEFT => x::DPAD_LEFT,
        c::DPAD_RIGHT => x::DPAD_RIGHT,
        _ => return None,
    })
}

/// Transforms evdev events into logical pad state.
///
/// Fn is mapped to the Xbox Guide button (`x360::GUIDE`) so the host can see it.
/// Fn+Start is the dedicated-mode exit combo: when both are held,
/// [`Mapper::feed_key`] returns `true` and the agent exits.
#[derive(Debug, Clone)]
pub struct Mapper {
    state: PadState,
    cfg: AxisConfig,
    fn_down: bool,
    start_down: bool,
}

impl Mapper {
    pub fn new(cfg: AxisConfig) -> Self {
        Self {
            state: PadState::default(),
            cfg,
            fn_down: false,
            start_down: false,
        }
    }

    pub fn axis_config(&self) -> &AxisConfig {
        &self.cfg
    }

    pub fn state(&self) -> PadState {
        self.state
    }

    /// Reset all buttons/triggers/axes to neutral (e.g. on read timeout).
    pub fn reset(&mut self) {
        self.state = PadState::default();
        self.fn_down = false;
        self.start_down = false;
    }

    /// Feed a key event. Returns `true` if the Fn+Start exit combo is active.
    pub fn feed_key(&mut self, raw_code: u16, value: i32) -> bool {
        let pressed = value != 0; // 1 = press, 2 = autorepeat, 0 = release
        match raw_code {
            code::BTN_FN => {
                self.fn_down = pressed;
                self.state.set_button(x360::GUIDE, pressed);
            }
            code::BTN_START => {
                self.start_down = pressed;
                self.state.set_button(x360::START, pressed);
            }
            code::BTN_L2 => self.state.left_trigger = if pressed { 255 } else { 0 },
            code::BTN_R2 => self.state.right_trigger = if pressed { 255 } else { 0 },
            other => {
                if let Some(bit) = map_key_to_button(other) {
                    self.state.set_button(bit, pressed);
                }
            }
        }
        self.fn_down && self.start_down
    }

    /// Feed an absolute axis event (raw value from evdev).
    pub fn feed_abs(&mut self, raw_code: u16, raw_value: i32) {
        match raw_code {
            code::ABS_X => {
                self.state.lx = normalize_axis(raw_value, false, &self.cfg);
            }
            code::ABS_Y => {
                self.state.ly = normalize_axis(raw_value, self.cfg.invert_y, &self.cfg);
            }
            code::ABS_RX => {
                self.state.rx = normalize_axis(raw_value, false, &self.cfg);
            }
            code::ABS_RY => {
                self.state.ry = normalize_axis(raw_value, self.cfg.invert_ry, &self.cfg);
            }
            _ => {}
        }
    }
}

/// Find the first `/dev/input/event*` device named `name`.
pub fn find_event_device(name: &str) -> Option<PathBuf> {
    evdev::enumerate()
        .find(|(_, dev)| dev.name() == Some(name))
        .map(|(path, _)| path)
}

/// Open the R36S gamepad: explicit path if given, otherwise auto-detect by name.
pub fn open_gamepad(path: Option<&Path>) -> anyhow::Result<Device> {
    if let Some(p) = path {
        return Ok(Device::open(p)?);
    }
    let (found_path, dev) = evdev::enumerate()
        .find(|(_, d)| d.name() == Some(R36S_GAMEPAD_NAME))
        .ok_or_else(|| {
            anyhow::anyhow!(
                "no evdev device named '{}' found; pass --device /dev/input/eventN",
                R36S_GAMEPAD_NAME
            )
        })?;
    eprintln!("using input device {} ({})", found_path.display(), R36S_GAMEPAD_NAME);
    Ok(dev)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn axis_deadzone_zero() {
        let cfg = AxisConfig::default();
        assert_eq!(normalize_axis(0, false, &cfg), 0);
        assert_eq!(normalize_axis(64, false, &cfg), 0);
        assert_eq!(normalize_axis(-64, false, &cfg), 0);
    }

    #[test]
    fn axis_full_scale() {
        let cfg = AxisConfig::default();
        assert_eq!(normalize_axis(1800, false, &cfg), 32767);
        assert_eq!(normalize_axis(-1800, false, &cfg), -32767);
        // Saturation beyond raw_max
        assert_eq!(normalize_axis(9999, false, &cfg), 32767);
        assert_eq!(normalize_axis(-9999, false, &cfg), -32767);
    }

    #[test]
    fn axis_inversion() {
        let cfg = AxisConfig::default();
        assert_eq!(normalize_axis(900, true, &cfg), -normalize_axis(900, false, &cfg));
        assert_eq!(normalize_axis(-900, true, &cfg), -normalize_axis(-900, false, &cfg));
    }

    #[test]
    fn axis_deadzone_rescale_edge() {
        let cfg = AxisConfig::default();
        // First value past deadzone is small, not a jump to full scale
        let v = normalize_axis(65, false, &cfg);
        assert!(v > 0 && v < 100, "unexpected v={v}");
    }

    #[test]
    fn keymap_physical_labels() {
        assert_eq!(map_key_to_button(code::BTN_A), Some(x360::A));
        assert_eq!(map_key_to_button(code::BTN_B), Some(x360::B));
        assert_eq!(map_key_to_button(code::BTN_X), Some(x360::X));
        assert_eq!(map_key_to_button(code::BTN_Y), Some(x360::Y));
        assert_eq!(map_key_to_button(code::BTN_SELECT), Some(x360::BACK));
        assert_eq!(map_key_to_button(code::BTN_START), Some(x360::START));
        assert_eq!(map_key_to_button(code::DPAD_UP), Some(x360::DPAD_UP));
        assert_eq!(map_key_to_button(code::BTN_FN), None);
        assert_eq!(map_key_to_button(999), None);
    }

    #[test]
    fn mapper_buttons_and_triggers() {
        let mut m = Mapper::new(AxisConfig::default());
        assert!(!m.feed_key(code::BTN_A, 1));
        assert!(!m.feed_key(code::BTN_L2, 1));
        assert!(!m.feed_key(code::BTN_R2, 1));
        let s = m.state();
        assert_eq!(s.buttons & x360::A, x360::A);
        assert_eq!(s.left_trigger, 255);
        assert_eq!(s.right_trigger, 255);
        m.feed_key(code::BTN_A, 0);
        m.feed_key(code::BTN_L2, 0);
        m.feed_key(code::BTN_R2, 0);
        let s = m.state();
        assert_eq!(s.buttons & x360::A, 0);
        assert_eq!(s.left_trigger, 0);
        assert_eq!(s.right_trigger, 0);
    }

    #[test]
    fn fn_start_exit_combo() {
        let mut m = Mapper::new(AxisConfig::default());
        // Start alone: not an exit, forwarded as START
        assert!(!m.feed_key(code::BTN_START, 1));
        assert_ne!(m.state().buttons & x360::START, 0);
        // Holding Start and then pressing Fn completes the combo
        assert!(m.feed_key(code::BTN_FN, 1));
        // Releasing Start clears the combo and the forwarded START bit
        assert!(!m.feed_key(code::BTN_START, 0));
        assert_eq!(m.state().buttons & x360::START, 0);

        // Fn pressed first, then Start
        let mut m = Mapper::new(AxisConfig::default());
        assert!(!m.feed_key(code::BTN_FN, 1));
        assert!(m.feed_key(code::BTN_START, 1));
    }

    #[test]
    fn axis_code_values_match_linux_abi() {
        // Regression: right stick is ABS_RX=3 / ABS_RY=4 (not 2/3).
        assert_eq!(code::ABS_X, 0);
        assert_eq!(code::ABS_Y, 1);
        assert_eq!(code::ABS_RX, 3);
        assert_eq!(code::ABS_RY, 4);
    }

    #[test]
    fn fn_maps_to_guide() {
        let mut m = Mapper::new(AxisConfig::default());
        assert!(!m.feed_key(code::BTN_FN, 1));
        assert_eq!(m.state().buttons & x360::GUIDE, x360::GUIDE);
        assert!(!m.feed_key(code::BTN_FN, 0));
        assert_eq!(m.state().buttons & x360::GUIDE, 0);
    }

    #[test]
    fn mapper_axes_events() {
        let mut m = Mapper::new(AxisConfig::default());
        m.feed_abs(code::ABS_X, 1800);
        m.feed_abs(code::ABS_Y, 1800);
        m.feed_abs(code::ABS_RX, -1800);
        m.feed_abs(code::ABS_RY, -900);
        let s = m.state();
        assert_eq!(s.lx, 32767);
        assert_eq!(s.ly, -32767); // inverted: Linux Y down-positive
        assert_eq!(s.rx, -32767);
        assert!(s.ry > 0); // inverted -900 -> positive

        // Right stick vertical/horizontal use ABS_RX=3 / ABS_RY=4 on the wire.
        let mut m = Mapper::new(AxisConfig::default());
        m.feed_abs(code::ABS_RX, 1800);
        m.feed_abs(code::ABS_RY, 1800);
        let s = m.state();
        assert_eq!(s.rx, 32767);
        assert_eq!(s.ry, -32767);
        assert_eq!(s.lx, 0);
        assert_eq!(s.ly, 0);
    }
}
