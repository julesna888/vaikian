//! Icone disegnate a mano: Windows non mostra testo nella barra, i numeri vanno dentro l'immagine.
use crate::model::{Badge, Level};

/// Lato in pixel: al 100% di Windows viene dimezzato, per questo le misure dei numeri sono pari.
pub const SIZE: usize = 32;

const BACKGROUND: [u8; 4] = [0x15, 0x11, 0x2A, 0xFF];
const WHITE: [u8; 4] = [0xFF, 0xFF, 0xFF, 0xFF];

fn color(level: Level) -> [u8; 4] {
    match level {
        Level::Warning => [0xF5, 0xB1, 0x4C, 0xFF],
        Level::Danger => [0xFF, 0x6B, 0x7D, 0xFF],
        Level::Calm | Level::Unknown => [0xA2, 0x7B, 0xFA, 0xFF],
    }
}

/// Cifre 3×5, riga per riga; il punto è largo una colonna sola.
fn glyph(c: char) -> (usize, &'static str) {
    let bits = match c {
        '0' => "111101101101111",
        '1' => "010110010010111",
        '2' => "111001111100111",
        '3' => "111001111001111",
        '4' => "101101111001001",
        '5' => "111100111001111",
        '6' => "111100111101111",
        '7' => "111001001001001",
        '8' => "111101111101111",
        '9' => "111101111001111",
        _ => return (1, "00001"),
    };
    (3, bits)
}

fn fill(pixels: &mut [u8], width: usize, x: usize, y: usize, w: usize, h: usize, rgba: [u8; 4]) {
    for row in y..(y + h).min(pixels.len() / 4 / width) {
        for column in x..(x + w).min(width) {
            pixels[(row * width + column) * 4..][..4].copy_from_slice(&rgba);
        }
    }
}

/// Un quadrato blu notte con il numero e un filo del colore di stato: in basso le 5 ore, in alto la settimana.
pub fn draw(badge: &Badge) -> Vec<u8> {
    let mut pixels = vec![0; SIZE * SIZE * 4];
    fill(&mut pixels, SIZE, 0, 0, SIZE, SIZE, BACKGROUND);
    for (x, y) in [(0, 0), (SIZE - 2, 0), (0, SIZE - 2), (SIZE - 2, SIZE - 2)] {
        fill(&mut pixels, SIZE, x, y, 2, 2, [0; 4]);
    }
    let glyphs: Vec<_> = badge.text.chars().map(glyph).collect();
    let gap = if glyphs.len() > 2 { 2 } else { 4 };
    let width = |scale: usize| glyphs.iter().map(|g| g.0 * scale).sum::<usize>() + gap * glyphs.len().saturating_sub(1);
    let scale = [4, 3].into_iter().find(|&s| width(s) <= SIZE).unwrap_or(2);
    let mut x = SIZE.saturating_sub(width(scale)) / 2;
    // lo spazio libero è quello non occupato dal filo colorato
    let top = if badge.week { 6 } else { 0 } + (26 - 5 * scale) / 2;
    for (columns, bits) in glyphs {
        for (i, bit) in bits.chars().enumerate() {
            if bit == '1' {
                fill(&mut pixels, SIZE, x + i % columns * scale, top + i / columns * scale, scale, scale, WHITE);
            }
        }
        x += columns * scale + gap;
    }
    fill(&mut pixels, SIZE, 2, if badge.week { 0 } else { SIZE - 5 }, SIZE - 4, 5, color(badge.level));
    pixels
}

/// Un pallino del colore di stato nell'angolo del logo, quando l'icona non porta numeri.
pub fn dot(pixels: &mut [u8], width: usize, level: Level) {
    if !matches!(level, Level::Warning | Level::Danger) || width == 0 {
        return;
    }
    let radius = width as i64 / 5;
    let center = width as i64 - radius - 1;
    for y in 0..(pixels.len() / 4 / width) as i64 {
        for x in 0..width as i64 {
            if (x - center).pow(2) + (y - center).pow(2) <= radius * radius {
                fill(pixels, width, x as usize, y as usize, 1, 1, color(level));
            }
        }
    }
}

/// Lato in pixel del segno nella barra del Mac (18 punti, doppia densità).
pub const MARK: usize = 36;

/// Il segno della barra del Mac: la V senza riquadro e la stella del colore di stato (porting di `markImage`).
pub fn mark(level: Level, dark_bar: bool) -> Vec<u8> {
    let point = |x: f32, y: f32| ((x - 90.0) * 0.078, (y - 95.0) * 0.078 + 1.0);
    let v = [point(112.0, 163.0), point(172.0, 268.0), point(238.0, 196.0)];
    let star = point(262.0, 143.0);
    let ink = if dark_bar { [0xFF; 3] } else { [0x1D; 3] };
    let near = |p: (f32, f32), a: (f32, f32), b: (f32, f32)| {
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let t = (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / (dx * dx + dy * dy)).clamp(0.0, 1.0);
        (p.0 - a.0 - t * dx).hypot(p.1 - a.1 - t * dy) <= 1.7
    };
    let mut pixels = vec![0; MARK * MARK * 4];
    for (i, pixel) in pixels.chunks_mut(4).enumerate() {
        // 4×4 campioni per pixel, per i bordi morbidi
        let (mut inside, mut starred) = (0u32, 0u32);
        for s in 0..16 {
            let p = (((i % MARK) as f32 + (s % 4) as f32 / 4.0 + 0.125) / 2.0, ((i / MARK) as f32 + (s / 4) as f32 / 4.0 + 0.125) / 2.0);
            if (p.0 - star.0).abs().cbrt() + (p.1 - star.1).abs().cbrt() <= 4f32.cbrt() {
                starred += 1;
            } else if near(p, v[0], v[1]) || near(p, v[1], v[2]) {
                inside += 1;
            }
        }
        let rgb = if starred > inside { [color(level)[0], color(level)[1], color(level)[2]] } else { ink };
        pixel.copy_from_slice(&[rgb[0], rgb[1], rgb[2], ((inside + starred) * 255 / 16) as u8]);
    }
    pixels
}

#[cfg(test)]
mod tests {
    use super::*;

    fn badge(text: &str, week: bool) -> Badge {
        Badge { text: text.into(), level: Level::Danger, week, label: String::new() }
    }

    fn white(pixels: &[u8]) -> Vec<(usize, usize)> {
        pixels.chunks(4).enumerate().filter(|(_, p)| *p == WHITE).map(|(i, _)| (i % SIZE, i / SIZE)).collect()
    }

    #[test]
    fn numbers_fit_and_bar_tells_which_limit() {
        for text in ["0", "42", "100", "1.3", "12.3"] {
            for week in [false, true] {
                let pixels = draw(&badge(text, week));
                assert_eq!(pixels.len(), SIZE * SIZE * 4);
                let lit = white(&pixels);
                // tutte le cifre intere: tanti pixel quanti ne prevede il disegno
                let scale = (lit.iter().map(|p| p.1).max().unwrap() - lit.iter().map(|p| p.1).min().unwrap() + 1) / 5;
                let expected: usize = text.chars().map(|c| glyph(c).1.matches('1').count() * scale * scale).sum();
                assert_eq!(lit.len(), expected, "{text} {week}");
                let at = |y: usize| &pixels[(y * SIZE + SIZE / 2) * 4..][..4];
                assert_eq!(at(if week { 0 } else { SIZE - 1 }), color(Level::Danger));
                assert_ne!(at(if week { SIZE - 1 } else { 0 }), color(Level::Danger));
            }
        }
    }

    #[test]
    fn dot_only_when_there_is_something_to_say() {
        let mut calm = vec![0; 32 * 32 * 4];
        dot(&mut calm, 32, Level::Calm);
        assert!(calm.iter().all(|&b| b == 0));
        dot(&mut calm, 32, Level::Warning);
        assert!(calm.iter().any(|&b| b != 0));
    }

    #[test]
    fn mac_mark_has_no_square_and_a_colored_star() {
        let light = mark(Level::Danger, false);
        assert_eq!(light.len(), MARK * MARK * 4);
        assert_eq!(light[3], 0); // angolo trasparente: niente riquadro
        assert!(light.chunks(4).any(|p| p == color(Level::Danger)));
        assert!(light.chunks(4).any(|p| p == [0x1D, 0x1D, 0x1D, 0xFF]));
        assert!(mark(Level::Calm, true).chunks(4).any(|p| p == [0xFF; 4]));
    }
}
