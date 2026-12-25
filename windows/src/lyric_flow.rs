use crate::lyrics::LyricLine;

/// Maximum simultaneous words rendered in the Z-depth stack (1 outgoing + 1 active + up to 2–3 upcoming).
pub const MAX_FLOW_WORDS: usize = 4;

/// A single word positioned in continuous 3D Z-depth space for smooth flowing lyrics.
#[derive(Debug, Clone, PartialEq)]
pub struct FlowWord {
    pub text: String,
    pub word_index: usize,
    /// Continuous Z-depth offset relative to the active cursor (`word_index - cursor`).
    /// `< 0`: exiting forward toward viewer; `~0`: active crisp foreground; `> 0`: upcoming in depth.
    pub depth_offset: f64,
    pub center_x: f64,
    pub center_y: f64,
    /// Unscaled base font size in logical pixels.
    pub font_size: f64,
    /// Perspective scale factor (`> 1.0` on exit, `~1.0` active, `< 1.0` upcoming).
    pub scale: f64,
    pub opacity: f64,
    pub blur_radius: f64,
    /// `[0, 1]` strength of radial zoom-motion exit streaks for outgoing words (`depth_offset < 0`).
    pub radial_streak_strength: f64,
    pub is_active: bool,
}

#[derive(Debug, Clone)]
struct FlatWord<'a> {
    text: &'a str,
    start_secs: f64,
    end_secs: f64,
}

fn flatten_words(lines: &[LyricLine]) -> Vec<FlatWord<'_>> {
    let mut out = Vec::new();
    for line in lines {
        if line.words.is_empty() {
            let trimmed = line.text.trim();
            if !trimmed.is_empty() {
                out.push(FlatWord {
                    text: trimmed,
                    start_secs: line.start_secs,
                    end_secs: line.end_secs.max(line.start_secs + 0.3),
                });
            }
        } else {
            for w in &line.words {
                let trimmed = w.text.trim();
                if !trimmed.is_empty() {
                    out.push(FlatWord {
                        text: trimmed,
                        start_secs: w.start_secs,
                        end_secs: (w.start_secs + w.duration_secs.max(0.12)).max(w.start_secs + 0.12),
                    });
                }
            }
        }
    }
    out
}

/// Computes a strictly monotonic continuous word cursor across all words and line gaps,
/// guaranteeing smooth Z-depth progression with zero snapping at line boundaries.
pub fn continuous_cursor(lines: &[LyricLine], position_secs: f64) -> f64 {
    let words = flatten_words(lines);
    if words.is_empty() || !position_secs.is_finite() {
        return 0.0;
    }

    let first_start = words[0].start_secs;
    if position_secs < first_start {
        // Smooth pre-entry glide from -1.0 -> 0.0 over the final 0.8s before first word.
        let lead = ((position_secs - first_start) / 0.8).clamp(-1.0, 0.0);
        return lead;
    }

    let last_idx = words.len() - 1;
    let idx = words.partition_point(|w| w.start_secs <= position_secs).saturating_sub(1).min(last_idx);
    let cur = &words[idx];

    let next_start = if idx + 1 < words.len() {
        words[idx + 1].start_secs.max(cur.start_secs + 0.06)
    } else {
        cur.end_secs.max(cur.start_secs + 0.35)
    };

    let span = (next_start - cur.start_secs).max(0.06);
    let u = ((position_secs - cur.start_secs) / span).clamp(0.0, 1.0);

    // Strictly monotonic easing: linger crisply on the active word before gliding out (matches AeroplaneFlowModel.easeCurve).
    let ramp_start = if span > 1.8 { 0.38 } else { 0.32 };
    let t = ((u - ramp_start) / (1.0 - ramp_start)).clamp(0.0, 1.0);
    let smooth = t * t * (3.0 - 2.0 * t);
    let eased = if span > 1.8 {
        0.10 * u + 0.90 * smooth
    } else {
        0.12 * u + 0.88 * smooth
    };

    if idx == last_idx && position_secs > next_start {
        let post = ((position_secs - next_start) / 0.65).clamp(0.0, 1.0);
        let post_eased = 0.25 * post + 0.75 * (post * post * (3.0 - 2.0 * post));
        (idx as f64) + 1.0 + 0.38 * post_eased
    } else {
        (idx as f64) + eased
    }
}

/// Computes up to 4 simultaneous Z-depth `FlowWord` entries in back-to-front painter's order.
pub fn compute_flow_words(
    lines: &[LyricLine],
    position_secs: f64,
    width: f64,
    height: f64,
    fullscreen: bool,
) -> Vec<FlowWord> {
    if width <= 1.0 || height <= 1.0 {
        return Vec::new();
    }
    let words = flatten_words(lines);
    if words.is_empty() {
        return Vec::new();
    }

    let cursor = continuous_cursor(lines, position_secs);

    let (base_font, center_y, band_h, lift_ratio) = if fullscreen {
        (
            (height * 0.088).clamp(36.0, 92.0),
            height * 0.49,
            height * 0.42,
            0.25,
        )
    } else {
        // Compact Now-Playing card: ensure room for top meta eyebrow and bottom rounded border clearance.
        (
            (height * 0.165).clamp(20.0, 34.0),
            height * 0.55,
            height * 0.50,
            0.48,
        )
    };

    let center_x = width * 0.50;
    let max_word_width = width * 0.84;

    let mut candidates: Vec<(usize, &str, f64)> = Vec::new();
    for (idx, w) in words.iter().enumerate() {
        let d = (idx as f64) - cursor;
        if (-1.28..=3.05).contains(&d) {
            candidates.push((idx, w.text, d));
        }
    }

    // Keep at most MAX_FLOW_WORDS prioritized by visible words first (d > -0.36),
    // then proximity to active focus (d = 0), preferring upcoming over deep trail.
    if candidates.len() > MAX_FLOW_WORDS {
        candidates.sort_by(|a, b| {
            let a_visible = a.2 > -0.36;
            let b_visible = b.2 > -0.36;
            if a_visible != b_visible {
                return b_visible.cmp(&a_visible);
            }
            let score_a = if a.2 < 0.0 { a.2.abs() * 1.15 } else { a.2 };
            let score_b = if b.2 < 0.0 { b.2.abs() * 1.15 } else { b.2 };
            score_a.total_cmp(&score_b)
        });
        candidates.truncate(MAX_FLOW_WORDS);
    }

    // Painter's order: draw deepest upcoming words first, outgoing foreground word last.
    candidates.sort_by(|a, b| b.2.total_cmp(&a.2));

    let mut out = Vec::with_capacity(candidates.len());
    for (word_index, text, d) in candidates {
        let (mut scale, mut center_y_pos, opacity, blur_radius, radial_streak_strength) = if d >= -0.04 {
            let dp = d.max(0.0);
            let sc = 1.0 / (1.0 + 0.72 * dp);
            let perspective_lift = dp / (1.0 + 0.35 * dp);
            let y = center_y - band_h * lift_ratio * perspective_lift;
            let op = (1.0 - 0.29 * dp).clamp(0.0, 1.0);
            let blur = 1.1 * dp;
            (sc, y, op, blur, 0.0)
        } else {
            // Outgoing words glide gently forward and fade out cleanly with no heavy blur or ghost streaks.
            let exit_t = ((-d) / 1.28).clamp(0.0, 1.0);
            let fade_t = ((-d) / 0.36).clamp(0.0, 1.0);
            let fade = 1.0 - fade_t;
            let sc = if fullscreen {
                1.0 + 0.14 * exit_t.powf(1.1)
            } else {
                1.0 + 0.10 * exit_t.powf(1.1)
            };
            let y_drop = if fullscreen { 0.10 } else { 0.08 };
            let y = center_y + band_h * y_drop * exit_t.powf(1.05);
            let op = (fade * fade * (3.0 - 2.0 * fade)).clamp(0.0, 1.0);
            (sc, y, op, 0.0, 0.0)
        };

        // Dynamically bound horizontal width so long words never clip outside canvas bounds.
        let char_count = text.chars().count().max(1) as f64;
        let est_width = char_count * base_font * 0.60 * scale;
        if est_width > max_word_width {
            scale *= max_word_width / est_width;
        }

        // Prevent outgoing words in compact Now-Playing cards from clipping the bottom rounded border.
        if !fullscreen && d < -0.04 {
            let scaled_half_h = 0.5 * base_font * scale;
            let max_center_y = (height - 12.0 - scaled_half_h).max(center_y);
            center_y_pos = center_y_pos.min(max_center_y);
        }

        out.push(FlowWord {
            text: text.to_string(),
            word_index,
            depth_offset: d,
            center_x,
            center_y: center_y_pos,
            font_size: base_font,
            scale,
            opacity,
            blur_radius,
            radial_streak_strength,
            is_active: d.abs() <= 0.25,
        });
    }

    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lyrics::parse_lrc_lines;

    #[test]
    fn continuous_cursor_is_strictly_monotonic_across_words_and_line_boundaries() {
        let lrc = "[00:00.50]faraq Samjha to\n[00:01.60]saras Varna Pitai\n[00:03.20]ke baad hum ready\n";
        let lines = parse_lrc_lines(lrc);

        let mut prev = continuous_cursor(&lines, 0.0);
        for step in 1..=100 {
            let t = step as f64 * 0.04;
            let cur = continuous_cursor(&lines, t);
            assert!(
                cur > prev,
                "cursor must strictly increase at t={t:.2}: prev={prev:.4}, cur={cur:.4}"
            );
            assert!(
                cur - prev < 0.6,
                "cursor must not snap/jump at t={t:.2}: prev={prev:.4}, cur={cur:.4}"
            );
            prev = cur;
        }
    }

    #[test]
    fn flow_words_are_bounded_and_non_overlapping_in_both_modes() {
        let lrc = "[00:00.00]Supercalifragilisticexpialidocious\n[00:00.80]Samjha to saras Varna Pitai\n[00:02.00]ke baad hum ready\n";
        let lines = parse_lrc_lines(lrc);

        for &(w, h, fs) in &[(680.0, 190.0, false), (1440.0, 900.0, true)] {
            let flow = compute_flow_words(&lines, 0.95, w, h, fs);
            assert!(!flow.is_empty());
            assert!(flow.len() <= MAX_FLOW_WORDS);

            for fw in &flow {
                let est_w = (fw.text.chars().count().max(1) as f64) * fw.font_size * 0.60 * fw.scale;
                assert!(
                    est_w <= w * 0.85,
                    "word '{}' exceeded horizontal bounds: est_w={est_w}, w={w}, fullscreen={fs}",
                    fw.text
                );
                assert!(fw.center_y > 0.0 && fw.center_y < h * 1.15);
            }

            // Consecutive words ordered in Z should separate monotonically along Y without colliding.
            for pair in flow.windows(2) {
                let back = &pair[0];
                let front = &pair[1];
                assert!(
                    front.center_y > back.center_y,
                    "expected front word '{}' (y={}) below back word '{}' (y={}) in fullscreen={fs}",
                    front.text,
                    front.center_y,
                    back.text,
                    back.center_y
                );
                let min_gap = (front.font_size * front.scale + back.font_size * back.scale) * 0.34;
                assert!(
                    (front.center_y - back.center_y) >= min_gap,
                    "words overlapped: gap={} < min_gap={min_gap} (fullscreen={fs})",
                    front.center_y - back.center_y
                );
            }
        }
    }

    #[test]
    fn final_word_glides_out_completely_post_song() {
        let lrc = "[00:00.00]First\n[00:01.00]Last\n";
        let lines = parse_lrc_lines(lrc);
        let words = flatten_words(&lines);
        assert_eq!(words.len(), 2);
        let last_end = words[1].end_secs;

        let at_end = continuous_cursor(&lines, last_end);
        assert!((at_end - 2.0).abs() < 1e-9, "at end expected 2.0, got {at_end}");

        let mid_exit = continuous_cursor(&lines, last_end + 0.325);
        assert!(mid_exit > at_end && mid_exit < 2.38, "mid_exit={mid_exit}");

        let after_exit = continuous_cursor(&lines, last_end + 0.65);
        assert!(
            (after_exit - 2.38).abs() < 1e-9,
            "expected final cursor at (words.len() - 1) + 1.38 = 2.38, got {after_exit}"
        );
        assert!(
            compute_flow_words(&lines, last_end + 0.65, 1280.0, 720.0, true).is_empty(),
            "final word should have exited completely post-song"
        );
    }

    #[test]
    fn outgoing_words_fade_out_cleanly_by_exit_depth() {
        let lrc = "[00:00.05]faraq Samjha\n[00:01.00]to saras Varna Pitai\n";
        let lines = parse_lrc_lines(lrc);
        let mut saw_faded_outgoing = false;
        for fs in [false, true] {
            let (w, h) = if fs { (1440.0, 900.0) } else { (860.0, 220.0) };
            for step in 0..=80 {
                let t = step as f64 * 0.05;
                for fw in compute_flow_words(&lines, t, w, h, fs) {
                    if fw.depth_offset < -0.04 {
                        assert_eq!(fw.blur_radius, 0.0, "outgoing '{}' must have zero blur", fw.text);
                        assert_eq!(fw.radial_streak_strength, 0.0, "outgoing '{}' must have zero streak", fw.text);
                        if fw.depth_offset <= -0.36 {
                            saw_faded_outgoing = true;
                            assert_eq!(
                                fw.opacity, 0.0,
                                "outgoing '{}' past d=-0.36 must have zero opacity (d={}, op={})",
                                fw.text, fw.depth_offset, fw.opacity
                            );
                        }
                    }
                }
            }
        }
        assert!(saw_faded_outgoing, "test should exercise outgoing words past d=-0.36");
    }

    #[test]
    fn now_playing_exiting_words_clear_bottom_card_border() {
        let lrc = "[00:00.05]faraq Samjha\n[00:01.00]to saras Varna Pitai\n";
        let lines = parse_lrc_lines(lrc);
        for &(w, h) in &[(860.0, 220.0), (680.0, 190.0)] {
            for step in 0..=80 {
                let t = step as f64 * 0.04;
                for fw in compute_flow_words(&lines, t, w, h, false) {
                    let bottom = fw.center_y + 0.5 * fw.font_size * fw.scale;
                    assert!(
                        bottom <= h - 11.5,
                        "word '{}' clipped bottom edge at t={t:.2}: bottom={bottom:.2} > h-12={:.2} ({w}x{h})",
                        fw.text,
                        h - 12.0
                    );
                }
            }
        }
    }
}
