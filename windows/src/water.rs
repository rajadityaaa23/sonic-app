use crate::backdrop::BackdropBuffer;

/// Bounded sharp + blurred album artwork pair (`<= 256px` each, ~512 KB total RAM).
#[derive(Debug, Clone)]
pub struct WaterBackdropPair {
    pub sharp: BackdropBuffer,
    pub blurred: BackdropBuffer,
}

impl WaterBackdropPair {
    pub fn new(sharp: BackdropBuffer, blurred: BackdropBuffer) -> Self {
        Self { sharp, blurred }
    }

    pub fn from_bgra_slices(
        sharp_w: usize,
        sharp_h: usize,
        sharp_bgra: &[u8],
        blur_w: usize,
        blur_h: usize,
        blur_bgra: &[u8],
    ) -> Option<Self> {
        let sharp = BackdropBuffer::from_premultiplied_bgra(sharp_w, sharp_h, sharp_bgra)?;
        let blurred = BackdropBuffer::from_premultiplied_bgra(blur_w, blur_h, blur_bgra)?;
        Some(Self { sharp, blurred })
    }
}

/// Pure water-surface refraction, liquid-lens, and caustic shader/compositor.
#[derive(Debug, Clone, Default)]
pub struct WaterSurface {
    pub phase_secs: f64,
}

impl WaterSurface {
    pub fn new() -> Self {
        Self { phase_secs: 0.0 }
    }

    pub fn step(&mut self, dt_secs: f64, is_playing: bool, reduce_motion: bool) {
        if !is_playing || reduce_motion || !dt_secs.is_finite() || dt_secs <= 0.0 {
            return;
        }
        self.phase_secs += dt_secs.min(0.25);
    }

    /// Computes multi-harmonic sinusoidal water-wave UV displacement `(du, dv)`.
    #[inline]
    pub fn wave_offset(u: f64, v: f64, phase_secs: f64, amplitude: f64) -> (f64, f64) {
        if amplitude <= 0.0 {
            return (0.0, 0.0);
        }
        let du = amplitude
            * (0.55 * (v * 7.5 + phase_secs * 1.15).sin()
                + 0.30 * (u * 5.2 - phase_secs * 0.85 + 1.1).cos()
                + 0.15 * ((u + v) * 9.0 + phase_secs * 1.65).sin());
        let dv = amplitude
            * (0.55 * (u * 6.8 - phase_secs * 1.05 + 0.6).sin()
                + 0.30 * (v * 5.6 + phase_secs * 0.92).cos()
                + 0.15 * ((u - v) * 8.4 - phase_secs * 1.50).cos());
        (du, dv)
    }

    /// Computes the `[0, 1]` organic clear-focus liquid-lens blend factor across 3 drifting zones.
    #[inline]
    pub fn lens_clear_factor(u: f64, v: f64, phase_secs: f64) -> f64 {
        let l1 = organic_lens(
            u,
            v,
            0.48 + 0.22 * (phase_secs * 0.27).sin(),
            0.58 + 0.18 * (phase_secs * 0.33 + 0.9).cos(),
            0.24,
            phase_secs,
            0.0,
        );
        let l2 = organic_lens(
            u,
            v,
            0.25 + 0.19 * (phase_secs * 0.23 + 2.1).cos(),
            0.30 + 0.19 * (phase_secs * 0.29 + 1.4).sin(),
            0.19,
            phase_secs,
            1.7,
        );
        let l3 = organic_lens(
            u,
            v,
            0.76 + 0.16 * (phase_secs * 0.31 + 4.0).sin(),
            0.72 + 0.16 * (phase_secs * 0.25 + 2.7).cos(),
            0.17,
            phase_secs,
            3.3,
        );
        (1.0 - (1.0 - l1) * (1.0 - l2) * (1.0 - l3)).clamp(0.0, 1.0)
    }

    /// Computes luminous caustic sheen along liquid-lens meniscus rims `[0, 1]`.
    #[inline]
    pub fn caustic_glow(u: f64, v: f64, phase_secs: f64) -> f64 {
        let lens = Self::lens_clear_factor(u, v, phase_secs);
        let rim = (4.0 * lens * (1.0 - lens)).powf(1.65);
        let shimmer = (u * 9.5 - v * 7.2 + phase_secs * 1.45).sin().powi(2);
        (rim * (0.45 + 0.55 * shimmer)).clamp(0.0, 1.0)
    }

    /// Renders a water-animated album cover frame into `out` as premultiplied BGRA8.
    /// `out` is resized to `out_w * out_h * 4` and reused across frames to avoid allocations.
    #[allow(clippy::too_many_arguments)]
    pub fn render_frame_bgra_into(
        pair: &WaterBackdropPair,
        out_w: usize,
        out_h: usize,
        phase_secs: f64,
        corner_radius_px: f32,
        opacity: f32,
        reduce_motion: bool,
        out: &mut Vec<u8>,
    ) {
        if out_w == 0 || out_h == 0 {
            out.clear();
            return;
        }
        let needed = out_w * out_h * 4;
        out.resize(needed, 0);

        let eff_phase = if reduce_motion { 0.0 } else { phase_secs };
        let wave_amp = if reduce_motion { 0.0 } else { 0.012 };
        let opacity = opacity.clamp(0.0, 1.0);

        let (orb_r, orb_g, orb_b) = extract_warm_palette_tint(&pair.blurred);
        let orb_cx = 0.44_f32 + 0.14_f32 * (eff_phase as f32 * 0.21).sin();
        let orb_cy = 0.38_f32 + 0.10_f32 * (eff_phase as f32 * 0.27 + 1.2).cos();

        let (s_crop_x, s_crop_y, s_crop_w, s_crop_h) =
            cover_crop(pair.sharp.width, pair.sharp.height, out_w, out_h);
        let (b_crop_x, b_crop_y, b_crop_w, b_crop_h) =
            cover_crop(pair.blurred.width, pair.blurred.height, out_w, out_h);

        let r = corner_radius_px.clamp(0.0, (out_w.min(out_h) as f32) * 0.5);
        let half_w = out_w as f32 * 0.5;
        let half_h = out_h as f32 * 0.5;
        let inv_w = 1.0 / out_w as f64;
        let inv_h = 1.0 / out_h as f64;

        for y in 0..out_h {
            let py = y as f32 + 0.5;
            let v = (y as f64 + 0.5) * inv_h;
            let dy_sdf = (py - half_h).abs() - (half_h - r);

            for x in 0..out_w {
                let px = x as f32 + 0.5;
                let di = (y * out_w + x) * 4;

                let mask = if r > 0.0 {
                    let dx_sdf = (px - half_w).abs() - (half_w - r);
                    let ox = dx_sdf.max(0.0);
                    let oy = dy_sdf.max(0.0);
                    let inside = dx_sdf.max(dy_sdf).min(0.0);
                    let sdf = (ox * ox + oy * oy).sqrt() + inside - r;
                    (0.5 - sdf).clamp(0.0, 1.0)
                } else {
                    1.0
                };

                let alpha = mask * opacity;
                if alpha <= 0.001 {
                    out[di] = 0;
                    out[di + 1] = 0;
                    out[di + 2] = 0;
                    out[di + 3] = 0;
                    continue;
                }

                let u = (x as f64 + 0.5) * inv_w;
                let lens = if reduce_motion {
                    0.0
                } else {
                    Self::lens_clear_factor(u, v, eff_phase)
                };
                let (du, dv) = Self::wave_offset(u, v, eff_phase, wave_amp * (1.0 + 0.55 * lens));
                let su = (u + du).clamp(0.0, 1.0) as f32;
                let sv = (v + dv).clamp(0.0, 1.0) as f32;

                let blurred_px = sample_bilinear_rgba(
                    &pair.blurred,
                    b_crop_x + su * b_crop_w,
                    b_crop_y + sv * b_crop_h,
                );

                let (mut r_f, mut g_f, mut b_f) = if lens > 0.004 {
                    let sharp_px = sample_bilinear_rgba(
                        &pair.sharp,
                        s_crop_x + su * s_crop_w,
                        s_crop_y + sv * s_crop_h,
                    );
                    let lf = (lens as f32) * 0.88;
                    (
                        blurred_px[0] + (sharp_px[0] - blurred_px[0]) * lf,
                        blurred_px[1] + (sharp_px[1] - blurred_px[1]) * lf,
                        blurred_px[2] + (sharp_px[2] - blurred_px[2]) * lf,
                    )
                } else {
                    (blurred_px[0], blurred_px[1], blurred_px[2])
                };

                // Drifting luminous palette orb (matches reference warm glow behind lyrics).
                let odx = (u as f32 - orb_cx) * 1.15;
                let ody = (v as f32 - orb_cy) * 1.35;
                let orb_falloff = (1.0 - (odx * odx + ody * ody).sqrt() * 1.65).clamp(0.0, 1.0);
                let orb_strength = orb_falloff * orb_falloff * 0.24;
                r_f += (orb_r - r_f) * orb_strength + orb_r * orb_strength * 0.28;
                g_f += (orb_g - g_f) * orb_strength + orb_g * orb_strength * 0.28;
                b_f += (orb_b - b_f) * orb_strength + orb_b * orb_strength * 0.20;

                // Caustic rim shimmer along liquid-lens boundary.
                if !reduce_motion && lens > 0.02 && lens < 0.98 {
                    let rim = (4.0 * lens * (1.0 - lens)).powf(2.1) as f32;
                    let shimmer = ((u * 10.0 - v * 7.2 + eff_phase * 1.45).sin().powi(2)) as f32;
                    let caustic = rim * (0.35 + 0.65 * shimmer) * 18.0;
                    r_f += caustic * 1.0;
                    g_f += caustic * 0.98;
                    b_f += caustic * 0.80;
                }

                let pr = (r_f.clamp(0.0, 255.0) * alpha).round().clamp(0.0, 255.0) as u8;
                let pg = (g_f.clamp(0.0, 255.0) * alpha).round().clamp(0.0, 255.0) as u8;
                let pb = (b_f.clamp(0.0, 255.0) * alpha).round().clamp(0.0, 255.0) as u8;
                let pa = (255.0 * alpha).round().clamp(0.0, 255.0) as u8;

                out[di] = pb;
                out[di + 1] = pg;
                out[di + 2] = pr;
                out[di + 3] = pa;
            }
        }
    }

    /// Convenience allocating wrapper returning premultiplied BGRA8 bytes.
    #[allow(clippy::too_many_arguments)]
    pub fn render_frame_bgra(
        pair: &WaterBackdropPair,
        out_w: usize,
        out_h: usize,
        phase_secs: f64,
        corner_radius_px: f32,
        opacity: f32,
        reduce_motion: bool,
    ) -> Vec<u8> {
        let mut out = Vec::with_capacity(out_w.saturating_mul(out_h).saturating_mul(4));
        Self::render_frame_bgra_into(
            pair,
            out_w,
            out_h,
            phase_secs,
            corner_radius_px,
            opacity,
            reduce_motion,
            &mut out,
        );
        out
    }

    /// Renders a water-animated album cover frame as straight RGBA8 for software previews (`preview.rs`).
    #[allow(clippy::too_many_arguments)]
    pub fn render_frame_rgba(
        pair: &WaterBackdropPair,
        out_w: usize,
        out_h: usize,
        phase_secs: f64,
        corner_radius_px: f32,
        opacity: f32,
        reduce_motion: bool,
    ) -> Vec<u8> {
        let mut buf = Self::render_frame_bgra(
            pair,
            out_w,
            out_h,
            phase_secs,
            corner_radius_px,
            opacity,
            reduce_motion,
        );
        for px in buf.chunks_exact_mut(4) {
            let b = px[0];
            let g = px[1];
            let r = px[2];
            let a = px[3];
            if a == 255 {
                px[0] = r;
                px[1] = g;
                px[2] = b;
            } else if a == 0 {
                px[0] = 0;
                px[1] = 0;
                px[2] = 0;
            } else {
                let a16 = a as u16;
                px[0] = (((r as u16) * 255 + a16 / 2) / a16).min(255) as u8;
                px[1] = (((g as u16) * 255 + a16 / 2) / a16).min(255) as u8;
                px[2] = (((b as u16) * 255 + a16 / 2) / a16).min(255) as u8;
            }
        }
        buf
    }
}

#[inline]
fn organic_lens(
    u: f64,
    v: f64,
    cx: f64,
    cy: f64,
    base_radius: f64,
    phase: f64,
    seed: f64,
) -> f64 {
    let dx = u - cx;
    let dy = (v - cy) * 0.88;
    let dist = (dx * dx + dy * dy).sqrt();
    if dist > base_radius * 1.6 {
        return 0.0;
    }
    let theta = dy.atan2(dx);
    let mod_r = base_radius
        * (1.0
            + 0.19 * (3.0 * theta + phase * 0.72 + seed).sin()
            + 0.13 * (2.0 * theta - phase * 0.54 + seed * 1.7).cos());
    let t = (1.0 - (dist / mod_r.max(0.02))).clamp(0.0, 1.0);
    // Wide smoothstep feathering so liquid-lens windows melt organically into blurred surroundings.
    let edge = (t / 0.72).clamp(0.0, 1.0);
    edge * edge * (3.0 - 2.0 * edge)
}

#[inline]
fn cover_crop(src_w: usize, src_h: usize, dst_w: usize, dst_h: usize) -> (f32, f32, f32, f32) {
    let src_aspect = src_w as f32 / src_h.max(1) as f32;
    let dst_aspect = dst_w as f32 / dst_h.max(1) as f32;
    if src_aspect > dst_aspect {
        let cw = (src_h as f32 * dst_aspect).min(src_w as f32);
        ((src_w as f32 - cw) * 0.5, 0.0, cw, src_h as f32)
    } else {
        let ch = (src_w as f32 / dst_aspect).min(src_h as f32);
        (0.0, (src_h as f32 - ch) * 0.5, src_w as f32, ch)
    }
}

#[inline]
fn sample_bilinear_rgba(buf: &BackdropBuffer, fx: f32, fy: f32) -> [f32; 3] {
    let max_x = buf.width.saturating_sub(1);
    let max_y = buf.height.saturating_sub(1);
    let cx = fx.clamp(0.0, max_x as f32);
    let cy = fy.clamp(0.0, max_y as f32);
    let x0 = cx.floor() as usize;
    let y0 = cy.floor() as usize;
    let x1 = (x0 + 1).min(max_x);
    let y1 = (y0 + 1).min(max_y);
    let wx = cx - x0 as f32;
    let wy = cy - y0 as f32;

    let i00 = (y0 * buf.width + x0) * 4;
    let i10 = (y0 * buf.width + x1) * 4;
    let i01 = (y1 * buf.width + x0) * 4;
    let i11 = (y1 * buf.width + x1) * 4;

    let mut out = [0.0f32; 3];
    for c in 0..3 {
        let p00 = buf.rgba[i00 + c] as f32;
        let p10 = buf.rgba[i10 + c] as f32;
        let p01 = buf.rgba[i01 + c] as f32;
        let p11 = buf.rgba[i11 + c] as f32;
        let top = p00 + (p10 - p00) * wx;
        let bot = p01 + (p11 - p01) * wx;
        out[c] = top + (bot - top) * wy;
    }
    out
}

fn extract_warm_palette_tint(buf: &BackdropBuffer) -> (f32, f32, f32) {
    let step_x = (buf.width / 8).max(1);
    let step_y = (buf.height / 8).max(1);
    let mut sum_r = 0.0f32;
    let mut sum_g = 0.0f32;
    let mut sum_b = 0.0f32;
    let mut count = 0.0f32;
    for y in (0..buf.height).step_by(step_y) {
        for x in (0..buf.width).step_by(step_x) {
            let idx = (y * buf.width + x) * 4;
            let r = buf.rgba[idx] as f32;
            let g = buf.rgba[idx + 1] as f32;
            let b = buf.rgba[idx + 2] as f32;
            let lum = (r + g + b) / 3.0;
            let weight = 0.5 + lum / 255.0;
            sum_r += r * weight;
            sum_g += g * weight;
            sum_b += b * weight;
            count += weight;
        }
    }
    if count <= 0.0 {
        return (210.0, 200.0, 110.0);
    }
    (
        (sum_r / count * 1.15).clamp(40.0, 255.0),
        (sum_g / count * 1.12).clamp(40.0, 255.0),
        (sum_b / count * 0.95).clamp(30.0, 240.0),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::backdrop::{make_blurred_backdrop, make_sharp_backdrop};

    fn sample_pair() -> WaterBackdropPair {
        let w = 96;
        let h = 96;
        let mut rgba = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                let stripe = ((x / 8 + y / 8) % 2) == 0;
                rgba[i] = if stripe { 220 } else { 30 };
                rgba[i + 1] = if stripe { 205 } else { 150 };
                rgba[i + 2] = if stripe { 55 } else { 65 };
                rgba[i + 3] = 255;
            }
        }
        let sharp = make_sharp_backdrop(&rgba, w, h, 96).unwrap();
        let blurred = make_blurred_backdrop(&rgba, w, h, 96, 6).unwrap();
        WaterBackdropPair::new(sharp, blurred)
    }

    #[test]
    fn water_surface_animates_while_playing_and_freezes_when_paused_or_reduced() {
        let pair = sample_pair();
        let (du1, dv1) = WaterSurface::wave_offset(0.4, 0.5, 0.3, 0.012);
        let (du2, dv2) = WaterSurface::wave_offset(0.4, 0.5, 1.4, 0.012);
        assert!((du1 - du2).abs() > 1e-4 || (dv1 - dv2).abs() > 1e-4);

        let f1 = WaterSurface::render_frame_bgra(&pair, 128, 96, 0.2, 0.0, 0.9, false);
        let f2 = WaterSurface::render_frame_bgra(&pair, 128, 96, 1.5, 0.0, 0.9, false);
        assert_eq!(f1.len(), 128 * 96 * 4);
        assert_ne!(f1, f2, "water animation frames must differ across playback time");

        let r1 = WaterSurface::render_frame_bgra(&pair, 128, 96, 0.2, 0.0, 0.9, true);
        let r2 = WaterSurface::render_frame_bgra(&pair, 128, 96, 1.5, 0.0, 0.9, true);
        assert_eq!(r1, r2, "reduce_motion frames must stay frozen");

        let mut ws = WaterSurface::new();
        ws.step(0.5, true, false);
        let p_play = ws.phase_secs;
        assert!(p_play > 0.0);
        ws.step(0.5, false, false);
        assert_eq!(ws.phase_secs, p_play, "phase must freeze when paused");
    }

    #[test]
    fn rounded_corner_sdf_masks_corners_transparently() {
        let pair = sample_pair();
        let f = WaterSurface::render_frame_bgra(&pair, 120, 80, 0.5, 24.0, 1.0, false);
        // Top-left corner (0, 0) should be masked out by rounded corner SDF.
        assert_eq!(f[3], 0);
        // Center pixel should be opaque.
        let center_idx = (40 * 120 + 60) * 4;
        assert_eq!(f[center_idx + 3], 255);
    }
}
