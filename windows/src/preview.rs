use std::fs::File;
use std::io::{BufWriter, Write};
use std::path::Path;

use crate::backdrop::{make_blurred_backdrop, make_sharp_backdrop, BackdropBuffer};
use crate::lyric_flow;
use crate::lyrics::{LyricLine, TimedWord};
use crate::particles::{self, ParticleField};
use crate::water::{WaterBackdropPair, WaterSurface};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PreviewMode {
    NowPlaying,
    Ambient,
}

impl PreviewMode {
    pub fn parse(s: &str) -> Option<Self> {
        match s.trim().to_ascii_lowercase().as_str() {
            "nowplaying" | "now-playing" | "card" => Some(Self::NowPlaying),
            "ambient" | "fullscreen" => Some(Self::Ambient),
            _ => None,
        }
    }
}

/// Canonical sample lyrics matching the reference `Diagnostics.sceneLyrics` word pacing
/// (slow opening 0.05..0.98s ~1.8 WPS -> sustained fast burst 1.00..2.40s ~6.2 WPS).
pub fn sample_preview_lyrics() -> Vec<LyricLine> {
    let script: &[(&str, f64, f64, usize)] = &[
        ("faraq", 0.05, 0.50, 0),
        ("Samjha", 0.55, 0.98, 0),
        ("to", 1.00, 1.18, 1),
        ("saras", 1.18, 1.33, 1),
        ("Varna", 1.33, 1.48, 1),
        ("Pitai", 1.48, 1.63, 1),
        ("ke", 1.63, 1.76, 1),
        ("baad", 1.76, 1.91, 2),
        ("hum", 1.91, 2.05, 2),
        ("ready", 2.05, 2.22, 2),
        ("rakhe", 2.22, 2.40, 2),
        ("baraf", 2.40, 2.82, 2),
        ("Tera", 2.82, 3.05, 3),
        ("jalta", 3.05, 3.22, 3),
        ("ni", 3.22, 3.36, 3),
        ("bulb", 3.36, 3.72, 3),
    ];

    let mut lines: Vec<LyricLine> = Vec::with_capacity(4);
    for line_idx in 0..=3 {
        let words: Vec<TimedWord> = script
            .iter()
            .filter(|&&(_, _, _, li)| li == line_idx)
            .map(|&(text, start, end, _)| TimedWord {
                text: text.to_string(),
                start_secs: start,
                duration_secs: (end - start).max(0.05),
            })
            .collect();
        if let (Some(first), Some(last)) = (words.first(), words.last()) {
            let text = words
                .iter()
                .map(|w| w.text.as_str())
                .collect::<Vec<_>>()
                .join(" ");
            lines.push(LyricLine {
                start_secs: first.start_secs,
                end_secs: last.start_secs + last.duration_secs,
                text,
                words,
            });
        }
    }
    lines
}

/// Generates a deterministic vibrant emerald-green & golden-yellow illustrated album cover (`256x256`)
/// with bold brushstrokes and high-contrast typography motifs so water-lens clarity is unmistakable.
pub fn synthetic_album_pair() -> WaterBackdropPair {
    let w = 256usize;
    let h = 256usize;
    let mut rgba = vec![0u8; w * h * 4];

    for y in 0..h {
        let v = y as f64 / h as f64;
        for x in 0..w {
            let u = x as f64 / w as f64;
            let idx = (y * w + x) * 4;

            // Emerald green base -> warm gold radial spotlight center
            let dx = u - 0.50;
            let dy = v - 0.44;
            let dist = (dx * dx + dy * dy).sqrt();
            let glow = (1.0 - dist * 1.65).clamp(0.0, 1.0).powf(1.4);

            let mut r = 22.0 + 205.0 * glow + 18.0 * (u * 8.0 + v * 5.0).sin();
            let mut g = 105.0 + 115.0 * glow + 22.0 * (v * 9.0).cos();
            let mut b = 42.0 + 28.0 * (1.0 - glow) + 12.0 * (u * 6.0).sin();

            // Smooth anti-aliased yellow brush strokes & organic details (for clear liquid-lens reveal)
            let d1 = ((u - 0.56) * 2.1 + (v - 0.42) * 0.4).abs();
            let s1 = if v > 0.18 && v < 0.72 {
                (1.0 - ((d1 - 0.032) / 0.016).max(0.0)).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let d2 = ((v - 0.72) + 0.04 * (u * 16.0).sin()).abs();
            let s2 = if u > 0.24 && u < 0.76 {
                (1.0 - ((d2 - 0.018) / 0.012).max(0.0)).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let d_ring = (((u - 0.28).powi(2) + (v - 0.62).powi(2)).sqrt() - 0.16).abs();
            let s3 = (1.0 - ((d_ring - 0.014) / 0.012).max(0.0)).clamp(0.0, 1.0);
            let brush = s1.max(s2).max(s3);
            if brush > 0.0 {
                r = r + (246.0 - r) * brush;
                g = g + (222.0 - g) * brush;
                b = b + (88.0 - b) * brush;
            }

            // Soft dark silhouette figure on left
            let fig_dx = (u - 0.22) * 1.5;
            let fig_dy = v - 0.52;
            let fig_d = (fig_dx * fig_dx + fig_dy * fig_dy).sqrt();
            let fig_m = (1.0 - ((fig_d - 0.13) / 0.04).max(0.0)).clamp(0.0, 1.0);
            if fig_m > 0.0 {
                r *= 1.0 - 0.55 * fig_m;
                g *= 1.0 - 0.45 * fig_m;
                b *= 1.0 - 0.52 * fig_m;
            }

            rgba[idx] = r.round().clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = g.round().clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = b.round().clamp(0.0, 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }

    let sharp = make_sharp_backdrop(&rgba, w, h, 256).expect("sharp backdrop");
    let blurred = make_blurred_backdrop(&rgba, w, h, 256, 10).expect("blurred backdrop");
    WaterBackdropPair::new(sharp, blurred)
}

/// Renders a deterministic `1280x720` RGBA8 diagnostic frame for either `NowPlaying` or `Ambient` mode
/// using the shared `WaterSurface`, `ParticleField`, and `lyric_flow` engines.
pub fn render_preview_rgba(mode: PreviewMode, seconds: f64) -> (usize, usize, Vec<u8>) {
    let width = 1280usize;
    let height = 720usize;
    let mut canvas = vec![0u8; width * height * 4];

    // Dark atmospheric desktop backdrop for NowPlaying, pure obsidian for Ambient
    for y in 0..height {
        let v = y as f32 / height as f32;
        for x in 0..width {
            let u = x as f32 / width as f32;
            let i = (y * width + x) * 4;
            if mode == PreviewMode::NowPlaying {
                let glow = (1.0 - ((u - 0.5).powi(2) + (v - 0.72).powi(2)).sqrt() * 1.4).max(0.0);
                canvas[i] = (14.0 + 18.0 * glow) as u8;
                canvas[i + 1] = (18.0 + 30.0 * glow) as u8;
                canvas[i + 2] = (24.0 + 20.0 * glow) as u8;
                canvas[i + 3] = 255;
            } else {
                canvas[i] = 12;
                canvas[i + 1] = 14;
                canvas[i + 2] = 22;
                canvas[i + 3] = 255;
            }
        }
    }

    let pair = synthetic_album_pair();
    let lines = sample_preview_lyrics();
    let pos = seconds.max(0.0);
    let cadence = particles::cadence_profile(&lines, pos);
    let phase = particles::integrated_phase_time(&lines, pos);
    let field = ParticleField::with_phase(phase);

    match mode {
        PreviewMode::Ambient => {
            // 1. Fullscreen water-type album backdrop (render at 512x288 & bilinearly upscale like Direct2D)
            let water_w = 512usize;
            let water_h = 288usize;
            let water_rgba =
                WaterSurface::render_frame_rgba(&pair, water_w, water_h, pos, 0.0, 0.92, false);
            blit_bilinear_rgba(
                &water_rgba,
                water_w,
                water_h,
                &mut canvas,
                width,
                height,
                0,
                0,
                width,
                height,
                0.92,
            );

            // 2. Subtle vertical fog scrim
            apply_fog_scrim(&mut canvas, width, height, 0, 0, width, height, 0.0);

            // 3. Lyric-speed-synced radial particle streaks
            let streaks = field.particles(width as f64, height as f64, 0.38, &cadence);
            for s in streaks {
                draw_aa_line(
                    &mut canvas,
                    width,
                    height,
                    s.tail_x,
                    s.tail_y,
                    s.head_x,
                    s.head_y,
                    s.stroke_width * 0.85,
                    [255, 232, 168],
                    s.alpha * 0.78,
                );
                draw_aa_disc(
                    &mut canvas,
                    width,
                    height,
                    s.head_x,
                    s.head_y,
                    s.tip_radius * 1.15,
                    [255, 250, 224],
                    s.alpha,
                );
            }

            // 4. Smooth flowing Z-depth lyrics + radial exit ghost streaks
            let flow = lyric_flow::compute_flow_words(&lines, pos, width as f64, height as f64, true);
            render_flow_words_rgba(&mut canvas, width, height, &flow, true);
        }
        PreviewMode::NowPlaying => {
            // Centered-bottom Windows desktop overlay card (860x220, rounded 24px corners)
            let card_w = 860usize;
            let card_h = 220usize;
            let card_x = (width - card_w) / 2;
            let card_y = height - card_h - 44;

            let water_w = 512usize;
            let water_h = ((water_w as f32) * (card_h as f32 / card_w as f32)).round() as usize;
            let card_radius = 24.0f32 * (water_w as f32 / card_w as f32);
            let water_rgba = WaterSurface::render_frame_rgba(
                &pair,
                water_w,
                water_h,
                pos,
                card_radius,
                0.88,
                false,
            );
            blit_bilinear_rgba(
                &water_rgba,
                water_w,
                water_h,
                &mut canvas,
                width,
                height,
                card_x,
                card_y,
                card_w,
                card_h,
                1.0,
            );

            apply_fog_scrim(
                &mut canvas,
                width,
                height,
                card_x,
                card_y,
                card_w,
                card_h,
                24.0,
            );

            // Card-local canvas for particles and lyrics clipped cleanly to card rounded bounds
            let mut card_buf = vec![0u8; card_w * card_h * 4];
            let streaks = field.particles(card_w as f64, card_h as f64, 0.42, &cadence);
            for s in streaks {
                draw_aa_line(
                    &mut card_buf,
                    card_w,
                    card_h,
                    s.tail_x,
                    s.tail_y,
                    s.head_x,
                    s.head_y,
                    s.stroke_width * 0.85,
                    [255, 232, 168],
                    s.alpha * 0.78,
                );
                draw_aa_disc(
                    &mut card_buf,
                    card_w,
                    card_h,
                    s.head_x,
                    s.head_y,
                    s.tip_radius * 1.1,
                    [255, 250, 224],
                    s.alpha,
                );
            }

            // Track eyebrow
            draw_word_rgba(
                &mut card_buf,
                card_w,
                card_h,
                "CYRUS  •  SONIC NOW PLAYING",
                card_w as f64 * 0.5,
                22.0,
                11.0,
                [215, 224, 240],
                0.60,
            );

            let flow = lyric_flow::compute_flow_words(&lines, pos, card_w as f64, card_h as f64, false);
            render_flow_words_rgba(&mut card_buf, card_w, card_h, &flow, false);

            composite_rounded_overlay(
                &card_buf,
                card_w,
                card_h,
                &mut canvas,
                width,
                height,
                card_x,
                card_y,
                24.0,
            );
            draw_rounded_border(&mut canvas, width, height, card_x, card_y, card_w, card_h, 24.0);
        }
    }

    (width, height, canvas)
}

/// Writes an RGBA8 buffer to a valid uncompressed-DEFLATE PNG file with zero external crates.
pub fn write_rgba_png(
    path: impl AsRef<Path>,
    width: usize,
    height: usize,
    rgba: &[u8],
) -> Result<(), String> {
    let expected = width
        .checked_mul(height)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "PNG dimensions overflow".to_string())?;
    if width == 0 || height == 0 || rgba.len() < expected {
        return Err("invalid RGBA buffer size for PNG".into());
    }

    let file = File::create(path.as_ref()).map_err(|e| format!("failed to create PNG: {e}"))?;
    let mut w = BufWriter::new(file);

    w.write_all(&[137, 80, 78, 71, 13, 10, 26, 10])
        .map_err(|e| format!("PNG write error: {e}"))?;

    // IHDR
    let mut ihdr = Vec::with_capacity(13);
    ihdr.extend_from_slice(&(width as u32).to_be_bytes());
    ihdr.extend_from_slice(&(height as u32).to_be_bytes());
    ihdr.push(8); // bit depth
    ihdr.push(6); // RGBA
    ihdr.push(0); // compression
    ihdr.push(0); // filter
    ihdr.push(0); // interlace
    write_png_chunk(&mut w, b"IHDR", &ihdr)?;

    // Build raw filtered scanlines (filter type 0 = None)
    let row_bytes = width * 4 + 1;
    let mut raw = Vec::with_capacity(row_bytes * height);
    for y in 0..height {
        raw.push(0);
        let row = &rgba[y * width * 4..(y + 1) * width * 4];
        raw.extend_from_slice(row);
    }

    // Wrap raw scanlines in valid zlib + uncompressed DEFLATE stored blocks
    let mut zlib = Vec::with_capacity(raw.len() + (raw.len() / 65535 + 2) * 5 + 6);
    zlib.push(0x78); // CMF: DEFLATE, 32K window
    zlib.push(0x01); // FLG: fastest / FCHECK valid ((0x78 << 8 | 0x01) % 31 == 0)

    let mut offset = 0usize;
    while offset < raw.len() {
        let remain = raw.len() - offset;
        let chunk_len = remain.min(65535);
        let is_final = offset + chunk_len == raw.len();
        zlib.push(if is_final { 1 } else { 0 });
        let len_u16 = chunk_len as u16;
        let nlen_u16 = !len_u16;
        zlib.extend_from_slice(&len_u16.to_le_bytes());
        zlib.extend_from_slice(&nlen_u16.to_le_bytes());
        zlib.extend_from_slice(&raw[offset..offset + chunk_len]);
        offset += chunk_len;
    }

    let adler = adler32(&raw);
    zlib.extend_from_slice(&adler.to_be_bytes());
    write_png_chunk(&mut w, b"IDAT", &zlib)?;
    write_png_chunk(&mut w, b"IEND", &[])?;

    w.flush().map_err(|e| format!("PNG flush error: {e}"))?;
    Ok(())
}

fn write_png_chunk<W: Write>(w: &mut W, tag: &[u8; 4], data: &[u8]) -> Result<(), String> {
    let len = data.len() as u32;
    w.write_all(&len.to_be_bytes())
        .map_err(|e| format!("PNG write error: {e}"))?;
    w.write_all(tag)
        .map_err(|e| format!("PNG write error: {e}"))?;
    w.write_all(data)
        .map_err(|e| format!("PNG write error: {e}"))?;
    let crc = crc32_png(tag, data);
    w.write_all(&crc.to_be_bytes())
        .map_err(|e| format!("PNG write error: {e}"))?;
    Ok(())
}

fn adler32(data: &[u8]) -> u32 {
    const MOD: u32 = 65521;
    let mut s1 = 1u32;
    let mut s2 = 0u32;
    for &b in data {
        s1 = (s1 + b as u32) % MOD;
        s2 = (s2 + s1) % MOD;
    }
    (s2 << 16) | s1
}

fn crc32_png(tag: &[u8; 4], data: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &b in tag.iter().chain(data.iter()) {
        crc ^= b as u32;
        for _ in 0..8 {
            let mask = (crc & 1).wrapping_neg();
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    !crc
}

#[allow(clippy::too_many_arguments)]
fn blit_bilinear_rgba(
    src: &[u8],
    sw: usize,
    sh: usize,
    dst: &mut [u8],
    dw: usize,
    dh: usize,
    dst_x: usize,
    dst_y: usize,
    out_w: usize,
    out_h: usize,
    opacity: f32,
) {
    let buf = BackdropBuffer {
        width: sw,
        height: sh,
        rgba: src.to_vec(),
    };
    for y in 0..out_h {
        let dy = dst_y + y;
        if dy >= dh {
            break;
        }
        let fy = (y as f32 + 0.5) * (sh as f32 / out_h.max(1) as f32) - 0.5;
        let y0 = (fy.floor().max(0.0) as usize).min(sh - 1);
        let y1 = (y0 + 1).min(sh - 1);
        let wy = (fy - y0 as f32).clamp(0.0, 1.0);

        for x in 0..out_w {
            let dx = dst_x + x;
            if dx >= dw {
                break;
            }
            let fx = (x as f32 + 0.5) * (sw as f32 / out_w.max(1) as f32) - 0.5;
            let x0 = (fx.floor().max(0.0) as usize).min(sw - 1);
            let x1 = (x0 + 1).min(sw - 1);
            let wx = (fx - x0 as f32).clamp(0.0, 1.0);

            let p00 = buf.pixel(x0, y0);
            let p10 = buf.pixel(x1, y0);
            let p01 = buf.pixel(x0, y1);
            let p11 = buf.pixel(x1, y1);

            let mut rgba = [0f32; 4];
            for c in 0..4 {
                let top = p00[c] as f32 + (p10[c] as f32 - p00[c] as f32) * wx;
                let bot = p01[c] as f32 + (p11[c] as f32 - p01[c] as f32) * wx;
                rgba[c] = top + (bot - top) * wy;
            }

            let a = (rgba[3] / 255.0) * opacity;
            if a <= 0.002 {
                continue;
            }
            let di = (dy * dw + dx) * 4;
            for c in 0..3 {
                let bg = dst[di + c] as f32;
                dst[di + c] = (bg * (1.0 - a) + rgba[c] * a).round().clamp(0.0, 255.0) as u8;
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn apply_fog_scrim(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    rx: usize,
    ry: usize,
    rw: usize,
    rh: usize,
    radius: f32,
) {
    let half_w = rw as f32 * 0.5;
    let half_h = rh as f32 * 0.5;
    for y in 0..rh {
        let cy = ry + y;
        if cy >= ch {
            break;
        }
        let v = y as f32 / rh.max(1) as f32;
        let scrim = if v < 0.5 {
            0.34 - (v / 0.5) * 0.14
        } else {
            0.20 + ((v - 0.5) / 0.5) * 0.22
        };
        let py = y as f32 + 0.5;
        let dy_sdf = (py - half_h).abs() - (half_h - radius);

        for x in 0..rw {
            let cx = rx + x;
            if cx >= cw {
                break;
            }
            let mask = if radius > 0.0 {
                let px = x as f32 + 0.5;
                let dx_sdf = (px - half_w).abs() - (half_w - radius);
                let ox = dx_sdf.max(0.0);
                let oy = dy_sdf.max(0.0);
                let inside = dx_sdf.max(dy_sdf).min(0.0);
                let sdf = (ox * ox + oy * oy).sqrt() + inside - radius;
                (0.5 - sdf).clamp(0.0, 1.0)
            } else {
                1.0
            };
            if mask <= 0.001 {
                continue;
            }
            let a = scrim * mask;
            let i = (cy * cw + cx) * 4;
            canvas[i] = ((canvas[i] as f32) * (1.0 - a) + 12.0 * a).round() as u8;
            canvas[i + 1] = ((canvas[i + 1] as f32) * (1.0 - a) + 14.0 * a).round() as u8;
            canvas[i + 2] = ((canvas[i + 2] as f32) * (1.0 - a) + 24.0 * a).round() as u8;
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn composite_rounded_overlay(
    src: &[u8],
    sw: usize,
    sh: usize,
    dst: &mut [u8],
    dw: usize,
    dh: usize,
    rx: usize,
    ry: usize,
    radius: f32,
) {
    let half_w = sw as f32 * 0.5;
    let half_h = sh as f32 * 0.5;
    for y in 0..sh {
        let cy = ry + y;
        if cy >= dh {
            break;
        }
        let py = y as f32 + 0.5;
        let dy_sdf = (py - half_h).abs() - (half_h - radius);
        for x in 0..sw {
            let cx = rx + x;
            if cx >= dw {
                break;
            }
            let si = (y * sw + x) * 4;
            let sa = src[si + 3] as f32 / 255.0;
            if sa <= 0.002 {
                continue;
            }
            let px = x as f32 + 0.5;
            let dx_sdf = (px - half_w).abs() - (half_w - radius);
            let ox = dx_sdf.max(0.0);
            let oy = dy_sdf.max(0.0);
            let inside = dx_sdf.max(dy_sdf).min(0.0);
            let sdf = (ox * ox + oy * oy).sqrt() + inside - radius;
            let mask = (0.5 - sdf).clamp(0.0, 1.0);
            let a = sa * mask;
            if a <= 0.002 {
                continue;
            }
            let di = (cy * dw + cx) * 4;
            for c in 0..3 {
                let bg = dst[di + c] as f32;
                let fg = src[si + c] as f32;
                dst[di + c] = (bg * (1.0 - a) + fg * a).round().clamp(0.0, 255.0) as u8;
            }
        }
    }
}

fn draw_rounded_border(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    rx: usize,
    ry: usize,
    rw: usize,
    rh: usize,
    radius: f32,
) {
    let half_w = rw as f32 * 0.5;
    let half_h = rh as f32 * 0.5;
    for y in 0..rh {
        let cy = ry + y;
        if cy >= ch {
            break;
        }
        let py = y as f32 + 0.5;
        let dy_sdf = (py - half_h).abs() - (half_h - radius);
        for x in 0..rw {
            let cx = rx + x;
            if cx >= cw {
                break;
            }
            let px = x as f32 + 0.5;
            let dx_sdf = (px - half_w).abs() - (half_w - radius);
            let ox = dx_sdf.max(0.0);
            let oy = dy_sdf.max(0.0);
            let inside = dx_sdf.max(dy_sdf).min(0.0);
            let sdf = (ox * ox + oy * oy).sqrt() + inside - radius;
            let ring = (1.0 - (sdf + 0.6).abs() / 1.2).clamp(0.0, 1.0);
            if ring <= 0.01 {
                continue;
            }
            let a = ring * 0.24;
            let i = (cy * cw + cx) * 4;
            for c in 0..3 {
                let bg = canvas[i + c] as f32;
                canvas[i + c] = (bg * (1.0 - a) + 255.0 * a).round().clamp(0.0, 255.0) as u8;
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn blend_pixel(buf: &mut [u8], w: usize, h: usize, x: isize, y: isize, rgb: [u8; 3], alpha: f64) {
    if x < 0 || y < 0 || x >= w as isize || y >= h as isize || alpha <= 0.002 {
        return;
    }
    let idx = ((y as usize) * w + (x as usize)) * 4;
    let dst_a = buf[idx + 3] as f64 / 255.0;
    let a = alpha.clamp(0.0, 1.0);
    if dst_a <= 0.001 && buf[idx] == 0 && buf[idx + 1] == 0 && buf[idx + 2] == 0 {
        // Transparent offscreen buffer (NowPlaying card layer)
        buf[idx] = rgb[0];
        buf[idx + 1] = rgb[1];
        buf[idx + 2] = rgb[2];
        buf[idx + 3] = (a * 255.0).round().clamp(0.0, 255.0) as u8;
    } else {
        for c in 0..3 {
            let bg = buf[idx + c] as f64;
            buf[idx + c] = (bg * (1.0 - a) + (rgb[c] as f64) * a)
                .round()
                .clamp(0.0, 255.0) as u8;
        }
        buf[idx + 3] = ((dst_a + a * (1.0 - dst_a)) * 255.0)
            .round()
            .clamp(0.0, 255.0) as u8;
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_aa_line(
    buf: &mut [u8],
    w: usize,
    h: usize,
    x0: f64,
    y0: f64,
    x1: f64,
    y1: f64,
    radius: f64,
    rgb: [u8; 3],
    alpha: f64,
) {
    let min_x = (x0.min(x1) - radius - 2.0).floor().max(0.0) as isize;
    let max_x = (x0.max(x1) + radius + 2.0).ceil().min((w - 1) as f64) as isize;
    let min_y = (y0.min(y1) - radius - 2.0).floor().max(0.0) as isize;
    let max_y = (y0.max(y1) + radius + 2.0).ceil().min((h - 1) as f64) as isize;

    let dx = x1 - x0;
    let dy = y1 - y0;
    let len_sq = dx * dx + dy * dy;

    for y in min_y..=max_y {
        for x in min_x..=max_x {
            let px = x as f64 + 0.5;
            let py = y as f64 + 0.5;
            let t = if len_sq > 1e-6 {
                (((px - x0) * dx + (py - y0) * dy) / len_sq).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let proj_x = x0 + t * dx;
            let proj_y = y0 + t * dy;
            let dist = (px - proj_x).hypot(py - proj_y);
            let cov = (1.0 - (dist - radius + 0.5).max(0.0)).clamp(0.0, 1.0);
            if cov > 0.01 {
                // Fade from tail (t=0) to bright head (t=1)
                let tail_fade = 0.20 + 0.80 * t;
                blend_pixel(buf, w, h, x, y, rgb, alpha * cov * tail_fade);
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_aa_disc(
    buf: &mut [u8],
    w: usize,
    h: usize,
    cx: f64,
    cy: f64,
    radius: f64,
    rgb: [u8; 3],
    alpha: f64,
) {
    let min_x = (cx - radius - 2.0).floor().max(0.0) as isize;
    let max_x = (cx + radius + 2.0).ceil().min((w - 1) as f64) as isize;
    let min_y = (cy - radius - 2.0).floor().max(0.0) as isize;
    let max_y = (cy + radius + 2.0).ceil().min((h - 1) as f64) as isize;

    for y in min_y..=max_y {
        for x in min_x..=max_x {
            let dist = (x as f64 + 0.5 - cx).hypot(y as f64 + 0.5 - cy);
            let cov = (1.0 - (dist - radius + 0.5).max(0.0)).clamp(0.0, 1.0);
            if cov > 0.01 {
                blend_pixel(buf, w, h, x, y, rgb, alpha * cov);
            }
        }
    }
}

fn render_flow_words_rgba(
    buf: &mut [u8],
    w: usize,
    h: usize,
    flow: &[lyric_flow::FlowWord],
    fullscreen: bool,
) {
    let vanish_x = w as f64 * 0.50;
    let vanish_y = h as f64 * if fullscreen { 0.36 } else { 0.40 };

    for fw in flow {
        let size = (fw.font_size * fw.scale).max(6.0);
        // Outgoing radial zoom-motion blur ghost trail
        if fw.radial_streak_strength > 0.02 {
            let dir_x = fw.center_x - vanish_x;
            let dir_y = fw.center_y - vanish_y;
            let streak = fw.radial_streak_strength;
            for step_i in 1..=6 {
                let frac = step_i as f64 / 6.0;
                let gx = fw.center_x + dir_x * (0.28 * frac * streak);
                let gscale = size * (1.0 + 0.14 * frac * streak);
                let mut gy = fw.center_y + dir_y * (0.28 * frac * streak);
                if !fullscreen {
                    let max_gy = (h as f64 - 12.0 - 0.5 * gscale).max(fw.center_y);
                    gy = gy.min(max_gy);
                }
                let ga = fw.opacity * streak * 0.30 * (1.0 - frac * 0.55);
                draw_word_rgba(buf, w, h, &fw.text, gx, gy, gscale, [255, 250, 224], ga);
            }
        }

        // Soft drop shadow
        if fw.depth_offset > -1.05 {
            draw_word_rgba(
                buf,
                w,
                h,
                &fw.text,
                fw.center_x + 2.0,
                fw.center_y + 2.5,
                size,
                [8, 10, 18],
                fw.opacity * 0.52,
            );
        }

        let tint = if fw.is_active {
            [255, 252, 244]
        } else {
            [236, 240, 250]
        };
        draw_word_rgba(
            buf,
            w,
            h,
            &fw.text,
            fw.center_x,
            fw.center_y,
            size,
            tint,
            fw.opacity,
        );
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_word_rgba(
    buf: &mut [u8],
    w: usize,
    h: usize,
    text: &str,
    center_x: f64,
    center_y: f64,
    font_px: f64,
    rgb: [u8; 3],
    alpha: f64,
) {
    if text.is_empty() || alpha <= 0.01 || font_px <= 1.0 {
        return;
    }
    let chars: Vec<char> = text.chars().collect();
    let cell = font_px / 7.0;
    let glyph_w = cell * 5.0;
    let advance = cell * 6.0;
    let total_w = (chars.len() as f64 - 1.0) * advance + glyph_w;
    let start_x = center_x - total_w * 0.5;
    let start_y = center_y - font_px * 0.5;
    let stroke_r = (cell * 0.56).max(0.75);

    // Draw into a local coverage buffer first so overlapping connected strokes don't double-alpha!
    let pad = (stroke_r + 3.0).ceil() as isize;
    let min_x = (start_x.floor() as isize - pad).max(0);
    let max_x = ((start_x + total_w).ceil() as isize + pad).min(w as isize - 1);
    let min_y = (start_y.floor() as isize - pad).max(0);
    let max_y = ((start_y + font_px).ceil() as isize + pad).min(h as isize - 1);
    if min_x > max_x || min_y > max_y {
        return;
    }

    let bw = (max_x - min_x + 1) as usize;
    let bh = (max_y - min_y + 1) as usize;
    let mut cov_buf = vec![0.0f64; bw * bh];

    let bit_at = |rows: &[u8; 7], rx: usize, ry: usize| -> bool {
        (rows[ry] >> (4 - rx)) & 1 == 1
    };

    let mut splat_seg = |x0: f64, y0: f64, x1: f64, y1: f64| {
        let sx0 = ((x0.min(x1) - stroke_r - 1.5).floor() as isize - min_x).max(0) as usize;
        let sx1 = (((x0.max(x1) + stroke_r + 1.5).ceil() as isize - min_x).min(bw as isize - 1)).max(0) as usize;
        let sy0 = ((y0.min(y1) - stroke_r - 1.5).floor() as isize - min_y).max(0) as usize;
        let sy1 = (((y0.max(y1) + stroke_r + 1.5).ceil() as isize - min_y).min(bh as isize - 1)).max(0) as usize;
        let dx = x1 - x0;
        let dy = y1 - y0;
        let len_sq = dx * dx + dy * dy;
        for ly in sy0..=sy1 {
            let py = (min_y + ly as isize) as f64 + 0.5;
            for lx in sx0..=sx1 {
                let px = (min_x + lx as isize) as f64 + 0.5;
                let t = if len_sq > 1e-6 {
                    (((px - x0) * dx + (py - y0) * dy) / len_sq).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                let dist = (px - (x0 + t * dx)).hypot(py - (y0 + t * dy));
                let cov = (1.0 - (dist - stroke_r + 0.5).max(0.0)).clamp(0.0, 1.0);
                let idx = ly * bw + lx;
                if cov > cov_buf[idx] {
                    cov_buf[idx] = cov;
                }
            }
        }
    };

    for (ci, &ch) in chars.iter().enumerate() {
        let gx = start_x + (ci as f64) * advance;
        let rows = glyph_5x7(ch);
        for ry in 0..7 {
            for rx in 0..5 {
                if !bit_at(&rows, rx, ry) {
                    continue;
                }
                let px = gx + (rx as f64 + 0.5) * cell;
                let py = start_y + (ry as f64 + 0.5) * cell;
                let mut connected = false;
                for &(drx, dry) in &[(1isize, 0isize), (0, 1), (1, 1), (-1, 1)] {
                    let nrx = rx as isize + drx;
                    let nry = ry as isize + dry;
                    if (0..5).contains(&nrx)
                        && (0..7).contains(&nry)
                        && bit_at(&rows, nrx as usize, nry as usize)
                    {
                        let nx = gx + (nrx as f64 + 0.5) * cell;
                        let ny = start_y + (nry as f64 + 0.5) * cell;
                        splat_seg(px, py, nx, ny);
                        connected = true;
                    }
                }
                if !connected {
                    splat_seg(px, py, px, py);
                }
            }
        }
    }

    for ly in 0..bh {
        let y = min_y + ly as isize;
        for lx in 0..bw {
            let cov = cov_buf[ly * bw + lx];
            if cov > 0.01 {
                blend_pixel(buf, w, h, min_x + lx as isize, y, rgb, alpha * cov);
            }
        }
    }
}

fn glyph_5x7(ch: char) -> [u8; 7] {
    match ch.to_ascii_uppercase() {
        'A' => [0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        'B' => [0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110],
        'C' => [0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110],
        'D' => [0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110],
        'E' => [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111],
        'F' => [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000],
        'G' => [0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01110],
        'H' => [0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        'I' => [0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        'J' => [0b00111, 0b00010, 0b00010, 0b00010, 0b10010, 0b10010, 0b01100],
        'K' => [0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001],
        'L' => [0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111],
        'M' => [0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001],
        'N' => [0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001],
        'O' => [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        'P' => [0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000],
        'Q' => [0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101],
        'R' => [0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001],
        'S' => [0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110],
        'T' => [0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100],
        'U' => [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        'V' => [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100],
        'W' => [0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b11011, 0b10001],
        'X' => [0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001],
        'Y' => [0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100],
        'Z' => [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111],
        '0' => [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        '1' => [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        '2' => [0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111],
        '3' => [0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110],
        '4' => [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        '5' => [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        '6' => [0b01110, 0b10000, 0b11110, 0b10001, 0b10001, 0b10001, 0b01110],
        '7' => [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        '8' => [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        '9' => [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110],
        '\'' | '’' => [0b00100, 0b00100, 0b01000, 0, 0, 0, 0],
        '-' => [0, 0, 0, 0b11111, 0, 0, 0],
        '•' | '.' => [0, 0, 0, 0, 0, 0b00100, 0b00100],
        '!' => [0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0, 0b00100],
        ' ' => [0; 7],
        _ => [0b01110, 0b10001, 0b00001, 0b00110, 0b00100, 0, 0b00100],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_valid_non_empty_pngs_for_nowplaying_and_ambient() {
        let dir = std::env::temp_dir();
        for (mode, name) in [
            (PreviewMode::NowPlaying, "sonic_test_nowplaying.png"),
            (PreviewMode::Ambient, "sonic_test_ambient.png"),
        ] {
            let (w, h, rgba) = render_preview_rgba(mode, 1.35);
            assert_eq!((w, h), (1280, 720));
            assert_eq!(rgba.len(), w * h * 4);

            let path = dir.join(name);
            write_rgba_png(&path, w, h, &rgba).expect("write PNG");
            let bytes = std::fs::read(&path).expect("read PNG");
            assert!(bytes.starts_with(&[137, 80, 78, 71, 13, 10, 26, 10]));
            assert!(bytes.len() > 50_000, "PNG unexpectedly tiny: {}", bytes.len());
            let _ = std::fs::remove_file(&path);
        }
    }

    #[test]
    fn consecutive_preview_timestamps_visibly_evolve() {
        let (_, _, a) = render_preview_rgba(PreviewMode::Ambient, 0.25);
        let (_, _, b) = render_preview_rgba(PreviewMode::Ambient, 1.45);
        assert_ne!(a, b);
    }

    #[test]
    fn preview_lyrics_ramp_smoothly_without_premature_058s_spike() {
        let lines = sample_preview_lyrics();
        let c_025 = particles::cadence_profile(&lines, 0.25);
        let c_058 = particles::cadence_profile(&lines, 0.58);
        let c_070 = particles::cadence_profile(&lines, 0.70);
        let c_135 = particles::cadence_profile(&lines, 1.35);
        let c_210 = particles::cadence_profile(&lines, 2.10);

        assert!(
            c_070.wps >= c_058.wps,
            "cadence collapsed after 0.58s: wps(0.58)={} wps(0.70)={}",
            c_058.wps,
            c_070.wps
        );
        assert!(
            c_135.speed_multiplier > c_058.speed_multiplier + 0.6
                && c_210.speed_multiplier > c_058.speed_multiplier + 0.6,
            "burst at 1.35s/2.10s should exceed 0.58s opening: 0.25={:.2}, 0.58={:.2}, 0.70={:.2}, 1.35={:.2}, 2.10={:.2}",
            c_025.speed_multiplier,
            c_058.speed_multiplier,
            c_070.speed_multiplier,
            c_135.speed_multiplier,
            c_210.speed_multiplier
        );
    }

    #[test]
    fn preview_flow_keeps_active_word_crisp_and_outgoing_word_visible_with_radial_streak() {
        let lines = sample_preview_lyrics();
        for &(t, active_word, exiting_word) in &[(0.70, "Samjha", "faraq"), (2.10, "ready", "hum")] {
            for fs in [false, true] {
                let (w, h) = if fs { (1280.0, 720.0) } else { (860.0, 220.0) };
                let flow = lyric_flow::compute_flow_words(&lines, t, w, h, fs);
                let active = flow
                    .iter()
                    .find(|fw| fw.text == active_word)
                    .unwrap_or_else(|| panic!("missing active '{active_word}' at t={t} fs={fs}"));
                assert!(
                    active.is_active,
                    "expected '{active_word}' to remain is_active at t={t} fs={fs} (d={})",
                    active.depth_offset
                );
                let exiting = flow
                    .iter()
                    .find(|fw| fw.text == exiting_word)
                    .unwrap_or_else(|| panic!("missing exiting '{exiting_word}' at t={t} fs={fs}"));
                assert!(
                    exiting.opacity >= 0.15 && exiting.radial_streak_strength > 0.5,
                    "expected exiting '{exiting_word}' visible with radial trail at t={t} fs={fs}: op={} streak={}",
                    exiting.opacity,
                    exiting.radial_streak_strength
                );
            }
        }
    }
}
