pub mod backdrop;
pub mod config;
pub mod lyric_flow;
pub mod lyrics;
pub mod media;
#[cfg(windows)]
pub mod overlay;
pub mod particles;
pub mod preview;
pub mod updater;
pub mod water;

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

    // 6. Verify lyric-speed particle cadence responsiveness & jump-free phase integration.
    let slow_lines = lyrics::parse_lrc_lines("[00:00.00]Slow\n[00:01.40]calm\n[00:02.80]line\n");
    let fast_lines = lyrics::parse_lrc_lines(
        "[00:00.00]Varna Pitai ke baad hum ready\n[00:01.00]rakhe baraf Tera jalta ni bulb\n[00:02.00]Tu file puri corrupt anti virus\n",
    );
    let slow_c = particles::cadence_profile(&slow_lines, 1.2);
    let fast_c = particles::cadence_profile(&fast_lines, 1.2);
    if fast_c.speed_multiplier <= slow_c.speed_multiplier || fast_c.density_ratio <= slow_c.density_ratio {
        return Err(format!(
            "particle cadence failed to scale with lyric speed: slow={slow_c:?} fast={fast_c:?}"
        ));
    }
    let p_a = particles::integrated_phase_time(&fast_lines, 0.8);
    let p_b = particles::integrated_phase_time(&fast_lines, 1.6);
    if p_b <= p_a {
        return Err("integrated_phase_time must be strictly monotonic".into());
    }
    let mut pf = particles::ParticleField::new();
    pf.step(0.05, &fast_c, true);
    let pf_playing = pf.phase_accum;
    pf.step(0.5, &fast_c, false);
    if (pf.phase_accum - pf_playing).abs() > 1e-12 {
        return Err("ParticleField phase must freeze when paused".into());
    }

    // 7. Verify water-type album cover animation while playing vs static when paused / reduce_motion.
    let sharp = backdrop::make_sharp_backdrop(&src, 600, 300, 64)
        .ok_or_else(|| "sharp backdrop generation returned None".to_string())?;
    let blurred = backdrop::make_blurred_backdrop(&src, 600, 300, 64, 4)
        .ok_or_else(|| "blurred backdrop generation returned None".to_string())?;
    let pair = water::WaterBackdropPair::new(sharp, blurred);
    let w1 = water::WaterSurface::render_frame_bgra(&pair, 96, 64, 0.25, 12.0, 0.9, false);
    let w2 = water::WaterSurface::render_frame_bgra(&pair, 96, 64, 1.35, 12.0, 0.9, false);
    if w1 == w2 {
        return Err("WaterSurface frames must animate across playback timestamps".into());
    }
    let wr1 = water::WaterSurface::render_frame_bgra(&pair, 96, 64, 0.25, 12.0, 0.9, true);
    let wr2 = water::WaterSurface::render_frame_bgra(&pair, 96, 64, 1.35, 12.0, 0.9, true);
    if wr1 != wr2 {
        return Err("WaterSurface frames must freeze when reduce_motion is enabled".into());
    }

    // 8. Verify smooth monotonic flowing lyrics cursor & bounded non-overlapping layout.
    let mut prev_cursor = lyric_flow::continuous_cursor(&fast_lines, 0.0);
    for step in 1..=50 {
        let t = step as f64 * 0.05;
        let cur = lyric_flow::continuous_cursor(&fast_lines, t);
        if cur <= prev_cursor {
            return Err(format!("continuous_cursor not strictly monotonic at t={t}: {prev_cursor} -> {cur}"));
        }
        prev_cursor = cur;
    }
    for &(w, h, fs) in &[(680.0, 190.0, false), (1280.0, 720.0, true)] {
        let flow = lyric_flow::compute_flow_words(&fast_lines, 1.15, w, h, fs);
        if flow.is_empty() || flow.len() > lyric_flow::MAX_FLOW_WORDS {
            return Err(format!("unexpected flow_words len {} (fullscreen={fs})", flow.len()));
        }
    }

    // 9. Verify preview renderer produces valid PNGs for both nowplaying and ambient modes.
    let tmp_dir = std::env::temp_dir();
    for (mode, fname) in [
        (preview::PreviewMode::NowPlaying, "sonic_selfcheck_nowplaying.png"),
        (preview::PreviewMode::Ambient, "sonic_selfcheck_ambient.png"),
    ] {
        let (pw, ph, rgba) = preview::render_preview_rgba(mode, 1.25);
        let p = tmp_dir.join(fname);
        preview::write_rgba_png(&p, pw, ph, &rgba)?;
        let data = std::fs::read(&p).map_err(|e| format!("failed to read self-check PNG: {e}"))?;
        let _ = std::fs::remove_file(&p);
        if !data.starts_with(&[137, 80, 78, 71, 13, 10, 26, 10]) || data.len() < 10_000 {
            return Err(format!("invalid preview PNG output for {fname}"));
        }
    }

    Ok(())
}
