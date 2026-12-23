//! Embedded Liberation Sans fonts (SIL OFL) rasterized with fontdue into the
//! software framebuffer. Glyph bitmaps are cached by (weight, size, char).

use std::collections::HashMap;
use std::rc::Rc;

use fontdue::{Font, FontSettings, Metrics};

const REGULAR_TTF: &[u8] = include_bytes!("../assets/LiberationSans-Regular.ttf");
const BOLD_TTF: &[u8] = include_bytes!("../assets/LiberationSans-Bold.ttf");

pub struct Glyph {
    pub metrics: Metrics,
    pub bitmap: Vec<u8>,
}

pub struct Fonts {
    regular: Font,
    bold: Font,
    cache: HashMap<(u8, usize, char), Rc<Glyph>>,
}

#[inline]
pub fn blend_px(px: &mut u32, r: u32, g: u32, b: u32, a: u32) {
    let dst = *px;
    let dr = (dst >> 16) & 0xFF;
    let dg = (dst >> 8) & 0xFF;
    let db = dst & 0xFF;
    let nr = (r * a + dr * (255 - a) + 127) / 255;
    let ng = (g * a + dg * (255 - a) + 127) / 255;
    let nb = (b * a + db * (255 - a) + 127) / 255;
    *px = 0xFF00_0000 | (nr << 16) | (ng << 8) | nb;
}

impl Fonts {
    pub fn new() -> Self {
        let regular = Font::from_bytes(REGULAR_TTF, FontSettings::default())
            .expect("embedded regular font must parse");
        let bold = Font::from_bytes(BOLD_TTF, FontSettings::default())
            .expect("embedded bold font must parse");
        Self {
            regular,
            bold,
            cache: HashMap::new(),
        }
    }

    pub fn glyph(&mut self, bold: bool, size: usize, ch: char) -> Rc<Glyph> {
        let key = (bold as u8, size, ch);
        if let Some(g) = self.cache.get(&key) {
            return g.clone();
        }
        let font = if bold { &self.bold } else { &self.regular };
        let (metrics, bitmap) = font.rasterize(ch, size as f32);
        let g = Rc::new(Glyph { metrics, bitmap });
        self.cache.insert(key, g.clone());
        g
    }

    pub fn text_width(&mut self, bold: bool, size: usize, text: &str) -> i32 {
        let mut w = 0.0f32;
        for ch in text.chars() {
            let g = self.glyph(bold, size, ch);
            w += g.metrics.advance_width;
        }
        w.ceil() as i32
    }

    /// Truncate `text` with an ellipsis so it fits in `max_width` pixels.
    pub fn fit_text(&mut self, bold: bool, size: usize, text: &str, max_width: i32) -> String {
        if self.text_width(bold, size, text) <= max_width {
            return text.to_string();
        }
        let chars: Vec<char> = text.chars().collect();
        let mut n = chars.len();
        while n > 0 {
            let mut candidate: String = chars[..n].iter().collect();
            candidate.push('…');
            if self.text_width(bold, size, &candidate) <= max_width {
                return candidate;
            }
            n -= 1;
        }
        "…".to_string()
    }

    /// Draw text with the given baseline y (pixels from top). Returns advance width.
    #[allow(clippy::too_many_arguments)]
    pub fn draw_text(
        &mut self,
        fb: &mut [u32],
        w: usize,
        h: usize,
        bold: bool,
        size: usize,
        x: i32,
        baseline_y: i32,
        color: u32,
        text: &str,
    ) -> i32 {
        let tr = (color >> 16) & 0xFF;
        let tg = (color >> 8) & 0xFF;
        let tb = color & 0xFF;
        let mut pen = x as f32;
        for ch in text.chars() {
            let g = self.glyph(bold, size, ch);
            let m = g.metrics;
            if ch != ' ' && m.width > 0 && m.height > 0 {
                let gx = pen.round() as i32 + m.xmin;
                let gy_top = baseline_y - (m.ymin + m.height as i32);
                for row in 0..m.height {
                    let py = gy_top + row as i32;
                    if py < 0 || py >= h as i32 {
                        continue;
                    }
                    let row_off = row * m.width;
                    for col in 0..m.width {
                        let cov = g.bitmap[row_off + col] as u32;
                        if cov == 0 {
                            continue;
                        }
                        let px = gx + col as i32;
                        if px < 0 || px >= w as i32 {
                            continue;
                        }
                        blend_px(&mut fb[py as usize * w + px as usize], tr, tg, tb, cov);
                    }
                }
            }
            pen += m.advance_width;
        }
        pen.ceil() as i32 - x
    }

    /// Draw text vertically centered inside a box of height `box_h` whose top is `top`.
    #[allow(clippy::too_many_arguments)]
    pub fn draw_text_mid(
        &mut self,
        fb: &mut [u32],
        w: usize,
        h: usize,
        bold: bool,
        size: usize,
        x: i32,
        top: i32,
        box_h: i32,
        color: u32,
        text: &str,
    ) -> i32 {
        let baseline = top + box_h / 2 + (size as i32 * 36) / 100;
        self.draw_text(fb, w, h, bold, size, x, baseline, color, text)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn draw_text_right(
        &mut self,
        fb: &mut [u32],
        w: usize,
        h: usize,
        bold: bool,
        size: usize,
        right_x: i32,
        baseline_y: i32,
        color: u32,
        text: &str,
    ) -> i32 {
        let tw = self.text_width(bold, size, text);
        self.draw_text(fb, w, h, bold, size, right_x - tw, baseline_y, color, text);
        tw
    }
}
