//! HID report descriptor and report encoder for the R36S USB HID gadget.
//!
//! Layout (16 bytes, no report ID):
//! - bytes 0..2: 16 buttons (bit 0 = A, 1 = B, 2 = X, 3 = Y, 4 = LB, 5 = RB,
//!   6 = Back/Select, 7 = Start, 8 = Guide/Fn, 9 = L3, 10 = R3)
//! - byte 2: D-pad hat switch in low nibble (0=up .. 7=up-left, 8=neutral),
//!   high nibble padding
//! - bytes 3..11: LX, LY, RX, RY as signed little-endian i16; Y is reported
//!   negative-up (Linux evdev/SDL convention)
//! - bytes 11..13: LT, RT as u8 (0 or 255, R36S triggers are digital)
//! - bytes 13..16: constant padding

use r36s_input::{x360, PadState};

pub const REPORT_LEN: usize = 16;

/// Generic HID gamepad: 16 buttons, hat switch, 4 signed 16-bit stick axes,
/// 2 unsigned 8-bit trigger axes, 3 bytes padding.
pub const REPORT_DESCRIPTOR: &[u8] = &[
    0x05, 0x01, // Usage Page (Generic Desktop)
    0x09, 0x05, // Usage (Game Pad)
    0xA1, 0x01, // Collection (Application)
    0x05, 0x09, //   Usage Page (Button)
    0x19, 0x01, //   Usage Minimum (Button 1)
    0x29, 0x10, //   Usage Maximum (Button 16)
    0x15, 0x00, //   Logical Minimum (0)
    0x25, 0x01, //   Logical Maximum (1)
    0x75, 0x01, //   Report Size (1)
    0x95, 0x10, //   Report Count (16)
    0x81, 0x02, //   Input (Data,Var,Abs)
    0x05, 0x01, //   Usage Page (Generic Desktop)
    0x09, 0x39, //   Usage (Hat switch)
    0x15, 0x00, //   Logical Minimum (0)
    0x25, 0x07, //   Logical Maximum (7)
    0x35, 0x00, //   Physical Minimum (0)
    0x46, 0x3B, 0x01, // Physical Maximum (315)
    0x65, 0x14, //   Unit (Eng Rot: Angular Pos)
    0x75, 0x04, //   Report Size (4)
    0x95, 0x01, //   Report Count (1)
    0x81, 0x42, //   Input (Data,Var,Abs,Null State)
    0x65, 0x00, //   Unit (None)
    0x75, 0x04, //   Report Size (4)
    0x95, 0x01, //   Report Count (1)
    0x81, 0x03, //   Input (Const,Var,Abs)
    0x09, 0x30, //   Usage (X)
    0x09, 0x31, //   Usage (Y)
    0x09, 0x33, //   Usage (Rx)
    0x09, 0x34, //   Usage (Ry)
    0x16, 0x00, 0x80, // Logical Minimum (-32768)
    0x26, 0xFF, 0x7F, // Logical Maximum (32767)
    0x75, 0x10, //   Report Size (16)
    0x95, 0x04, //   Report Count (4)
    0x81, 0x02, //   Input (Data,Var,Abs)
    0x09, 0x32, //   Usage (Z)
    0x09, 0x35, //   Usage (Rz)
    0x15, 0x00, //   Logical Minimum (0)
    0x26, 0xFF, 0x00, // Logical Maximum (255)
    0x75, 0x08, //   Report Size (8)
    0x95, 0x02, //   Report Count (2)
    0x81, 0x02, //   Input (Data,Var,Abs)
    0x75, 0x08, //   Report Size (8)
    0x95, 0x03, //   Report Count (3)
    0x81, 0x03, //   Input (Const,Var,Abs)
    0xC0, // End Collection
];

fn hat_value(buttons: u16) -> u8 {
    let dx = if buttons & x360::DPAD_RIGHT != 0 {
        1
    } else if buttons & x360::DPAD_LEFT != 0 {
        -1
    } else {
        0
    };
    let dy = if buttons & x360::DPAD_UP != 0 {
        1
    } else if buttons & x360::DPAD_DOWN != 0 {
        -1
    } else {
        0
    };
    match (dx, dy) {
        (0, 1) => 0,
        (1, 1) => 1,
        (1, 0) => 2,
        (1, -1) => 3,
        (0, -1) => 4,
        (-1, -1) => 5,
        (-1, 0) => 6,
        (-1, 1) => 7,
        _ => 8,
    }
}

/// Encode the logical XInput-style pad state into the HID input report.
pub fn encode_report(state: &PadState) -> [u8; REPORT_LEN] {
    let mut report = [0u8; REPORT_LEN];

    let buttons = state.buttons;
    let mut buttons_out: u16 = 0;
    for (xbit, hid_bit) in [
        (x360::A, 0),
        (x360::B, 1),
        (x360::X, 2),
        (x360::Y, 3),
        (x360::LEFT_SHOULDER, 4),
        (x360::RIGHT_SHOULDER, 5),
        (x360::BACK, 6),
        (x360::START, 7),
        (x360::GUIDE, 8),
        (x360::LEFT_THUMB, 9),
        (x360::RIGHT_THUMB, 10),
    ] {
        if buttons & xbit != 0 {
            buttons_out |= 1 << hid_bit;
        }
    }
    report[0..2].copy_from_slice(&buttons_out.to_le_bytes());
    report[2] = hat_value(buttons);

    let ly = state.ly.saturating_neg();
    let ry = state.ry.saturating_neg();
    report[3..5].copy_from_slice(&state.lx.to_le_bytes());
    report[5..7].copy_from_slice(&ly.to_le_bytes());
    report[7..9].copy_from_slice(&state.rx.to_le_bytes());
    report[9..11].copy_from_slice(&ry.to_le_bytes());
    report[11] = state.left_trigger;
    report[12] = state.right_trigger;
    report
}

#[cfg(test)]
mod tests {
    use super::*;
    use r36s_input::AxisConfig;

    fn bit(btn: u16) -> u16 {
        1 << btn
    }

    #[test]
    fn descriptor_is_well_formed() {
        assert!(REPORT_DESCRIPTOR.starts_with(&[0x05, 0x01, 0x09, 0x05, 0xA1, 0x01]));
        assert_eq!(REPORT_DESCRIPTOR.last(), Some(&0xC0));
        // Every Input main item should be 0x81; ensure the descriptor is non-trivial.
        assert!(REPORT_DESCRIPTOR.len() > 60);
    }

    #[test]
    fn neutral_report_is_all_zero_except_hat_neutral() {
        let report = encode_report(&PadState::default());
        let mut expected = [0u8; REPORT_LEN];
        expected[2] = 8;
        assert_eq!(report, expected);
    }

    #[test]
    fn buttons_map_to_hid_bits() {
        let mut state = PadState::default();
        state.buttons = x360::A | x360::B | x360::X | x360::Y
            | x360::LEFT_SHOULDER | x360::RIGHT_SHOULDER
            | x360::BACK | x360::START | x360::GUIDE
            | x360::LEFT_THUMB | x360::RIGHT_THUMB;
        let report = encode_report(&state);
        let buttons = u16::from_le_bytes([report[0], report[1]]);
        assert_eq!(buttons, 0x07FF);
    }

    #[test]
    fn hat_covers_directions_and_diagonals() {
        let cases = [
            (x360::DPAD_UP, 0),
            (x360::DPAD_UP | x360::DPAD_RIGHT, 1),
            (x360::DPAD_RIGHT, 2),
            (x360::DPAD_DOWN | x360::DPAD_RIGHT, 3),
            (x360::DPAD_DOWN, 4),
            (x360::DPAD_DOWN | x360::DPAD_LEFT, 5),
            (x360::DPAD_LEFT, 6),
            (x360::DPAD_UP | x360::DPAD_LEFT, 7),
            (0, 8),
        ];
        for (buttons, expected) in cases {
            let mut state = PadState::default();
            state.buttons = buttons;
            assert_eq!(encode_report(&state)[2] & 0x0F, expected, "buttons=0x{buttons:04X}");
        }
    }

    #[test]
    fn axes_are_little_endian_and_y_is_negative_up() {
        let mut state = PadState::default();
        state.lx = 1234;
        state.ly = 32767;
        state.rx = -1234;
        state.ry = -32767;
        let report = encode_report(&state);
        assert_eq!(i16::from_le_bytes([report[3], report[4]]), 1234);
        assert_eq!(i16::from_le_bytes([report[5], report[6]]), -32767);
        assert_eq!(i16::from_le_bytes([report[7], report[8]]), -1234);
        assert_eq!(i16::from_le_bytes([report[9], report[10]]), 32767);
    }

    #[test]
    fn mapper_state_roundtrips_to_hid() {
        let mut mapper = r36s_input::Mapper::new(AxisConfig::default());
        assert!(!mapper.feed_key(r36s_input::code::BTN_A, 1));
        assert!(!mapper.feed_key(r36s_input::code::BTN_L2, 1));
        assert!(!mapper.feed_key(r36s_input::code::DPAD_LEFT, 1));
        mapper.feed_abs(r36s_input::code::ABS_Y, -1800);
        let report = encode_report(&mapper.state());
        let buttons = u16::from_le_bytes([report[0], report[1]]);
        assert_eq!(buttons, bit(0));
        assert_eq!(report[2] & 0x0F, 6);
        // Physical stick up -> raw evdev -1800 -> XInput +32767 -> HID -32767
        // (Linux evdev/SDL convention: up is negative).
        assert_eq!(i16::from_le_bytes([report[5], report[6]]), -32767);
        assert_eq!(report[11], 255);
        assert_eq!(report[12], 0);
    }
}
