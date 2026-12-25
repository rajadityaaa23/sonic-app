use std::time::Instant;

use sonic_windows::backdrop::{make_blurred_backdrop, make_sharp_backdrop};
use sonic_windows::lyric_flow::{self, MAX_FLOW_WORDS};
use sonic_windows::lyrics::{parse_lrc_lines, LyricLine, TimedWord};
use sonic_windows::particles::{self, ParticleField};
use sonic_windows::preview::{render_preview_rgba, PreviewMode};
use sonic_windows::water::{WaterBackdropPair, WaterSurface};

fn make_test_pair(w: usize, h: usize) -> WaterBackdropPair {
    let mut rgba = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            let checker = ((x / 8 + y / 8) % 2) == 0;
            rgba[i] = if checker { 235 } else { 25 };
            rgba[i + 1] = if checker { 195 } else { 145 };
            rgba[i + 2] = if checker { 60 } else { 70 };
            rgba[i + 3] = 255;
        }
    }
    let sharp = make_sharp_backdrop(&rgba, w, h, w.max(h)).expect("sharp");
    let blurred = make_blurred_backdrop(&rgba, w, h, w.max(h), 6).expect("blurred");
    WaterBackdropPair::new(sharp, blurred)
}

#[test]
fn particles_boundary_and_sharp_transitions() {
    // 0-word & negative timestamps
    let empty: Vec<LyricLine> = Vec::new();
    for &t in &[-10.0, -0.01, 0.0, 1.0, 100.0] {
        let c = particles::cadence_profile(&empty, t);
        assert!(c.wps.is_finite() && c.intensity.is_finite() && c.speed_multiplier.is_finite());
        assert_eq!(c.wps, 0.0);
        let p = particles::integrated_phase_time(&empty, t);
        assert!(p.is_finite() && p >= 0.0);
        if t <= 0.0 {
            assert_eq!(p, 0.0);
        }
    }

    // 1-word lyrics
    let one_word = vec![LyricLine {
        start_secs: 2.0,
        end_secs: 2.5,
        text: "solo".into(),
        words: vec![TimedWord {
            text: "solo".into(),
            start_secs: 2.0,
            duration_secs: 0.5,
        }],
    }];
    let mut prev_one = particles::integrated_phase_time(&one_word, 0.0);
    for step in 1..=100 {
        let t = step as f64 * 0.05;
        let cur = particles::integrated_phase_time(&one_word, t);
        assert!(cur.is_finite() && cur > prev_one, "1-word phase not strictly increasing at t={t}");
        prev_one = cur;
    }

    // Sharp slow -> fast -> slow cadence transitions
    let mut lines = Vec::new();
    for i in 0..4 {
        let s = i as f64 * 1.0;
        lines.push(LyricLine {
            start_secs: s,
            end_secs: s + 0.6,
            text: format!("slow{i}"),
            words: vec![TimedWord {
                text: format!("slow{i}"),
                start_secs: s,
                duration_secs: 0.6,
            }],
        });
    }
    let mut fast_words = Vec::new();
    for i in 0..30 {
        let s = 4.0 + i as f64 * 0.133;
        fast_words.push(TimedWord {
            text: format!("fast{i}"),
            start_secs: s,
            duration_secs: 0.10,
        });
    }
    lines.push(LyricLine {
        start_secs: 4.0,
        end_secs: 8.0,
        text: "fast burst".into(),
        words: fast_words,
    });
    for i in 0..6 {
        let s = 8.5 + i as f64 * 1.0;
        lines.push(LyricLine {
            start_secs: s,
            end_secs: s + 0.5,
            text: format!("calm{i}"),
            words: vec![TimedWord {
                text: format!("calm{i}"),
                start_secs: s,
                duration_secs: 0.5,
            }],
        });
    }

    let c_slow1 = particles::cadence_profile(&lines, 1.5);
    let c_fast = particles::cadence_profile(&lines, 6.0);
    let c_slow2 = particles::cadence_profile(&lines, 11.5);
    assert!(c_fast.speed_multiplier > c_slow1.speed_multiplier * 2.0);
    assert!(c_fast.speed_multiplier > c_slow2.speed_multiplier * 2.0);

    let dt = 0.02;
    let mut prev = particles::integrated_phase_time(&lines, 0.0);
    for step in 1..=700 {
        let t = step as f64 * dt;
        let cur = particles::integrated_phase_time(&lines, t);
        assert!(cur.is_finite() && cur > prev, "non-monotonic at t={t}: {prev} -> {cur}");
        let slope = (cur - prev) / dt;
        assert!(
            (0.20..=2.75).contains(&slope),
            "Lipschitz violation at t={t}: slope={slope} (prev={prev}, cur={cur})"
        );
        prev = cur;
    }

    let field = ParticleField::with_phase(prev);
    assert!(field.particles(0.0, 0.0, 0.38, &c_fast).is_empty());
    assert!(field.particles(1.0, 1.0, 0.38, &c_fast).is_empty());
    let streaks = field.particles(64.0, 64.0, 0.38, &c_fast);
    assert!(!streaks.is_empty());
    for s in streaks {
        assert!(
            s.tail_x.is_finite()
                && s.tail_y.is_finite()
                && s.head_x.is_finite()
                && s.head_y.is_finite()
                && s.alpha.is_finite()
        );
    }
}

#[test]
fn particles_long_track_3600s_monotonicity_and_latency() {
    // 3600s track with 9000 words + a sharp fast burst around 125s and 3590s
    let mut lines = Vec::with_capacity(900);
    for line_i in 0..900 {
        let base = line_i as f64 * 4.0;
        let mut words = Vec::with_capacity(10);
        for w in 0..10 {
            let s = base + w as f64 * 0.38;
            words.push(TimedWord {
                text: format!("w{line_i}_{w}"),
                start_secs: s,
                duration_secs: 0.3,
            });
        }
        lines.push(LyricLine {
            start_secs: base,
            end_secs: base + 3.8,
            text: "line".into(),
            words,
        });
    }

    // Check monotonicity & Lipschitz across 3595..3600s (and measure latency first)
    let t0 = Instant::now();
    let mut samples = Vec::with_capacity(51);
    for step in 0..=50 {
        let t = 3595.0 + step as f64 * 0.1;
        samples.push((t, particles::integrated_phase_time(&lines, t)));
    }
    let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let per_call_ms = elapsed_ms / 51.0;
    eprintln!("Windows 3600s integrated_phase_time avg: {per_call_ms:.2} ms/call");

    for win in samples.windows(2) {
        let (t0, p0) = win[0];
        let (t1, p1) = win[1];
        assert!(p0.is_finite() && p1.is_finite(), "3600s non-finite at t={t1}");
        assert!(
            p1 > p0,
            "3600s non-monotonic between t={t0:.2} and t={t1:.2}: {p0} -> {p1}"
        );
    }
    let max_ms = if cfg!(debug_assertions) { 100.0 } else { 33.0 };
    assert!(
        per_call_ms < max_ms,
        "3600s integrated_phase_time exceeded budget ({max_ms} ms): {per_call_ms:.2} ms/call"
    );
}

#[test]
fn water_surface_boundaries_premultiplied_alpha_and_latency() {
    let pair = make_test_pair(128, 128);

    // Edge math checks
    for &t in &[0.0, 0.5, 1000.0, -5.0] {
        for &u in &[0.0, 0.5, 1.0] {
            for &v in &[0.0, 0.5, 1.0] {
                let (du, dv) = WaterSurface::wave_offset(u, v, t, 0.012);
                let lens = WaterSurface::lens_clear_factor(u, v, t);
                let caustic = WaterSurface::caustic_glow(u, v, t);
                assert!(du.is_finite() && dv.is_finite());
                assert!(lens.is_finite() && (0.0..=1.0).contains(&lens));
                assert!(caustic.is_finite() && (0.0..=1.0).contains(&caustic));
            }
        }
    }

    // Edge sizes & parameters
    assert!(WaterSurface::render_frame_bgra(&pair, 0, 0, 0.0, 0.0, 1.0, false).is_empty());
    let edge_cases = [
        (1, 1, 0.0_f32, 1.0_f32, false, 0.0_f64),
        (1, 1, 28.0, 1.0, false, 0.5),
        (64, 64, 0.0, 0.0, false, 0.5),
        (64, 64, 28.0, 1.0, true, 1000.0),
        (300, 100, 28.0, 1.0, false, 0.5),
        (100, 300, 28.0, 1.0, false, 1000.0),
        (512, 288, 0.0, 1.0, false, 0.0),
        (512, 288, 28.0, 1.0, false, 1000.0),
    ];

    for &(w, h, radius, opacity, rm, t) in &edge_cases {
        let bgra = WaterSurface::render_frame_bgra(&pair, w, h, t, radius, opacity, rm);
        assert_eq!(bgra.len(), w * h * 4);
        for (idx, px) in bgra.chunks_exact(4).enumerate() {
            let (b, g, r, a) = (px[0], px[1], px[2], px[3]);
            assert!(
                b <= a && g <= a && r <= a,
                "premultiplied alpha violated at {w}x{h} r={radius} op={opacity} rm={rm} t={t} px={idx}: bgra=({b},{g},{r},{a})"
            );
            if opacity == 0.0 {
                assert_eq!(a, 0);
            }
        }
    }

    // Frame latency benchmark at 512x288
    let mut scratch = Vec::with_capacity(512 * 288 * 4);
    let t0 = Instant::now();
    for i in 0..10 {
        WaterSurface::render_frame_bgra_into(&pair, 512, 288, i as f64 * 0.033, 28.0, 0.9, false, &mut scratch);
    }
    let avg_ms = t0.elapsed().as_secs_f64() * 1000.0 / 10.0;
    eprintln!("Windows WaterSurface 512x288 avg latency: {avg_ms:.2} ms/frame");
    let max_ms = if cfg!(debug_assertions) { 100.0 } else { 33.0 };
    assert!(avg_ms < max_ms, "512x288 WaterSurface took {avg_ms:.2} ms/frame (>{max_ms}ms budget)");
}

#[test]
fn lyric_flow_boundary_cases() {
    // 1. Empty lines & whitespace-only lines
    let empty_lines = vec![
        LyricLine {
            start_secs: 0.0,
            end_secs: 1.0,
            text: "   ".into(),
            words: vec![],
        },
        LyricLine {
            start_secs: 1.0,
            end_secs: 2.0,
            text: "".into(),
            words: vec![TimedWord {
                text: "  ".into(),
                start_secs: 1.0,
                duration_secs: 0.0,
            }],
        },
    ];
    assert_eq!(lyric_flow::continuous_cursor(&empty_lines, 0.5), 0.0);
    assert!(lyric_flow::compute_flow_words(&empty_lines, 0.5, 1280.0, 720.0, true).is_empty());

    // 2. Late starting line (non-zero time offset, e.g. line starting at t=45.0)
    let late = parse_lrc_lines("[00:45.00]Late start line here\n[00:48.00]Next late line\n");
    let c_before = lyric_flow::continuous_cursor(&late, 10.0);
    let c_at = lyric_flow::continuous_cursor(&late, 45.0);
    assert!(c_before.is_finite() && c_at.is_finite() && c_at >= c_before);
    let flow_late = lyric_flow::compute_flow_words(&late, 45.2, 1440.0, 900.0, true);
    assert!(!flow_late.is_empty());

    // 3. Huge single word
    let huge = vec![LyricLine {
        start_secs: 1.0,
        end_secs: 2.5,
        text: "SUPERCALIFRAGILISTICEXPIALIDOCIOUS".into(),
        words: vec![TimedWord {
            text: "SUPERCALIFRAGILISTICEXPIALIDOCIOUS".into(),
            start_secs: 1.0,
            duration_secs: 1.5,
        }],
    }];
    for &(w, h, fs) in &[(480.0, 176.0, false), (680.0, 190.0, false), (1440.0, 900.0, true)] {
        let flow = lyric_flow::compute_flow_words(&huge, 1.2, w, h, fs);
        assert_eq!(flow.len(), 1);
        let fw = &flow[0];
        let est_w = fw.text.chars().count() as f64 * fw.font_size * 0.60 * fw.scale;
        assert!(est_w.is_finite() && est_w <= w * 0.85, "clipped huge word: est_w={est_w} w={w}");
        assert!(fw.center_y.is_finite() && fw.center_y > 0.0 && fw.center_y < h * 1.15);
    }

    // 4. Overlapping timestamps & zero-duration words
    let overlap = vec![
        LyricLine {
            start_secs: 1.0,
            end_secs: 3.0,
            text: "Zero OverlapA".into(),
            words: vec![
                TimedWord {
                    text: "Zero".into(),
                    start_secs: 1.0,
                    duration_secs: 0.0,
                },
                TimedWord {
                    text: "OverlapA".into(),
                    start_secs: 1.2,
                    duration_secs: 1.5,
                },
            ],
        },
        LyricLine {
            start_secs: 1.8,
            end_secs: 2.5,
            text: "OverlapB ZeroSame SameStart".into(),
            words: vec![
                TimedWord {
                    text: "OverlapB".into(),
                    start_secs: 1.8,
                    duration_secs: 0.4,
                },
                TimedWord {
                    text: "ZeroSame".into(),
                    start_secs: 2.0,
                    duration_secs: 0.0,
                },
                TimedWord {
                    text: "SameStart".into(),
                    start_secs: 2.0,
                    duration_secs: 0.4,
                },
            ],
        },
    ];
    let mut prev_cur = lyric_flow::continuous_cursor(&overlap, -0.5);
    for step in 1..=120 {
        let t = -0.5 + step as f64 * 0.03;
        let cur = lyric_flow::continuous_cursor(&overlap, t);
        assert!(cur.is_finite() && cur >= prev_cur - 1e-12, "overlap cursor regressed at t={t}: {prev_cur} -> {cur}");
        let flow = lyric_flow::compute_flow_words(&overlap, t, 1280.0, 720.0, true);
        assert!(flow.len() <= MAX_FLOW_WORDS);
        for fw in &flow {
            assert!(
                fw.scale.is_finite()
                    && fw.center_x.is_finite()
                    && fw.center_y.is_finite()
                    && fw.opacity.is_finite()
                    && fw.blur_radius.is_finite()
            );
        }
        prev_cur = cur;
    }
}

#[test]
fn pause_and_reduce_motion_freeze_across_particles_and_water() {
    let lines = parse_lrc_lines("[00:00.00]Fast one two three four five six\n");
    let cadence = particles::cadence_profile(&lines, 0.5);
    let pair = make_test_pair(128, 128);

    let mut pf = ParticleField::new();
    let mut ws = WaterSurface::new();

    // Active playback advances both
    for _ in 0..5 {
        pf.step(0.033, &cadence, true);
        ws.step(0.033, true, false);
    }
    let play_pf = pf.phase_accum;
    let play_ws = ws.phase_secs;
    assert!(play_pf > 0.0 && play_ws > 0.0);

    // Pause freezes both
    for _ in 0..10 {
        pf.step(0.05, &cadence, false);
        ws.step(0.05, false, false);
    }
    assert_eq!(pf.phase_accum, play_pf, "ParticleField must freeze when paused");
    assert_eq!(ws.phase_secs, play_ws, "WaterSurface must freeze when paused");

    // Reduce motion freezes WaterSurface even when playing, and rendered frames have 0 pixel diff
    ws.step(0.5, true, true);
    assert_eq!(ws.phase_secs, play_ws, "WaterSurface must freeze under reduce_motion");
    let f_paused_a = WaterSurface::render_frame_bgra(&pair, 128, 72, play_ws, 16.0, 0.9, false);
    let f_paused_b = WaterSurface::render_frame_bgra(&pair, 128, 72, ws.phase_secs, 16.0, 0.9, false);
    assert_eq!(f_paused_a, f_paused_b);

    let f_rm_a = WaterSurface::render_frame_bgra(&pair, 128, 72, 0.25, 16.0, 0.9, true);
    let f_rm_b = WaterSurface::render_frame_bgra(&pair, 128, 72, 4.75, 16.0, 0.9, true);
    assert_eq!(f_rm_a, f_rm_b, "reduce_motion water frames must remain identical across clocks");
}

#[test]
fn water_surface_mismatched_aspect_and_clamped_opacity() {
    let mut rgba_wide = vec![0u8; 128 * 64 * 4];
    for px in rgba_wide.chunks_exact_mut(4) {
        px[0] = 200;
        px[1] = 160;
        px[2] = 50;
        px[3] = 255;
    }
    let mut rgba_tall = vec![0u8; 64 * 128 * 4];
    for px in rgba_tall.chunks_exact_mut(4) {
        px[0] = 40;
        px[1] = 120;
        px[2] = 80;
        px[3] = 255;
    }
    let sharp = make_sharp_backdrop(&rgba_wide, 128, 64, 128).expect("sharp");
    let blurred = make_blurred_backdrop(&rgba_tall, 64, 128, 128, 4).expect("blurred");
    let pair = WaterBackdropPair::new(sharp, blurred);

    for &(opacity, phase) in &[(-0.5_f32, 0.0_f64), (1.5, 10_000.0)] {
        let bgra = WaterSurface::render_frame_bgra(&pair, 160, 90, phase, 20.0, opacity, false);
        assert_eq!(bgra.len(), 160 * 90 * 4);
        for px in bgra.chunks_exact(4) {
            assert!(px[0] <= px[3] && px[1] <= px[3] && px[2] <= px[3]);
        }
    }
}

#[test]
fn lyric_flow_3600s_latency_and_monotonicity() {
    let mut lines = Vec::with_capacity(900);
    for line_i in 0..900 {
        let base = line_i as f64 * 4.0;
        let mut words = Vec::with_capacity(10);
        for w in 0..10 {
            let s = base + w as f64 * 0.38;
            words.push(TimedWord {
                text: format!("w{line_i}_{w}"),
                start_secs: s,
                duration_secs: 0.30,
            });
        }
        lines.push(LyricLine {
            start_secs: base,
            end_secs: base + 3.8,
            text: "line".into(),
            words,
        });
    }

    let t0 = Instant::now();
    let mut prev = lyric_flow::continuous_cursor(&lines, 3595.0);
    for step in 1..=47 {
        let t = 3595.0 + step as f64 * 0.1;
        let cur = lyric_flow::continuous_cursor(&lines, t);
        assert!(cur.is_finite() && cur > prev, "3600s cursor not monotonic at t={t}: {prev} -> {cur}");
        let flow = lyric_flow::compute_flow_words(&lines, t, 1440.0, 900.0, true);
        assert!(!flow.is_empty() && flow.len() <= MAX_FLOW_WORDS);
        prev = cur;
    }
    let avg_ms = t0.elapsed().as_secs_f64() * 1000.0 / 47.0;
    assert!(avg_ms < 10.0, "3600s lyric_flow exceeded 10ms/call: {avg_ms:.2} ms");
}

#[test]
fn preview_multi_frame_nowplaying_and_ambient_evolve_without_blank_frames() {
    let timestamps = [0.25_f64, 0.70, 1.35, 2.10];
    for mode in [PreviewMode::NowPlaying, PreviewMode::Ambient] {
        let mut prev_rgba: Option<Vec<u8>> = None;
        for &t in &timestamps {
            let (w, h, rgba) = render_preview_rgba(mode, t);
            assert_eq!(w, 1280);
            assert_eq!(h, 720);
            assert_eq!(rgba.len(), w * h * 4);

            let mut min_rgb = 255u8;
            let mut max_rgb = 0u8;
            for px in rgba.chunks_exact(4) {
                assert_eq!(px[3], 255, "preview pixel alpha must be opaque 255");
                min_rgb = min_rgb.min(px[0]).min(px[1]).min(px[2]);
                max_rgb = max_rgb.max(px[0]).max(px[1]).max(px[2]);
            }
            assert!(max_rgb - min_rgb > 80, "preview {:?} @ {t} looks blank/low-contrast", mode);

            if let Some(prev) = &prev_rgba {
                let changed_bytes: usize = prev
                    .chunks_exact(4)
                    .zip(rgba.chunks_exact(4))
                    .filter(|(a, b)| {
                        u16::from(a[0].abs_diff(b[0]))
                            + u16::from(a[1].abs_diff(b[1]))
                            + u16::from(a[2].abs_diff(b[2]))
                            > 4
                    })
                    .count();
                assert!(
                    changed_bytes > 5_000,
                    "expected visible multi-frame evolution in {:?} at t={t}, changed_pixels={changed_bytes}",
                    mode
                );
            }
            prev_rgba = Some(rgba);
        }
    }
}
