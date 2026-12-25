use std::collections::VecDeque;
use std::time::{Duration, Instant};

/// Hard upper bound on in-memory parsed lyrics to keep idle RAM flat across long sessions.
pub const MAX_CACHED_TRACKS: usize = 8;

/// TTL for negative cache entries (missing or instrumental tracks) so we don't hammer LRCLIB.
pub const NEGATIVE_CACHE_TTL: Duration = Duration::from_secs(300);

/// Maximum HTTP response body size read from LRCLIB (512 KB).
#[cfg(windows)]
const MAX_RESPONSE_BYTES: usize = 512 * 1024;

#[derive(Debug, Clone, PartialEq)]
pub struct TimedWord {
    pub text: String,
    pub start_secs: f64,
    pub duration_secs: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct LyricLine {
    pub start_secs: f64,
    pub end_secs: f64,
    pub text: String,
    pub words: Vec<TimedWord>,
}

/// Result of querying `LyricsCache` for a track.
#[derive(Debug, Clone, PartialEq)]
pub enum CacheLookup<'a> {
    Hit(&'a [LyricLine]),
    Negative,
    Miss,
}

/// Parses standard LRC lyrics supporting:
/// - `[mm:ss.xx]` / `[mm:ss.xxx]` timestamps
/// - Multiple timestamps per line (e.g., `[00:12.00][00:45.00]Chorus`)
/// - Global `[offset:+/-ms]` tag (positive shifts lyrics earlier per LRC convention)
/// - Word-level interpolation stored inside each `LyricLine`
pub fn parse_lrc_lines(input: &str) -> Vec<LyricLine> {
    let mut offset_ms: f64 = 0.0;
    let mut raw_lines: Vec<(f64, String)> = Vec::new();

    for raw in input.lines() {
        let trimmed = raw.trim();
        if !trimmed.starts_with('[') {
            continue;
        }

        let mut rest = trimmed;
        let mut timestamps: Vec<f64> = Vec::new();
        while rest.starts_with('[') {
            let Some(end) = rest.find(']') else {
                break;
            };
            let tag = &rest[1..end];
            rest = &rest[end + 1..];

            if let Some(val) = tag
                .strip_prefix("offset:")
                .or_else(|| tag.strip_prefix("OFFSET:"))
            {
                if let Ok(parsed) = val.trim().parse::<f64>() {
                    if parsed.is_finite() {
                        offset_ms = parsed;
                    }
                }
                continue;
            }

            if let Some(ts) = parse_timestamp(tag) {
                timestamps.push(ts);
            } else {
                // Non-timestamp metadata tag (e.g. [ar:...], [ti:...]) — ignore this line.
                timestamps.clear();
                break;
            }
        }

        let text = rest.trim();
        if text.is_empty() || timestamps.is_empty() {
            continue;
        }

        for ts in timestamps {
            raw_lines.push((ts, text.to_string()));
        }
    }

    let offset_secs = offset_ms / 1000.0;
    for (ts, _) in &mut raw_lines {
        *ts = (*ts - offset_secs).max(0.0);
    }

    raw_lines.sort_by(|a, b| a.0.total_cmp(&b.0));

    let mut lines = Vec::with_capacity(raw_lines.len());
    for (idx, (start_secs, text)) in raw_lines.iter().enumerate() {
        let next_start = raw_lines
            .get(idx + 1)
            .map(|(t, _)| *t)
            .unwrap_or(start_secs + 3.0);
        let window = (next_start - start_secs).max(0.4);
        let end_secs = start_secs + window;

        let word_slices: Vec<&str> = text.split_whitespace().collect();
        let mut words = Vec::with_capacity(word_slices.len());
        if !word_slices.is_empty() {
            let step = window / (word_slices.len() as f64);
            for (wi, w) in word_slices.iter().enumerate() {
                words.push(TimedWord {
                    text: (*w).to_string(),
                    start_secs: start_secs + (wi as f64) * step,
                    duration_secs: step,
                });
            }
        }

        lines.push(LyricLine {
            start_secs: *start_secs,
            end_secs,
            text: text.clone(),
            words,
        });
    }

    lines
}

fn parse_timestamp(tag: &str) -> Option<f64> {
    let (mins_s, rest) = tag.split_once(':')?;
    let mins: f64 = mins_s.trim().parse().ok()?;
    let secs: f64 = rest.trim().parse().ok()?;
    if !mins.is_finite() || !secs.is_finite() || mins < 0.0 || secs < 0.0 {
        return None;
    }
    Some(mins * 60.0 + secs)
}

/// Parses LRC and flattens all interpolated `TimedWord` entries sorted by timestamp.
pub fn parse_lrc(input: &str) -> Vec<TimedWord> {
    let lines = parse_lrc_lines(input);
    let mut out = Vec::new();
    for line in lines {
        out.extend(line.words);
    }
    out
}

/// Returns the active word index at `position_secs`, if playback has reached the first lyric.
pub fn active_word_index(words: &[TimedWord], position_secs: f64) -> Option<usize> {
    if words.is_empty() || position_secs < words[0].start_secs {
        return None;
    }
    let idx = words.partition_point(|w| w.start_secs <= position_secs);
    idx.checked_sub(1)
}

/// Returns the active line index at `position_secs`, if playback has reached the first lyric line.
pub fn active_line_index(lines: &[LyricLine], position_secs: f64) -> Option<usize> {
    if lines.is_empty() || position_secs < lines[0].start_secs {
        return None;
    }
    let idx = lines.partition_point(|l| l.start_secs <= position_secs);
    idx.checked_sub(1)
}

struct CacheEntry {
    key: String,
    lines: Option<Vec<LyricLine>>,
    words: Vec<TimedWord>,
    inserted_at: Instant,
}

/// Small bounded LRU cache for parsed lyrics with negative-cache TTL support.
pub struct LyricsCache {
    capacity: usize,
    negative_ttl: Duration,
    entries: VecDeque<CacheEntry>,
}

impl LyricsCache {
    pub fn new(capacity: usize) -> Self {
        Self::with_negative_ttl(capacity, NEGATIVE_CACHE_TTL)
    }

    pub fn with_negative_ttl(capacity: usize, negative_ttl: Duration) -> Self {
        let cap = capacity.max(1);
        Self {
            capacity: cap,
            negative_ttl,
            entries: VecDeque::with_capacity(cap),
        }
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    /// Backwards-compatible lookup returning flattened `TimedWord`s.
    pub fn get(&mut self, key: &str) -> Option<&[TimedWord]> {
        let pos = self.entries.iter().position(|e| e.key == key)?;
        if self.entries[pos].lines.is_none() {
            return None;
        }
        if let Some(item) = self.entries.remove(pos) {
            self.entries.push_back(item);
        }
        self.entries.back().map(|e| e.words.as_slice())
    }

    /// Lookup distinguishing positive hits, fresh negative cache entries, and misses.
    pub fn get_lines(&mut self, key: &str) -> CacheLookup<'_> {
        let Some(pos) = self.entries.iter().position(|e| e.key == key) else {
            return CacheLookup::Miss;
        };

        if self.entries[pos].lines.is_none()
            && self.entries[pos].inserted_at.elapsed() >= self.negative_ttl
        {
            self.entries.remove(pos);
            return CacheLookup::Miss;
        }

        if let Some(item) = self.entries.remove(pos) {
            self.entries.push_back(item);
        }
        match self.entries.back().and_then(|e| e.lines.as_deref()) {
            Some(lines) => CacheLookup::Hit(lines),
            None => CacheLookup::Negative,
        }
    }

    /// Backwards-compatible insert for flattened `TimedWord`s.
    pub fn insert(&mut self, key: String, words: Vec<TimedWord>) {
        self.insert_entry(CacheEntry {
            key,
            lines: Some(Vec::new()),
            words,
            inserted_at: Instant::now(),
        });
    }

    /// Stores parsed `LyricLine`s for a track key.
    pub fn insert_lines(&mut self, key: String, lines: Vec<LyricLine>) {
        let mut words = Vec::new();
        for l in &lines {
            words.extend(l.words.clone());
        }
        self.insert_entry(CacheEntry {
            key,
            lines: Some(lines),
            words,
            inserted_at: Instant::now(),
        });
    }

    /// Records that no synced lyrics were found for `key` (expires after `negative_ttl`).
    pub fn insert_negative(&mut self, key: String) {
        self.insert_entry(CacheEntry {
            key,
            lines: None,
            words: Vec::new(),
            inserted_at: Instant::now(),
        });
    }

    fn insert_entry(&mut self, entry: CacheEntry) {
        if let Some(pos) = self.entries.iter().position(|e| e.key == entry.key) {
            self.entries.remove(pos);
        } else if self.entries.len() >= self.capacity {
            self.entries.pop_front();
        }
        self.entries.push_back(entry);
    }

    pub fn clear(&mut self) {
        self.entries.clear();
    }
}

/// Normalizes a track title + artist into a stable cache key.
pub fn track_cache_key(title: &str, artist: &str) -> String {
    format!(
        "{}\0{}",
        title.trim().to_lowercase(),
        artist.trim().to_lowercase()
    )
}

/// RFC 3986 percent-encoding for URL query parameter values.
pub fn url_encode(input: &str) -> String {
    const HEX: &[u8; 16] = b"0123456789ABCDEF";
    let mut out = String::with_capacity(input.len() * 2);
    for &b in input.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push('%');
            out.push(HEX[(b >> 4) as usize] as char);
            out.push(HEX[(b & 0x0F) as usize] as char);
        }
    }
    out
}

/// Parsed fields we care about from an LRCLIB track JSON object.
#[derive(Debug, Clone, PartialEq)]
pub struct LrcLibRecord {
    pub synced_lyrics: Option<String>,
    pub plain_lyrics: Option<String>,
    pub duration_secs: Option<f64>,
    pub instrumental: bool,
}

/// Converts unsynced plain lyrics into evenly spaced `LyricLine` entries so the overlay
/// can display them gracefully when synced LRC lyrics are unavailable.
pub fn parse_plain_lyrics_lines(input: &str, duration_secs: f64) -> Vec<LyricLine> {
    let raw_lines: Vec<&str> = input
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .collect();
    if raw_lines.is_empty() {
        return Vec::new();
    }

    let step = if duration_secs.is_finite() && duration_secs >= 1.0 {
        (duration_secs / raw_lines.len() as f64).max(0.5)
    } else {
        3.5
    };

    let mut lines = Vec::with_capacity(raw_lines.len());
    for (idx, text) in raw_lines.iter().enumerate() {
        let start_secs = (idx as f64) * step;
        let end_secs = start_secs + step;
        let word_slices: Vec<&str> = text.split_whitespace().collect();
        let mut words = Vec::with_capacity(word_slices.len());
        if !word_slices.is_empty() {
            let word_step = step / word_slices.len() as f64;
            for (wi, w) in word_slices.iter().enumerate() {
                words.push(TimedWord {
                    text: (*w).to_string(),
                    start_secs: start_secs + (wi as f64) * word_step,
                    duration_secs: word_step,
                });
            }
        }
        lines.push(LyricLine {
            start_secs,
            end_secs,
            text: (*text).to_string(),
            words,
        });
    }
    lines
}

/// Resolves an `LrcLibRecord` into `LyricLine`s, preferring `syncedLyrics` and falling back
/// to `plainLyrics`. Returns `None` for instrumental or empty records.
pub fn resolve_lrclib_record_lines(
    rec: &LrcLibRecord,
    fallback_duration_secs: f64,
) -> Option<Vec<LyricLine>> {
    if rec.instrumental {
        return None;
    }
    if let Some(ref lrc) = rec.synced_lyrics {
        if !lrc.trim().is_empty() {
            let lines = parse_lrc_lines(lrc);
            if !lines.is_empty() {
                return Some(lines);
            }
        }
    }
    if let Some(ref plain) = rec.plain_lyrics {
        if !plain.trim().is_empty() {
            let dur = rec.duration_secs.unwrap_or(fallback_duration_secs);
            let lines = parse_plain_lyrics_lines(plain, dur);
            if !lines.is_empty() {
                return Some(lines);
            }
        }
    }
    None
}

/// Extracts `syncedLyrics`, `plainLyrics`, `duration`, and `instrumental` from an LRCLIB `/api/get` JSON object.
pub fn parse_lrclib_get_response(json: &str) -> Option<LrcLibRecord> {
    let mut p = JsonParser::new(json);
    p.skip_ws();
    p.parse_lrclib_object()
}

/// Parses an LRCLIB `/api/search` JSON array and selects the best record with synced lyrics
/// (closest duration when `target_duration_secs > 0`).
pub fn parse_lrclib_search_response(json: &str, target_duration_secs: f64) -> Option<String> {
    let (synced, _plain) = parse_lrclib_search_best(json, target_duration_secs);
    synced
}

/// Parses an LRCLIB `/api/search` JSON array, preferring `syncedLyrics` and falling back to
/// `plainLyrics` when no synced record matches.
pub fn parse_lrclib_search_lines(
    json: &str,
    target_duration_secs: f64,
) -> Option<Vec<LyricLine>> {
    let (synced, plain) = parse_lrclib_search_best(json, target_duration_secs);
    if let Some(lrc) = synced {
        let lines = parse_lrc_lines(&lrc);
        if !lines.is_empty() {
            return Some(lines);
        }
    }
    if let Some((text, dur)) = plain {
        let lines = parse_plain_lyrics_lines(&text, dur.unwrap_or(target_duration_secs));
        if !lines.is_empty() {
            return Some(lines);
        }
    }
    None
}

fn parse_lrclib_search_best(
    json: &str,
    target_duration_secs: f64,
) -> (Option<String>, Option<(String, Option<f64>)>) {
    let mut p = JsonParser::new(json);
    p.skip_ws();
    if !p.consume_byte(b'[') {
        return (None, None);
    }

    let mut best_synced: Option<String> = None;
    let mut best_synced_diff = f64::INFINITY;
    let mut best_plain: Option<(String, Option<f64>)> = None;
    let mut best_plain_diff = f64::INFINITY;

    loop {
        p.skip_ws();
        if p.consume_byte(b']') {
            break;
        }
        if let Some(rec) = p.parse_lrclib_object() {
            if !rec.instrumental {
                let diff = match (target_duration_secs > 0.0, rec.duration_secs) {
                    (true, Some(d)) => (d - target_duration_secs).abs(),
                    _ => 0.0,
                };
                if let Some(lyrics) = rec.synced_lyrics.filter(|s| !s.trim().is_empty()) {
                    if best_synced.is_none() || diff < best_synced_diff {
                        best_synced_diff = diff;
                        best_synced = Some(lyrics);
                    }
                } else if let Some(plain) = rec.plain_lyrics.filter(|s| !s.trim().is_empty()) {
                    if best_plain.is_none() || diff < best_plain_diff {
                        best_plain_diff = diff;
                        best_plain = Some((plain, rec.duration_secs));
                    }
                }
            }
        } else {
            return (best_synced, best_plain);
        }

        p.skip_ws();
        if p.consume_byte(b',') {
            continue;
        }
        let _ = p.consume_byte(b']');
        break;
    }

    (best_synced, best_plain)
}

struct JsonParser<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> JsonParser<'a> {
    fn new(input: &'a str) -> Self {
        Self {
            bytes: input.as_bytes(),
            pos: 0,
        }
    }

    fn peek(&self) -> Option<u8> {
        self.bytes.get(self.pos).copied()
    }

    fn next_byte(&mut self) -> Option<u8> {
        let b = self.peek()?;
        self.pos += 1;
        Some(b)
    }

    fn consume_byte(&mut self, expected: u8) -> bool {
        if self.peek() == Some(expected) {
            self.pos += 1;
            true
        } else {
            false
        }
    }

    fn skip_ws(&mut self) {
        while matches!(self.peek(), Some(b' ' | b'\t' | b'\r' | b'\n')) {
            self.pos += 1;
        }
    }

    fn parse_lrclib_object(&mut self) -> Option<LrcLibRecord> {
        if !self.consume_byte(b'{') {
            return None;
        }
        let mut synced_lyrics = None;
        let mut plain_lyrics = None;
        let mut duration_secs = None;
        let mut instrumental = false;

        loop {
            self.skip_ws();
            if self.consume_byte(b'}') {
                break;
            }
            let key = self.parse_string()?;
            self.skip_ws();
            if !self.consume_byte(b':') {
                return None;
            }
            self.skip_ws();

            match key.as_str() {
                "syncedLyrics" => {
                    if self.peek() == Some(b'"') {
                        synced_lyrics = Some(self.parse_string()?);
                    } else if !self.skip_value() {
                        return None;
                    }
                }
                "plainLyrics" => {
                    if self.peek() == Some(b'"') {
                        plain_lyrics = Some(self.parse_string()?);
                    } else if !self.skip_value() {
                        return None;
                    }
                }
                "duration" => {
                    duration_secs = self.parse_number();
                    if duration_secs.is_none() && !self.skip_value() {
                        return None;
                    }
                }
                "instrumental" => {
                    if self.starts_with(b"true") {
                        self.pos += 4;
                        instrumental = true;
                    } else if self.starts_with(b"false") {
                        self.pos += 5;
                        instrumental = false;
                    } else if !self.skip_value() {
                        return None;
                    }
                }
                _ => {
                    if !self.skip_value() {
                        return None;
                    }
                }
            }

            self.skip_ws();
            if self.consume_byte(b',') {
                continue;
            }
            if !self.consume_byte(b'}') {
                return None;
            }
            break;
        }

        Some(LrcLibRecord {
            synced_lyrics,
            plain_lyrics,
            duration_secs,
            instrumental,
        })
    }

    fn starts_with(&self, prefix: &[u8]) -> bool {
        self.bytes[self.pos..].starts_with(prefix)
    }

    fn parse_string(&mut self) -> Option<String> {
        if !self.consume_byte(b'"') {
            return None;
        }
        let mut out = String::new();
        while let Some(b) = self.next_byte() {
            match b {
                b'"' => return Some(out),
                b'\\' => {
                    let esc = self.next_byte()?;
                    match esc {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'b' => out.push('\u{0008}'),
                        b'f' => out.push('\u{000C}'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        b'u' => {
                            let code = self.parse_hex4()?;
                            if (0xD800..=0xDBFF).contains(&code) {
                                // High surrogate: expect \uXXXX low surrogate.
                                if self.consume_byte(b'\\') && self.consume_byte(b'u') {
                                    let low = self.parse_hex4()?;
                                    if (0xDC00..=0xDFFF).contains(&low) {
                                        let combined = 0x10000
                                            + (((code as u32 - 0xD800) << 10)
                                                | (low as u32 - 0xDC00));
                                        if let Some(ch) = char::from_u32(combined) {
                                            out.push(ch);
                                        }
                                    }
                                }
                            } else if let Some(ch) = char::from_u32(code as u32) {
                                out.push(ch);
                            }
                        }
                        _ => return None,
                    }
                }
                _ => {
                    // Preserve UTF-8 multibyte sequences directly.
                    let start = self.pos - 1;
                    let len = if b < 0x80 {
                        1
                    } else if b & 0xE0 == 0xC0 {
                        2
                    } else if b & 0xF0 == 0xE0 {
                        3
                    } else if b & 0xF8 == 0xF0 {
                        4
                    } else {
                        return None;
                    };
                    let end = start + len;
                    if end > self.bytes.len() {
                        return None;
                    }
                    let s = std::str::from_utf8(&self.bytes[start..end]).ok()?;
                    out.push_str(s);
                    self.pos = end;
                }
            }
        }
        None
    }

    fn parse_hex4(&mut self) -> Option<u16> {
        if self.pos + 4 > self.bytes.len() {
            return None;
        }
        let s = std::str::from_utf8(&self.bytes[self.pos..self.pos + 4]).ok()?;
        self.pos += 4;
        u16::from_str_radix(s, 16).ok()
    }

    fn parse_number(&mut self) -> Option<f64> {
        let start = self.pos;
        if self.peek() == Some(b'-') {
            self.pos += 1;
        }
        let mut has_digits = false;
        while matches!(self.peek(), Some(b'0'..=b'9')) {
            has_digits = true;
            self.pos += 1;
        }
        if !has_digits {
            self.pos = start;
            return None;
        }
        if self.consume_byte(b'.') {
            while matches!(self.peek(), Some(b'0'..=b'9')) {
                self.pos += 1;
            }
        }
        if matches!(self.peek(), Some(b'e' | b'E')) {
            self.pos += 1;
            if matches!(self.peek(), Some(b'+' | b'-')) {
                self.pos += 1;
            }
            while matches!(self.peek(), Some(b'0'..=b'9')) {
                self.pos += 1;
            }
        }
        let s = std::str::from_utf8(&self.bytes[start..self.pos]).ok()?;
        s.parse::<f64>().ok().filter(|v| v.is_finite())
    }

    fn skip_value(&mut self) -> bool {
        self.skip_ws();
        match self.peek() {
            Some(b'"') => self.parse_string().is_some(),
            Some(b'{') => {
                self.pos += 1;
                loop {
                    self.skip_ws();
                    if self.consume_byte(b'}') {
                        return true;
                    }
                    if self.parse_string().is_none() {
                        return false;
                    }
                    self.skip_ws();
                    if !self.consume_byte(b':') {
                        return false;
                    }
                    if !self.skip_value() {
                        return false;
                    }
                    self.skip_ws();
                    if self.consume_byte(b',') {
                        continue;
                    }
                    return self.consume_byte(b'}');
                }
            }
            Some(b'[') => {
                self.pos += 1;
                loop {
                    self.skip_ws();
                    if self.consume_byte(b']') {
                        return true;
                    }
                    if !self.skip_value() {
                        return false;
                    }
                    self.skip_ws();
                    if self.consume_byte(b',') {
                        continue;
                    }
                    return self.consume_byte(b']');
                }
            }
            Some(b't') if self.starts_with(b"true") => {
                self.pos += 4;
                true
            }
            Some(b'f') if self.starts_with(b"false") => {
                self.pos += 5;
                true
            }
            Some(b'n') if self.starts_with(b"null") => {
                self.pos += 4;
                true
            }
            Some(b'-' | b'0'..=b'9') => self.parse_number().is_some(),
            _ => false,
        }
    }
}

/// Fetches time-synced lyrics from LRCLIB (`https://lrclib.net`) via native WinHTTP.
/// Tries `/api/get` first, then falls back to `/api/search`.
#[cfg(windows)]
pub fn fetch_lrclib(title: &str, artist: &str, duration_secs: f64) -> Option<Vec<LyricLine>> {
    let title = title.trim();
    if title.is_empty() {
        return None;
    }

    // 1. Exact lookup via /api/get
    let mut get_path = format!(
        "/api/get?track_name={}&artist_name={}",
        url_encode(title),
        url_encode(artist.trim())
    );
    if duration_secs.is_finite() && duration_secs >= 1.0 {
        get_path.push_str(&format!("&duration={}", duration_secs.round() as u64));
    }

    if let Some((status, body)) = winhttp_get_lrclib(&get_path) {
        if status == 200 {
            if let Some(rec) = parse_lrclib_get_response(&body) {
                if rec.instrumental {
                    return None;
                }
                if let Some(lines) = resolve_lrclib_record_lines(&rec, duration_secs) {
                    return Some(lines);
                }
            }
        }
    }

    // 2. Fallback search via /api/search
    let query = if artist.trim().is_empty() {
        title.to_string()
    } else {
        format!("{} {}", artist.trim(), title)
    };
    let search_path = format!("/api/search?q={}", url_encode(&query));
    if let Some((status, body)) = winhttp_get_lrclib(&search_path) {
        if status == 200 {
            if let Some(lines) = parse_lrclib_search_lines(&body, duration_secs) {
                return Some(lines);
            }
        }
    }

    None
}

#[cfg(windows)]
struct HInternetGuard(*mut core::ffi::c_void);

#[cfg(windows)]
impl Drop for HInternetGuard {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe {
                let _ = windows::Win32::Networking::WinHttp::WinHttpCloseHandle(self.0);
            }
        }
    }
}

#[cfg(windows)]
fn to_wide_null(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

#[cfg(windows)]
fn winhttp_get_lrclib(path_and_query: &str) -> Option<(u32, String)> {
    use windows::core::{w, PCWSTR};
    use windows::Win32::Networking::WinHttp::{
        WinHttpConnect, WinHttpOpen, WinHttpOpenRequest, WinHttpQueryDataAvailable,
        WinHttpQueryHeaders, WinHttpReadData, WinHttpReceiveResponse, WinHttpSendRequest,
        WinHttpSetTimeouts, WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_FLAG_SECURE,
        WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_QUERY_STATUS_CODE,
    };

    unsafe {
        let ua = to_wide_null(&format!(
            "Sonic/{} (https://github.com/rajadityaaa23/sonic-app)",
            env!("CARGO_PKG_VERSION")
        ));
        let session = WinHttpOpen(
            PCWSTR(ua.as_ptr()),
            WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
            PCWSTR::null(),
            PCWSTR::null(),
            0,
        );
        if session.is_null() {
            return None;
        }
        let _session_guard = HInternetGuard(session);

        // Timeouts in ms: resolve, connect, send, receive.
        let _ = WinHttpSetTimeouts(session, 5000, 5000, 5000, 8000);

        let connect = WinHttpConnect(session, w!("lrclib.net"), 443, 0);
        if connect.is_null() {
            return None;
        }
        let _connect_guard = HInternetGuard(connect);

        let path_w = to_wide_null(path_and_query);
        let request = WinHttpOpenRequest(
            connect,
            w!("GET"),
            PCWSTR(path_w.as_ptr()),
            PCWSTR::null(),
            PCWSTR::null(),
            core::ptr::null(),
            WINHTTP_FLAG_SECURE,
        );
        if request.is_null() {
            return None;
        }
        let _request_guard = HInternetGuard(request);

        WinHttpSendRequest(request, None, None, 0, 0, 0).ok()?;
        WinHttpReceiveResponse(request, core::ptr::null_mut()).ok()?;

        let mut status_code: u32 = 0;
        let mut status_len: u32 = core::mem::size_of::<u32>() as u32;
        WinHttpQueryHeaders(
            request,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            PCWSTR::null(),
            Some((&mut status_code as *mut u32).cast()),
            &mut status_len,
            core::ptr::null_mut(),
        )
        .ok()?;

        let mut body = Vec::new();
        loop {
            let mut avail: u32 = 0;
            if WinHttpQueryDataAvailable(request, &mut avail).is_err() || avail == 0 {
                break;
            }
            let remaining = MAX_RESPONSE_BYTES.saturating_sub(body.len());
            if remaining == 0 {
                break;
            }
            let to_read = (avail as usize).min(remaining).min(16 * 1024);
            let start = body.len();
            body.resize(start + to_read, 0);
            let mut read: u32 = 0;
            if WinHttpReadData(
                request,
                body[start..].as_mut_ptr().cast(),
                to_read as u32,
                &mut read,
            )
            .is_err()
            {
                body.truncate(start);
                break;
            }
            body.truncate(start + read as usize);
            if read == 0 {
                break;
            }
        }

        let text = String::from_utf8(body).ok()?;
        Some((status_code, text))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_and_interpolates_lrc() {
        let lrc = "[00:01.50]One two\n[ar:Metadata]\n[00:03.50]Three\n";
        let words = parse_lrc(lrc);
        assert_eq!(words.len(), 3);
        assert_eq!(words[0].text, "One");
        assert!((words[0].start_secs - 1.5).abs() < 1e-6);
        assert!((words[1].start_secs - 2.5).abs() < 1e-6);
        assert_eq!(active_word_index(&words, 0.5), None);
        assert_eq!(active_word_index(&words, 1.5), Some(0));
        assert_eq!(active_word_index(&words, 2.6), Some(1));
        assert_eq!(active_word_index(&words, 9.0), Some(2));
    }

    #[test]
    fn parses_multi_timestamp_lines_and_offset() {
        let lrc = "[offset:+500]\n[00:02.00][00:10.00]Chorus line\n[00:05.00]Verse line\n";
        let lines = parse_lrc_lines(lrc);
        assert_eq!(lines.len(), 3);
        // offset:+500 shifts earlier by 0.5s
        assert!((lines[0].start_secs - 1.5).abs() < 1e-6);
        assert_eq!(lines[0].text, "Chorus line");
        assert!((lines[0].end_secs - 4.5).abs() < 1e-6);
        assert_eq!(lines[0].words.len(), 2);

        assert!((lines[1].start_secs - 4.5).abs() < 1e-6);
        assert_eq!(lines[1].text, "Verse line");

        assert!((lines[2].start_secs - 9.5).abs() < 1e-6);
        assert_eq!(lines[2].text, "Chorus line");

        assert_eq!(active_line_index(&lines, 1.0), None);
        assert_eq!(active_line_index(&lines, 1.5), Some(0));
        assert_eq!(active_line_index(&lines, 5.0), Some(1));
        assert_eq!(active_line_index(&lines, 10.0), Some(2));
    }

    #[test]
    fn negative_offset_delays_and_clamps_to_zero() {
        let lrc = "[offset:-1000]\n[00:01.00]Hello\n";
        let lines = parse_lrc_lines(lrc);
        assert_eq!(lines.len(), 1);
        assert!((lines[0].start_secs - 2.0).abs() < 1e-6);

        let lrc2 = "[offset:+5000]\n[00:01.00]Clamped\n";
        let lines2 = parse_lrc_lines(lrc2);
        assert!((lines2[0].start_secs - 0.0).abs() < 1e-6);
    }

    #[test]
    fn lru_evicts_oldest_and_refreshes_on_get() {
        let mut cache = LyricsCache::new(2);
        let sample = parse_lrc("[00:00.00]a");
        cache.insert("k1".into(), sample.clone());
        cache.insert("k2".into(), sample.clone());
        assert!(cache.get("k1").is_some()); // k1 is now newest
        cache.insert("k3".into(), sample);
        assert_eq!(cache.len(), 2);
        assert!(cache.get("k2").is_none());
        assert!(cache.get("k1").is_some());
        assert!(cache.get("k3").is_some());
    }

    #[test]
    fn negative_cache_returns_negative_and_expires() {
        let mut cache = LyricsCache::with_negative_ttl(2, Duration::from_millis(20));
        cache.insert_negative("missing".into());
        assert_eq!(cache.get_lines("missing"), CacheLookup::Negative);
        assert_eq!(cache.get_lines("other"), CacheLookup::Miss);
        std::thread::sleep(Duration::from_millis(30));
        assert_eq!(cache.get_lines("missing"), CacheLookup::Miss);
    }

    #[test]
    fn url_encodes_query_params() {
        assert_eq!(url_encode("Hello World!"), "Hello%20World%21");
        assert_eq!(url_encode("café"), "caf%C3%A9");
        assert_eq!(url_encode("a-b_c.d~e"), "a-b_c.d~e");
    }

    #[test]
    fn parses_lrclib_get_and_search_json() {
        let get_json = r#"{
            "id": 123,
            "trackName": "Caf\u00e9",
            "duration": 215.5,
            "instrumental": false,
            "syncedLyrics": "[00:01.00]Hello\n[00:03.00]World \"quoted\""
        }"#;
        let rec = parse_lrclib_get_response(get_json).unwrap();
        assert!(!rec.instrumental);
        assert_eq!(rec.duration_secs, Some(215.5));
        let lines = parse_lrc_lines(rec.synced_lyrics.as_deref().unwrap());
        assert_eq!(lines.len(), 2);
        assert_eq!(lines[1].text, "World \"quoted\"");

        let search_json = r#"[
            {"duration": 100, "instrumental": true, "syncedLyrics": null},
            {"duration": 280, "instrumental": false, "syncedLyrics": "[00:00.00]Wrong len"},
            {"duration": 214, "instrumental": false, "syncedLyrics": "[00:00.00]Best match"}
        ]"#;
        let picked = parse_lrclib_search_response(search_json, 215.0).unwrap();
        assert_eq!(picked, "[00:00.00]Best match");
    }

    #[test]
    fn falls_back_to_plain_lyrics_when_synced_missing() {
        let both_json = r#"{
            "duration": 120,
            "instrumental": false,
            "syncedLyrics": "[00:05.00]Synced line",
            "plainLyrics": "Plain line 1\nPlain line 2"
        }"#;
        let rec_both = parse_lrclib_get_response(both_json).unwrap();
        let resolved_both = resolve_lrclib_record_lines(&rec_both, 120.0).unwrap();
        assert_eq!(resolved_both.len(), 1);
        assert_eq!(resolved_both[0].text, "Synced line");

        let plain_only_json = r#"{
            "duration": 10,
            "instrumental": false,
            "syncedLyrics": null,
            "plainLyrics": "First line\n\nSecond line\n"
        }"#;
        let rec_plain = parse_lrclib_get_response(plain_only_json).unwrap();
        let resolved_plain = resolve_lrclib_record_lines(&rec_plain, 0.0).unwrap();
        assert_eq!(resolved_plain.len(), 2);
        assert_eq!(resolved_plain[0].text, "First line");
        assert!((resolved_plain[0].start_secs - 0.0).abs() < 1e-6);
        assert!((resolved_plain[1].start_secs - 5.0).abs() < 1e-6);

        let search_plain_json = r#"[
            {"duration": 100, "instrumental": true, "plainLyrics": "Ignore me"},
            {"duration": 200, "instrumental": false, "syncedLyrics": null, "plainLyrics": "Fallback A\nFallback B"}
        ]"#;
        let lines = parse_lrclib_search_lines(search_plain_json, 200.0).unwrap();
        assert_eq!(lines.len(), 2);
        assert_eq!(lines[0].text, "Fallback A");
        assert_eq!(lines[1].text, "Fallback B");

        let search_prefers_synced = r#"[
            {"duration": 200, "instrumental": false, "syncedLyrics": null, "plainLyrics": "Plain"},
            {"duration": 250, "instrumental": false, "syncedLyrics": "[00:01.00]Synced", "plainLyrics": "Plain2"}
        ]"#;
        let picked_lines = parse_lrclib_search_lines(search_prefers_synced, 200.0).unwrap();
        assert_eq!(picked_lines.len(), 1);
        assert_eq!(picked_lines[0].text, "Synced");
    }

    #[test]
    fn plain_lyrics_default_spacing_when_duration_unknown() {
        let lines = parse_plain_lyrics_lines("Alpha\nBeta", 0.0);
        assert_eq!(lines.len(), 2);
        assert!((lines[0].start_secs - 0.0).abs() < 1e-6);
        assert!((lines[1].start_secs - 3.5).abs() < 1e-6);
        assert_eq!(lines[0].words.len(), 1);
        assert!(parse_plain_lyrics_lines("   \n\n  ", 10.0).is_empty());
    }
}
