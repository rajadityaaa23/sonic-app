/// Maximum longest-edge pixel size kept in RAM for the blurred album-cover backdrop.
/// 256×256 RGBA uses only 256 KB per cover, versus 4–16+ MB for full-resolution album art.
pub const MAX_DIMENSION: usize = 256;

/// Pre-blurred RGBA8 image buffer ready for Direct2D upload.
#[derive(Debug, Clone)]
pub struct BackdropBuffer {
    pub width: usize,
    pub height: usize,
    pub rgba: Vec<u8>,
}

impl BackdropBuffer {
    pub fn byte_len(&self) -> usize {
        self.rgba.len()
    }

    pub fn pixel(&self, x: usize, y: usize) -> [u8; 4] {
        let idx = (y * self.width + x) * 4;
        [
            self.rgba[idx],
            self.rgba[idx + 1],
            self.rgba[idx + 2],
            self.rgba[idx + 3],
        ]
    }

    /// Converts straight RGBA8 pixels to premultiplied BGRA8 for Direct2D `ID2D1DCRenderTarget`
    /// (`DXGI_FORMAT_B8G8R8A8_UNORM`, `D2D1_ALPHA_MODE_PREMULTIPLIED`) + `UpdateLayeredWindow`.
    pub fn to_premultiplied_bgra(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.rgba.len());
        for px in self.rgba.chunks_exact(4) {
            let r = px[0] as u16;
            let g = px[1] as u16;
            let b = px[2] as u16;
            let a = px[3] as u16;
            // Fast rounded multiply by alpha / 255.
            let pr = ((r * a + 127) / 255) as u8;
            let pg = ((g * a + 127) / 255) as u8;
            let pb = ((b * a + 127) / 255) as u8;
            out.push(pb);
            out.push(pg);
            out.push(pr);
            out.push(px[3]);
        }
        out
    }

    /// Reconstructs a straight RGBA8 `BackdropBuffer` from premultiplied BGRA8 bytes.
    pub fn from_premultiplied_bgra(width: usize, height: usize, bgra: &[u8]) -> Option<Self> {
        let expected = width.checked_mul(height)?.checked_mul(4)?;
        if width == 0 || height == 0 || bgra.len() < expected {
            return None;
        }
        let mut rgba = Vec::with_capacity(expected);
        for px in bgra[..expected].chunks_exact(4) {
            let b = px[0];
            let g = px[1];
            let r = px[2];
            let a = px[3];
            if a == 255 {
                rgba.push(r);
                rgba.push(g);
                rgba.push(b);
                rgba.push(255);
            } else if a == 0 {
                rgba.extend_from_slice(&[0, 0, 0, 0]);
            } else {
                let a16 = a as u16;
                let ur = (((r as u16) * 255 + a16 / 2) / a16).min(255) as u8;
                let ug = (((g as u16) * 255 + a16 / 2) / a16).min(255) as u8;
                let ub = (((b as u16) * 255 + a16 / 2) / a16).min(255) as u8;
                rgba.push(ur);
                rgba.push(ug);
                rgba.push(ub);
                rgba.push(a);
            }
        }
        Some(Self {
            width,
            height,
            rgba,
        })
    }
}

/// Downscales an RGBA8 image to at most `max_dim` without blur for crisp liquid-lens sampling.
pub fn make_sharp_backdrop(
    src_rgba: &[u8],
    src_w: usize,
    src_h: usize,
    max_dim: usize,
) -> Option<BackdropBuffer> {
    make_blurred_backdrop(src_rgba, src_w, src_h, max_dim, 0)
}

/// Downscales an RGBA8 image to at most `max_dim` on its longest side and applies a fast,
/// edge-clamped separable box-blur approximation (3 passes ≈ Gaussian blur).
///
/// The caller can drop the original full-resolution bytes immediately after this returns.
pub fn make_blurred_backdrop(
    src_rgba: &[u8],
    src_w: usize,
    src_h: usize,
    max_dim: usize,
    radius: usize,
) -> Option<BackdropBuffer> {
    if src_w == 0 || src_h == 0 || max_dim == 0 {
        return None;
    }
    let expected = src_w.checked_mul(src_h)?.checked_mul(4)?;
    if src_rgba.len() < expected {
        return None;
    }

    let longest = src_w.max(src_h);
    let scale = (max_dim as f64 / longest as f64).min(1.0);
    let dst_w = ((src_w as f64 * scale).round() as usize).max(1);
    let dst_h = ((src_h as f64 * scale).round() as usize).max(1);

    let mut current = downscale_bilinear(src_rgba, src_w, src_h, dst_w, dst_h);
    if radius > 0 {
        let mut scratch = vec![0u8; dst_w * dst_h * 4];
        for _ in 0..3 {
            blur_horizontal_clamped(&current, &mut scratch, dst_w, dst_h, radius);
            blur_vertical_clamped(&scratch, &mut current, dst_w, dst_h, radius);
        }
    }

    Some(BackdropBuffer {
        width: dst_w,
        height: dst_h,
        rgba: current,
    })
}

fn downscale_bilinear(src: &[u8], sw: usize, sh: usize, dw: usize, dh: usize) -> Vec<u8> {
    let mut dst = vec![0u8; dw * dh * 4];
    for dy in 0..dh {
        let fy = if dh > 1 {
            (dy as f64) * ((sh - 1) as f64) / ((dh - 1) as f64)
        } else {
            0.0
        };
        let y0 = fy.floor() as usize;
        let y1 = (y0 + 1).min(sh - 1);
        let wy = fy - y0 as f64;
        for dx in 0..dw {
            let fx = if dw > 1 {
                (dx as f64) * ((sw - 1) as f64) / ((dw - 1) as f64)
            } else {
                0.0
            };
            let x0 = fx.floor() as usize;
            let x1 = (x0 + 1).min(sw - 1);
            let wx = fx - x0 as f64;
            let di = (dy * dw + dx) * 4;
            for c in 0..4 {
                let p00 = src[(y0 * sw + x0) * 4 + c] as f64;
                let p10 = src[(y0 * sw + x1) * 4 + c] as f64;
                let p01 = src[(y1 * sw + x0) * 4 + c] as f64;
                let p11 = src[(y1 * sw + x1) * 4 + c] as f64;
                let top = p00 + (p10 - p00) * wx;
                let bot = p01 + (p11 - p01) * wx;
                dst[di + c] = (top + (bot - top) * wy).round().clamp(0.0, 255.0) as u8;
            }
        }
    }
    dst
}

fn blur_horizontal_clamped(src: &[u8], dst: &mut [u8], w: usize, h: usize, radius: usize) {
    let kernel = (radius * 2 + 1) as u32;
    for y in 0..h {
        let row = y * w;
        for x in 0..w {
            let mut sums = [0u32; 4];
            for k in 0..=radius * 2 {
                let sx = (x + k).saturating_sub(radius).min(w - 1);
                let si = (row + sx) * 4;
                sums[0] += src[si] as u32;
                sums[1] += src[si + 1] as u32;
                sums[2] += src[si + 2] as u32;
                sums[3] += src[si + 3] as u32;
            }
            let di = (row + x) * 4;
            dst[di] = (sums[0] / kernel) as u8;
            dst[di + 1] = (sums[1] / kernel) as u8;
            dst[di + 2] = (sums[2] / kernel) as u8;
            dst[di + 3] = (sums[3] / kernel) as u8;
        }
    }
}

fn blur_vertical_clamped(src: &[u8], dst: &mut [u8], w: usize, h: usize, radius: usize) {
    let kernel = (radius * 2 + 1) as u32;
    for x in 0..w {
        for y in 0..h {
            let mut sums = [0u32; 4];
            for k in 0..=radius * 2 {
                let sy = (y + k).saturating_sub(radius).min(h - 1);
                let si = (sy * w + x) * 4;
                sums[0] += src[si] as u32;
                sums[1] += src[si + 1] as u32;
                sums[2] += src[si + 2] as u32;
                sums[3] += src[si + 3] as u32;
            }
            let di = (y * w + x) * 4;
            dst[di] = (sums[0] / kernel) as u8;
            dst[di + 1] = (sums[1] / kernel) as u8;
            dst[di + 2] = (sums[2] / kernel) as u8;
            dst[di + 3] = (sums[3] / kernel) as u8;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn downscales_preserving_aspect_and_does_not_upscale() {
        let wide = vec![120u8; 600 * 300 * 4];
        let out = make_blurred_backdrop(&wide, 600, 300, MAX_DIMENSION, 0).unwrap();
        assert_eq!((out.width, out.height), (256, 128));
        assert_eq!(out.byte_len(), 256 * 128 * 4);

        let small = vec![120u8; 64 * 64 * 4];
        let out_small = make_blurred_backdrop(&small, 64, 64, MAX_DIMENSION, 0).unwrap();
        assert_eq!((out_small.width, out_small.height), (64, 64));
    }

    #[test]
    fn blur_diffuses_boundary_and_clamps_edges() {
        let mut img = vec![0u8; 64 * 64 * 4];
        for y in 0..64 {
            for x in 0..64 {
                let i = (y * 64 + x) * 4;
                img[i] = if x < 32 { 255 } else { 0 };
                img[i + 2] = if x < 32 { 0 } else { 255 };
                img[i + 3] = 255;
            }
        }
        let blurred = make_blurred_backdrop(&img, 64, 64, 64, 4).unwrap();
        let mid = blurred.pixel(32, 32);
        assert!(mid[0] > 40 && mid[2] > 40, "expected blended midpoint, got {:?}", mid);
        assert_eq!(blurred.pixel(0, 0)[3], 255);
    }

    #[test]
    fn converts_rgba_to_premultiplied_bgra() {
        let buf = BackdropBuffer {
            width: 2,
            height: 1,
            rgba: vec![
                200, 100, 50, 128, // semi-transparent
                255, 0, 128, 255, // opaque
            ],
        };
        let bgra = buf.to_premultiplied_bgra();
        assert_eq!(bgra.len(), 8);
        // Pixel 0: B=50*128/255≈25, G=100*128/255≈50, R=200*128/255≈100, A=128
        assert_eq!(&bgra[0..4], &[25, 50, 100, 128]);
        // Pixel 1: swizzled R<->B, opaque unchanged
        assert_eq!(&bgra[4..8], &[128, 0, 255, 255]);
    }
}
