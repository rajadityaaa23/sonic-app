pub mod backdrop;
pub mod config;
pub mod lyrics;
pub mod media;
#[cfg(windows)]
pub mod overlay;
pub mod updater;

/// Runs deterministic unit self-checks for CI and release verification (`sonic.exe --self-check`).
pub fn run_self_check() -> Result<(), String> {
    // 1. Verify LRC parsing & word interpolation.
    let sample = "[00:01.00]Hello world\n[00:03.50]From Sonic\n";
    let parsed = lyrics::parse_lrc(sample);
    if parsed.len() < 4 {
        return Err(format!("expected >= 4 interpolated words, got {}", parsed.len()));
    }
    if parsed[0].text != "Hello" {
        return Err(format!("unexpected first word: {}", parsed[0].text));
    }

    // 2. Verify bounded LRU cache never exceeds capacity.
    let mut cache = lyrics::LyricsCache::new(3);
    for i in 0..8 {
        cache.insert(format!("track-{i}"), parsed.clone());
    }
    if cache.len() > 3 {
        return Err(format!("lyrics cache exceeded cap: {}", cache.len()));
    }
    if cache.get("track-0").is_some() {
        return Err("oldest track should have been evicted from LRU cache".into());
    }
    if cache.get("track-7").is_none() {
        return Err("newest track missing from LRU cache".into());
    }

    // 3. Verify backdrop downscaling & blur bounds memory strictly.
    let mut src = vec![0u8; 600 * 300 * 4];
    for y in 0..300 {
        for x in 0..600 {
            let idx = (y * 600 + x) * 4;
            src[idx] = if x < 300 { 255 } else { 0 };
            src[idx + 1] = 40;
            src[idx + 2] = if x < 300 { 0 } else { 255 };
            src[idx + 3] = 255;
        }
    }
    let out = backdrop::make_blurred_backdrop(&src, 600, 300, backdrop::MAX_DIMENSION, 4)
        .ok_or_else(|| "backdrop generation returned None".to_string())?;
    if out.width != 256 || out.height != 128 {
        return Err(format!("unexpected backdrop size: {}x{}", out.width, out.height));
    }
    let mid = out.pixel(128, 64);
    if mid[0] < 30 || mid[2] < 30 {
        return Err(format!("expected blur diffusion across midpoint, got {:?}", mid));
    }
    let corner = out.pixel(0, 0);
    if corner[3] != 255 {
        return Err(format!("expected opaque clamped corner alpha 255, got {}", corner[3]));
    }

    // 4. Verify RGBA -> premultiplied BGRA swizzle for Direct2D / UpdateLayeredWindow.
    let bgra = out.to_premultiplied_bgra();
    if bgra.len() != out.byte_len() {
        return Err(format!("BGRA byte length mismatch: {} vs {}", bgra.len(), out.byte_len()));
    }
    let px = out.pixel(0, 0);
    if bgra[0] != px[2] || bgra[1] != px[1] || bgra[2] != px[0] || bgra[3] != px[3] {
        return Err(format!("BGRA swizzle mismatch: rgba={px:?} bgra={:?}", &bgra[0..4]));
    }

    // 5. Verify multi-timestamp LRC, [offset], JSON parsing, URL encoding, and negative cache.
    let multi = "[offset:+500]\n[00:02.00][00:08.00]Chorus\n";
    let lines = lyrics::parse_lrc_lines(multi);
    if lines.len() != 2 || (lines[0].start_secs - 1.5).abs() > 1e-6 {
        return Err(format!("multi-timestamp/offset LRC parse failed: {lines:?}"));
    }
    if lyrics::url_encode("a b") != "a%20b" {
        return Err("url_encode failed".into());
    }
    let rec = lyrics::parse_lrclib_get_response(r#"{"syncedLyrics":"[00:01.00]Hi","instrumental":false}"#)
        .ok_or_else(|| "LRCLIB JSON parse failed".to_string())?;
    if rec.synced_lyrics.as_deref() != Some("[00:01.00]Hi") {
        return Err(format!("unexpected LRCLIB syncedLyrics: {:?}", rec.synced_lyrics));
    }
    cache.insert_negative("missing-track".into());
    if !matches!(cache.get_lines("missing-track"), lyrics::CacheLookup::Negative) {
        return Err("negative cache entry did not return CacheLookup::Negative".into());
    }

    Ok(())
}
