//! Wire protocol v1 for the R36S pad agent.
//!
//! One fixed-size 32-byte UDP datagram carries the complete pad state:
//!
//! ```text
//! offset  size  field
//! 0       4     magic "R36P"
//! 4       1     protocol version (1)
//! 5       1     message type (1 = state)
//! 6       2     sequence number (u16 LE, wraps)
//! 8       4     device timestamp in ms since agent start (u32 LE)
//! 12      2     button bitmask, Xbox 360 layout (u16 LE)
//! 14      1     left trigger (0..=255)
//! 15      1     right trigger (0..=255)
//! 16      2     left stick X (i16 LE)
//! 18      2     left stick Y (i16 LE)
//! 20      2     right stick X (i16 LE)
//! 22      2     right stick Y (i16 LE)
//! 24      1     battery percent (0..=100, 255 = unknown)
//! 25      1     flags (bit0 = evdev grab active)
//! 26      2     reserved (must be 0)
//! 28      2     CRC16/CCITT-FALSE over bytes 0..28 (u16 LE)
//! 30      2     reserved (must be 0)
//! ```

use std::fmt;

pub const MAGIC: [u8; 4] = *b"R36P";
pub const VERSION: u8 = 1;
pub const MSG_STATE: u8 = 1;
pub const PACKET_SIZE: usize = 32;
pub const DEFAULT_PORT: u16 = 47999;
pub const CRC_COVERED: usize = 28;

/// Flag: evdev device is grabbed exclusively (dedicated mode).
pub const FLAG_EVIOCGRAB: u8 = 0x01;

/// Battery unknown marker.
pub const BATTERY_UNKNOWN: u8 = 255;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct StatePacket {
    pub seq: u16,
    pub timestamp_ms: u32,
    pub buttons: u16,
    pub left_trigger: u8,
    pub right_trigger: u8,
    pub lx: i16,
    pub ly: i16,
    pub rx: i16,
    pub ry: i16,
    pub battery: u8,
    pub flags: u8,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProtocolError {
    BadLength(usize),
    BadMagic,
    UnsupportedVersion(u8),
    UnknownType(u8),
    ReservedNotZero,
    BadCrc { expected: u16, actual: u16 },
}

impl fmt::Display for ProtocolError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ProtocolError::BadLength(n) => write!(f, "bad datagram length {n} (expected {PACKET_SIZE})"),
            ProtocolError::BadMagic => write!(f, "bad magic"),
            ProtocolError::UnsupportedVersion(v) => write!(f, "unsupported protocol version {v}"),
            ProtocolError::UnknownType(t) => write!(f, "unknown message type {t}"),
            ProtocolError::ReservedNotZero => write!(f, "reserved bytes are not zero"),
            ProtocolError::BadCrc { expected, actual } => {
                write!(f, "crc mismatch: expected {expected:#06x}, got {actual:#06x}")
            }
        }
    }
}

impl std::error::Error for ProtocolError {}

/// CRC16/CCITT-FALSE: poly 0x1021, init 0xFFFF, no reflection, no final xor.
pub fn crc16_ccitt(data: &[u8]) -> u16 {
    let mut crc: u16 = 0xFFFF;
    for &byte in data {
        crc ^= (byte as u16) << 8;
        for _ in 0..8 {
            if crc & 0x8000 != 0 {
                crc = (crc << 1) ^ 0x1021;
            } else {
                crc <<= 1;
            }
        }
    }
    crc
}

impl StatePacket {
    /// Serialize the packet into its fixed 32-byte wire representation.
    pub fn encode(&self) -> [u8; PACKET_SIZE] {
        let mut b = [0u8; PACKET_SIZE];
        b[0..4].copy_from_slice(&MAGIC);
        b[4] = VERSION;
        b[5] = MSG_STATE;
        b[6..8].copy_from_slice(&self.seq.to_le_bytes());
        b[8..12].copy_from_slice(&self.timestamp_ms.to_le_bytes());
        b[12..14].copy_from_slice(&self.buttons.to_le_bytes());
        b[14] = self.left_trigger;
        b[15] = self.right_trigger;
        b[16..18].copy_from_slice(&self.lx.to_le_bytes());
        b[18..20].copy_from_slice(&self.ly.to_le_bytes());
        b[20..22].copy_from_slice(&self.rx.to_le_bytes());
        b[22..24].copy_from_slice(&self.ry.to_le_bytes());
        b[24] = self.battery;
        b[25] = self.flags;
        // 26..28 reserved zero, 30..32 reserved zero
        let crc = crc16_ccitt(&b[..CRC_COVERED]);
        b[28..30].copy_from_slice(&crc.to_le_bytes());
        b
    }

    /// Parse and validate a datagram. Rejects wrong length, magic, version,
    /// type, non-zero reserved bytes and bad CRC.
    pub fn decode(buf: &[u8]) -> Result<Self, ProtocolError> {
        if buf.len() != PACKET_SIZE {
            return Err(ProtocolError::BadLength(buf.len()));
        }
        if buf[0..4] != MAGIC {
            return Err(ProtocolError::BadMagic);
        }
        if buf[4] != VERSION {
            return Err(ProtocolError::UnsupportedVersion(buf[4]));
        }
        if buf[5] != MSG_STATE {
            return Err(ProtocolError::UnknownType(buf[5]));
        }
        let actual_crc = u16::from_le_bytes([buf[28], buf[29]]);
        let expected_crc = crc16_ccitt(&buf[..CRC_COVERED]);
        if actual_crc != expected_crc {
            return Err(ProtocolError::BadCrc {
                expected: expected_crc,
                actual: actual_crc,
            });
        }
        if buf[26] != 0 || buf[27] != 0 || buf[30] != 0 || buf[31] != 0 {
            return Err(ProtocolError::ReservedNotZero);
        }
        Ok(Self {
            seq: u16::from_le_bytes([buf[6], buf[7]]),
            timestamp_ms: u32::from_le_bytes([buf[8], buf[9], buf[10], buf[11]]),
            buttons: u16::from_le_bytes([buf[12], buf[13]]),
            left_trigger: buf[14],
            right_trigger: buf[15],
            lx: i16::from_le_bytes([buf[16], buf[17]]),
            ly: i16::from_le_bytes([buf[18], buf[19]]),
            rx: i16::from_le_bytes([buf[20], buf[21]]),
            ry: i16::from_le_bytes([buf[22], buf[23]]),
            battery: buf[24],
            flags: buf[25],
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> StatePacket {
        StatePacket {
            seq: 0x1234,
            timestamp_ms: 0xDEAD_BEEF,
            buttons: 0x9001,
            left_trigger: 255,
            right_trigger: 0,
            lx: 32767,
            ly: -32768,
            rx: 1234,
            ry: -1234,
            battery: 87,
            flags: FLAG_EVIOCGRAB,
        }
    }

    #[test]
    fn crc_known_vector() {
        // CRC-16/CCITT-FALSE check value for "123456789" is 0x29B1
        assert_eq!(crc16_ccitt(b"123456789"), 0x29B1);
    }

    #[test]
    fn roundtrip() {
        let p = sample();
        let bytes = p.encode();
        assert_eq!(bytes.len(), PACKET_SIZE);
        assert_eq!(&bytes[0..4], b"R36P");
        assert_eq!(StatePacket::decode(&bytes).unwrap(), p);
    }

    #[test]
    fn roundtrip_default() {
        let p = StatePacket::default();
        assert_eq!(StatePacket::decode(&p.encode()).unwrap(), p);
    }

    #[test]
    fn reject_bad_magic() {
        let mut b = sample().encode();
        b[0] = b'X';
        assert_eq!(StatePacket::decode(&b), Err(ProtocolError::BadMagic));
    }

    #[test]
    fn reject_bad_length() {
        let b = sample().encode();
        assert_eq!(StatePacket::decode(&b[..31]), Err(ProtocolError::BadLength(31)));
        let mut long = b.to_vec();
        long.push(0);
        assert_eq!(StatePacket::decode(&long), Err(ProtocolError::BadLength(33)));
    }

    #[test]
    fn reject_bad_version_type() {
        let mut b = sample().encode();
        b[4] = 2;
        // Recompute CRC so the version check is reached.
        let crc = crc16_ccitt(&b[..CRC_COVERED]);
        b[28..30].copy_from_slice(&crc.to_le_bytes());
        assert_eq!(StatePacket::decode(&b), Err(ProtocolError::UnsupportedVersion(2)));

        let mut b = sample().encode();
        b[5] = 9;
        let crc = crc16_ccitt(&b[..CRC_COVERED]);
        b[28..30].copy_from_slice(&crc.to_le_bytes());
        assert_eq!(StatePacket::decode(&b), Err(ProtocolError::UnknownType(9)));
    }

    #[test]
    fn reject_corrupt_payload() {
        let mut b = sample().encode();
        b[12] ^= 0x01; // flip a button bit without updating CRC
        assert!(matches!(StatePacket::decode(&b), Err(ProtocolError::BadCrc { .. })));
    }

    #[test]
    fn reject_reserved_nonzero() {
        let mut b = sample().encode();
        b[31] = 1;
        let crc = crc16_ccitt(&b[..CRC_COVERED]);
        b[28..30].copy_from_slice(&crc.to_le_bytes());
        assert_eq!(StatePacket::decode(&b), Err(ProtocolError::ReservedNotZero));
    }
}
