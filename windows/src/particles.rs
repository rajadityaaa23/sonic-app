use crate::lyrics::LyricLine;

/// Maximum radial particle streaks emitted simultaneously.
pub const MAX_STREAKS: usize = 48;

/// Instantaneous + rolling lyric cadence profile driving radial particle velocity and density.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct CadenceProfile {
    pub wps: f64,
    pub intensity: f64,
    pub speed_multiplier: f64,
    pub density_ratio: f64,
}

impl Default for CadenceProfile {
    fn default() -> Self {
        Self {
            wps: 0.0,
            intensity: 0.0,
            speed_multiplier: 0.28,
            density_ratio: 0.28,
        }
    }
}

/// Single radial golden-white streak with a glowing pinpoint tip.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ParticleStreak {
    pub tail_x: f64,
    pub tail_y: f64,
    pub head_x: f64,
    pub head_y: f64,
    pub stroke_width: f64,
    pub tip_radius: f64,
    pub alpha: f64,
    pub progress: f64,
}

/// Stateful particle phase integrator guaranteeing continuous, jump-free velocity changes.
#[derive(Debug, Clone)]
pub struct ParticleField {
    pub phase_accum: f64,
}

impl Default for ParticleField {
    fn default() -> Self {
        Self::new()
    }
}

impl ParticleField {
    pub fn new() -> Self {
        Self { phase_accum: 0.0 }
    }

    pub fn with_phase(phase_accum: f64) -> Self {
        Self { phase_accum }
    }

    /// Advances integrated particle phase monotonically while actively playing.
    /// Freezes immediately when `!is_playing`.
    pub fn step(&mut self, dt_secs: f64, cadence: &CadenceProfile, is_playing: bool) {
        if !is_playing || !dt_secs.is_finite() || dt_secs <= 0.0 {
            return;
        }
        let clamped_dt = dt_secs.min(0.25);
        self.phase_accum += clamped_dt * cadence.speed_multiplier.max(0.05);
    }

    /// Generates active radial golden-angle particle streaks emanating from `(0.50 * width, origin_y_ratio * height)`.
    pub fn particles(
        &self,
        width: f64,
        height: f64,
        origin_y_ratio: f64,
        cadence: &CadenceProfile,
    ) -> Vec<ParticleStreak> {
        if width <= 1.0 || height <= 1.0 {
            return Vec::new();
        }

        let active_count = ((MAX_STREAKS as f64) * cadence.density_ratio.clamp(0.25, 1.0))
            .round()
            .clamp(12.0, MAX_STREAKS as f64) as usize;

        let ox = width * 0.50;
        let oy = height * origin_y_ratio.clamp(0.1, 0.9);
        let diag = width.hypot(height);
        let max_r = diag * 0.58;
        let scale_ref = (diag / 1100.0).clamp(0.45, 1.45);

        let mut out = Vec::with_capacity(active_count);
        for i in 0..active_count {
            let fi = i as f64;
            let golden = fi * 2.399963229728653;
            let wobble = 0.045 * (self.phase_accum * 0.72 + fi * 1.13).sin();
            let angle = golden + wobble;
            let (sin_a, cos_a) = angle.sin_cos();

            // Per-streak staggered speed and offset so emissions feel organic and continuous.
            let rate = 0.42 + 0.34 * ((fi * 0.6180339887).fract());
            let p = (self.phase_accum * rate + fi / (MAX_STREAKS as f64)).rem_euclid(1.0);

            let r_head = max_r * (0.08 + 0.96 * p.powf(2.1));
            let base_len = (3.5 + 36.0 * cadence.intensity) * scale_ref;
            let streak_len = base_len * (0.28 + 1.05 * p.powf(1.35));
            let r_tail = (r_head - streak_len).max(max_r * 0.04);

            let edge_fade = (p / 0.14).clamp(0.0, 1.0) * ((1.0 - p) / 0.18).clamp(0.0, 1.0);
            let alpha = (0.24 + 0.66 * cadence.intensity) * edge_fade;

            let stroke_width = (1.05 + 1.35 * cadence.intensity * (0.5 + 0.5 * p)) * scale_ref.max(0.75);
            let tip_radius = (1.15 + 1.55 * cadence.intensity * (0.4 + 0.6 * p)) * scale_ref.max(0.75);

            out.push(ParticleStreak {
                tail_x: ox + cos_a * r_tail,
                tail_y: oy + sin_a * r_tail,
                head_x: ox + cos_a * r_head,
                head_y: oy + sin_a * r_head,
                stroke_width,
                tip_radius,
                alpha,
                progress: p,
            });
        }

        out
    }
}

const WINDOW_HALF_SECS: f64 = 1.5;
const MIN_SPEED_MULTIPLIER: f64 = 0.28;
const MAX_SPEED_MULTIPLIER: f64 = 2.65;
const PHASE_BUCKET_DT: f64 = 0.10;

#[inline]
fn compute_cadence_from_window(
    window_count: usize,
    prev_start: Option<f64>,
    curr_start: Option<f64>,
    curr_dur: Option<f64>,
    next_start: Option<f64>,
    position_secs: f64,
) -> CadenceProfile {
    let rolling_wps = (window_count as f64) / (WINDOW_HALF_SECS * 2.0);
    let inst_wps = match (curr_start, next_start, curr_dur, prev_start) {
        (Some(c), Some(n), _, _) if (n - c) > 0.0 => {
            let gap = n - c;
            // Decay instantaneous cadence across long held notes / instrumental pauses.
            if gap > 1.8 && (position_secs - c) > 0.8 {
                0.5 / gap.max(1.0)
            } else {
                1.0 / gap.clamp(0.12, 2.5)
            }
        }
        (Some(c), None, Some(d), Some(p)) => {
            if (position_secs - c) > d * 1.4 {
                0.4
            } else {
                1.0 / (c - p).clamp(0.12, 2.5)
            }
        }
        (Some(_), None, Some(d), None) => 1.0 / d.clamp(0.15, 2.5),
        _ => rolling_wps,
    };

    let wps = if window_count == 0 && curr_start.is_none() {
        0.0
    } else {
        (rolling_wps * 0.78 + inst_wps * 0.22).max(0.0)
    };

    // Smoothstep over [1.5, 5.8] WPS -> intensity in [0, 1].
    let t = ((wps - 1.5) / (5.8 - 1.5)).clamp(0.0, 1.0);
    let intensity = t * t * (3.0 - 2.0 * t);

    let speed_multiplier =
        MIN_SPEED_MULTIPLIER + (MAX_SPEED_MULTIPLIER - MIN_SPEED_MULTIPLIER) * intensity;
    let density_ratio = 0.28 + 0.72 * intensity;

    CadenceProfile {
        wps,
        intensity,
        speed_multiplier,
        density_ratio,
    }
}

/// Computes local lyric cadence (`words/sec`), normalized intensity `[0, 1]`,
/// continuous drift speed multiplier `[0.28, 2.65]`, and active density ratio `[0.28, 1.0]`.
pub fn cadence_profile(lines: &[LyricLine], position_secs: f64) -> CadenceProfile {
    if lines.is_empty() || !position_secs.is_finite() {
        return CadenceProfile::default();
    }

    // Collect word timestamps lazily without heap allocation.
    let lo = position_secs - WINDOW_HALF_SECS;
    let hi = position_secs + WINDOW_HALF_SECS;
    let mut window_count: usize = 0;

    let mut prev_start: Option<f64> = None;
    let mut curr_start: Option<f64> = None;
    let mut curr_dur: Option<f64> = None;
    let mut next_start: Option<f64> = None;

    for line in lines {
        if line.words.is_empty() {
            if line.start_secs >= lo && line.start_secs <= hi {
                window_count += 1;
            }
            if line.start_secs <= position_secs {
                prev_start = curr_start;
                curr_start = Some(line.start_secs);
                curr_dur = Some((line.end_secs - line.start_secs).max(0.2));
            } else if next_start.is_none() {
                next_start = Some(line.start_secs);
            }
            continue;
        }

        for w in &line.words {
            if w.start_secs >= lo && w.start_secs <= hi {
                window_count += 1;
            }
            if w.start_secs <= position_secs {
                prev_start = curr_start;
                curr_start = Some(w.start_secs);
                curr_dur = Some(w.duration_secs.max(0.12));
            } else if next_start.is_none() {
                next_start = Some(w.start_secs);
            }
        }
    }

    compute_cadence_from_window(
        window_count,
        prev_start,
        curr_start,
        curr_dur,
        next_start,
        position_secs,
    )
}

/// Deterministic, strictly monotonic piecewise integral of `cadence_profile(lines, t).speed_multiplier`
/// over `[0.0, position_secs]`. Evaluates fixed-size `PHASE_BUCKET_DT` buckets plus the exact
/// remainder bucket via an O(buckets + words) two-pointer sliding window so phase is Lipschitz-bounded
/// across sharp cadence transitions and free of midpoint-shift jumps.
pub fn integrated_phase_time(lines: &[LyricLine], position_secs: f64) -> f64 {
    if !position_secs.is_finite() || position_secs <= 0.0 {
        return 0.0;
    }

    let est_words: usize = lines.iter().map(|l| l.words.len().max(1)).sum();
    let mut starts: Vec<(f64, f64)> = Vec::with_capacity(est_words);
    let mut is_sorted = true;
    let mut prev_push = f64::NEG_INFINITY;
    for line in lines {
        if line.words.is_empty() {
            if line.start_secs.is_finite() {
                if line.start_secs < prev_push {
                    is_sorted = false;
                }
                prev_push = line.start_secs;
                starts.push((line.start_secs, (line.end_secs - line.start_secs).max(0.2)));
            }
        } else {
            for w in &line.words {
                if w.start_secs.is_finite() {
                    if w.start_secs < prev_push {
                        is_sorted = false;
                    }
                    prev_push = w.start_secs;
                    starts.push((w.start_secs, w.duration_secs.max(0.12)));
                }
            }
        }
    }

    if starts.is_empty() {
        return position_secs * MIN_SPEED_MULTIPLIER;
    }

    if !is_sorted {
        starts.sort_by(|a, b| a.0.total_cmp(&b.0));
    }

    let n = starts.len();
    let dt = PHASE_BUCKET_DT;
    let full_buckets = (position_secs / dt).floor() as usize;
    let remainder = (position_secs - (full_buckets as f64) * dt).max(0.0);

    let mut left_idx: usize = 0;
    let mut right_idx: usize = 0;
    let mut next_idx: usize = 0;

    let mut speed_at = |t: f64| -> f64 {
        let lo = t - WINDOW_HALF_SECS;
        let hi = t + WINDOW_HALF_SECS;
        while left_idx < n && starts[left_idx].0 < lo {
            left_idx += 1;
        }
        while right_idx < n && starts[right_idx].0 <= hi {
            right_idx += 1;
        }
        while next_idx < n && starts[next_idx].0 <= t {
            next_idx += 1;
        }
        let window_count = right_idx.saturating_sub(left_idx);
        let (prev_start, curr_start, curr_dur) = if next_idx > 0 {
            let curr = starts[next_idx - 1];
            let prev = if next_idx >= 2 {
                Some(starts[next_idx - 2].0)
            } else {
                None
            };
            (prev, Some(curr.0), Some(curr.1))
        } else {
            (None, None, None)
        };
        let next_start = if next_idx < n {
            Some(starts[next_idx].0)
        } else {
            None
        };
        compute_cadence_from_window(
            window_count,
            prev_start,
            curr_start,
            curr_dur,
            next_start,
            t,
        )
        .speed_multiplier
    };

    let mut accum = 0.0;
    for b in 0..full_buckets {
        let mid_t = (b as f64 + 0.5) * dt;
        accum += dt * speed_at(mid_t);
    }
    if remainder > 0.0 {
        let tail_t = (full_buckets as f64 + 0.5) * dt;
        accum += remainder * speed_at(tail_t);
    }
    accum
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lyrics::parse_lrc_lines;

    #[test]
    fn cadence_responds_measurably_to_lyric_speed() {
        let slow_lrc = "[00:00.00]Slow\n[00:01.20]gentle\n[00:02.40]breath\n[00:03.60]now\n";
        let fast_lrc = "[00:00.00]Varna Pitai ke baad hum ready rakhe\n[00:01.10]baraf Tera jalta ni bulb Tu file puri\n[00:02.20]corrupt Ain't no anti virus Nahi mili cyrus\n";
        let slow_lines = parse_lrc_lines(slow_lrc);
        let fast_lines = parse_lrc_lines(fast_lrc);

        let slow_c = cadence_profile(&slow_lines, 1.5);
        let fast_c = cadence_profile(&fast_lines, 1.5);

        assert!(
            fast_c.wps > slow_c.wps * 2.0,
            "expected rapid wps ({}) > 2x slow wps ({})",
            fast_c.wps,
            slow_c.wps
        );
        assert!(fast_c.intensity > slow_c.intensity + 0.4);
        assert!(fast_c.speed_multiplier > slow_c.speed_multiplier * 2.0);
        assert!(fast_c.density_ratio > slow_c.density_ratio);

        let field = ParticleField::with_phase(1.25);
        let slow_p = field.particles(1280.0, 720.0, 0.38, &slow_c);
        let fast_p = field.particles(1280.0, 720.0, 0.38, &fast_c);

        assert!(fast_p.len() > slow_p.len(), "fast={} slow={}", fast_p.len(), slow_p.len());
        let avg_len = |ps: &[ParticleStreak]| -> f64 {
            ps.iter()
                .map(|s| (s.head_x - s.tail_x).hypot(s.head_y - s.tail_y))
                .sum::<f64>()
                / (ps.len().max(1) as f64)
        };
        assert!(
            avg_len(&fast_p) > avg_len(&slow_p) * 1.5,
            "expected longer streaks at high cadence: fast={} slow={}",
            avg_len(&fast_p),
            avg_len(&slow_p)
        );
    }

    #[test]
    fn phase_integration_is_monotonic_jump_free_and_freezes_when_paused() {
        let lrc = "[00:00.00]Slow\n[00:01.50]word\n[00:02.50]One two three four five six seven eight\n[00:03.70]nine ten eleven twelve\n";
        let lines = parse_lrc_lines(lrc);

        let mut prev = 0.0;
        let mut prev_delta: Option<f64> = None;
        for step in 1..=80 {
            let t = step as f64 * 0.05;
            let cur = integrated_phase_time(&lines, t);
            assert!(cur > prev, "integrated phase must strictly increase at t={t}");
            let delta = cur - prev;
            if let Some(pd) = prev_delta {
                // Smooth change: no wild teleport jump across cadence boundary
                assert!((delta - pd).abs() < 0.12, "phase jump at t={t}: delta={delta} prev={pd}");
            }
            prev = cur;
            prev_delta = Some(delta);
        }

        let mut pf = ParticleField::new();
        let fast = cadence_profile(&lines, 3.0);
        pf.step(0.033, &fast, true);
        let after_play = pf.phase_accum;
        assert!(after_play > 0.0);
        pf.step(0.5, &fast, false);
        assert_eq!(pf.phase_accum, after_play, "phase must freeze when paused");
    }

    #[test]
    fn integrated_phase_matches_cadence_and_is_lipschitz_bounded() {
        let lrc = "[00:00.00]Slow\n[00:01.50]breath\n[00:03.00]One two three four five six seven eight nine ten\n[00:04.20]eleven twelve thirteen fourteen fifteen\n[00:06.00]calm\n[00:07.50]again\n";
        let lines = parse_lrc_lines(lrc);

        // Inside bucket b=32 ([3.20, 3.30]), local derivative equals cadence_profile at midpoint 3.25.
        let p_lo = integrated_phase_time(&lines, 3.21);
        let p_hi = integrated_phase_time(&lines, 3.29);
        let slope_mid = (p_hi - p_lo) / 0.08;
        let expected = cadence_profile(&lines, 3.25).speed_multiplier;
        assert!(
            (slope_mid - expected).abs() < 1e-9,
            "sliding-window bucket speed ({slope_mid}) must match cadence_profile ({expected})"
        );

        let dt = 0.02;
        let mut prev = integrated_phase_time(&lines, 0.0);
        for step in 1..=450 {
            let t = step as f64 * dt;
            let cur = integrated_phase_time(&lines, t);
            let slope = (cur - prev) / dt;
            assert!(
                slope >= MIN_SPEED_MULTIPLIER - 1e-9 && slope <= MAX_SPEED_MULTIPLIER + 1e-9,
                "Lipschitz bound violated at t={t:.2}: slope={slope}"
            );
            prev = cur;
        }
    }
}
