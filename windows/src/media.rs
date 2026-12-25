use std::time::Instant;

use crate::lyrics::LyricLine;

/// Cross-platform representation of the currently playing track from Windows SMTC.
#[derive(Debug, Clone)]
pub struct TrackInfo {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_secs: f64,
    pub position_secs: f64,
    pub is_playing: bool,
    pub last_updated: Instant,
}

impl TrackInfo {
    /// Smoothly extrapolates playback position using the monotonic timestamp when SMTC
    /// last reported the timeline, avoiding tight SMTC polling on every frame.
    pub fn extrapolated_position(&self, now: Instant) -> f64 {
        let base = if self.is_playing {
            let elapsed = now.saturating_duration_since(self.last_updated).as_secs_f64();
            self.position_secs + elapsed
        } else {
            self.position_secs
        };
        if self.duration_secs > 0.0 {
            base.clamp(0.0, self.duration_secs)
        } else {
            base.max(0.0)
        }
    }
}

/// Lyrics state delta sent from the background worker to the UI thread.
#[derive(Debug, Clone)]
pub enum LyricsUpdate {
    Unchanged,
    Loaded(Vec<LyricLine>),
    NoneFound,
}

/// Snapshot pushed from the SMTC/LRCLIB/WIC worker thread to the overlay UI thread.
#[derive(Debug, Clone)]
pub struct MediaSnapshot {
    pub track: Option<TrackInfo>,
    pub artwork_changed: bool,
    /// Pre-blurred, premultiplied BGRA8 buffer: `(width, height, bgra_bytes)`.
    pub artwork_bgra: Option<(usize, usize, Vec<u8>)>,
    /// Downscaled sharp (<= 256px), premultiplied BGRA8 buffer for water liquid-lens refraction.
    pub sharp_artwork_bgra: Option<(usize, usize, Vec<u8>)>,
    pub lyrics_update: LyricsUpdate,
}

/// Computes the maximum plausible age (in seconds) for an SMTC `LastUpdatedTime` report.
/// Players like Spotify and browsers often report `LastUpdatedTime` once per play/seek/track
/// rather than every 60 seconds, so clamping to 60s would freeze lyrics at 1:00.
pub fn max_timeline_age_secs(duration_secs: f64) -> f64 {
    if duration_secs.is_finite() && duration_secs > 0.0 {
        duration_secs + 60.0
    } else {
        3600.0
    }
}

/// Pushes a snapshot into a bounded queue without dropping `artwork_changed` or non-`Unchanged`
/// `lyrics_update` deltas when the queue is full.
///
/// - If the incoming snapshot is for a *different* track than the previous entry, the newer
///   track supersedes older pending artwork/lyrics so stale data is never mixed with a new track.
/// - Otherwise, the incoming snapshot preserves any pending `artwork_changed` / `lyrics_update`
///   from the entry it coalesces with when the queue is at capacity.
pub fn push_coalesced_snapshot(
    queue: &mut std::collections::VecDeque<MediaSnapshot>,
    max_len: usize,
    mut incoming: MediaSnapshot,
) {
    let cap = max_len.max(1);
    if queue.len() < cap {
        queue.push_back(incoming);
        return;
    }

    let Some(dropped) = queue.pop_front() else {
        queue.push_back(incoming);
        return;
    };

    let same_track = match (&dropped.track, &incoming.track) {
        (Some(a), Some(b)) => {
            a.title.eq_ignore_ascii_case(&b.title) && a.artist.eq_ignore_ascii_case(&b.artist)
        }
        (None, None) => true,
        _ => false,
    };

    if same_track {
        if !incoming.artwork_changed && dropped.artwork_changed {
            incoming.artwork_changed = true;
            incoming.artwork_bgra = dropped.artwork_bgra;
            incoming.sharp_artwork_bgra = dropped.sharp_artwork_bgra;
        }
        if matches!(incoming.lyrics_update, LyricsUpdate::Unchanged)
            && !matches!(dropped.lyrics_update, LyricsUpdate::Unchanged)
        {
            incoming.lyrics_update = dropped.lyrics_update;
        }
    }

    queue.push_back(incoming);
}

#[cfg(windows)]
pub mod smtc {
    use std::collections::VecDeque;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Condvar, Mutex};
    use std::thread::{self, JoinHandle};
    use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

    use windows::Foundation::TypedEventHandler;
    use windows::Media::Control::{
        GlobalSystemMediaTransportControlsSession,
        GlobalSystemMediaTransportControlsSessionManager,
        GlobalSystemMediaTransportControlsSessionPlaybackStatus,
    };
    use windows::Storage::Streams::{DataReader, IRandomAccessStreamReference};
    use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
    use windows::Win32::Graphics::Imaging::{
        CLSID_WICImagingFactory, GUID_WICPixelFormat32bppRGBA, IWICImagingFactory,
        WICBitmapDitherTypeNone, WICBitmapPaletteTypeCustom, WICDecodeMetadataCacheOnLoad,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
        COINIT_MULTITHREADED,
    };
    use windows::Win32::System::WinRT::{RoInitialize, RoUninitialize, RO_INIT_MULTITHREADED};
    use windows::Win32::UI::WindowsAndMessaging::PostMessageW;

    use crate::backdrop;
    use crate::lyrics::{self, CacheLookup, LyricsCache};

    use super::{LyricsUpdate, MediaSnapshot, TrackInfo};

    /// Windows FILETIME epoch offset to Unix epoch in 100-nanosecond ticks.
    const FILETIME_UNIX_DIFF_TICKS: i64 = 116_444_736_000_000_000;
    /// Maximum album artwork thumbnail size we will read into RAM (8 MB).
    const MAX_THUMBNAIL_BYTES: u64 = 8 * 1024 * 1024;
    /// Maximum bounded queue depth between worker and UI thread.
    const MAX_PENDING_SNAPSHOTS: usize = 4;

    /// Handle for cleanly shutting down the background SMTC/LRCLIB/WIC worker thread.
    pub struct MediaWorker {
        stop: Arc<AtomicBool>,
        wake: Arc<(Mutex<bool>, Condvar)>,
        handle: Option<JoinHandle<()>>,
    }

    impl MediaWorker {
        pub fn stop(mut self) {
            self.stop.store(true, Ordering::Release);
            {
                let (lock, cvar) = &*self.wake;
                let mut dirty = lock.lock().unwrap_or_else(|e| e.into_inner());
                *dirty = true;
                cvar.notify_all();
            }
            if let Some(h) = self.handle.take() {
                let _ = h.join();
            }
        }
    }

    impl Drop for MediaWorker {
        fn drop(&mut self) {
            self.stop.store(true, Ordering::Release);
            let (lock, cvar) = &*self.wake;
            if let Ok(mut dirty) = lock.lock() {
                *dirty = true;
                cvar.notify_all();
            }
            if let Some(h) = self.handle.take() {
                let _ = h.join();
            }
        }
    }

    /// Reads the current session snapshot from Windows SMTC (Spotify, Apple Music, browsers, etc.).
    pub fn current_track() -> windows::core::Result<Option<TrackInfo>> {
        let manager = GlobalSystemMediaTransportControlsSessionManager::RequestAsync()?.get()?;
        let Some(session) = manager.GetCurrentSession().ok() else {
            return Ok(None);
        };
        read_session_track(&session).map(|pair| pair.map(|(t, _)| t))
    }

    /// Spawns the dedicated MTA background worker thread for SMTC, WIC artwork decoding,
    /// blur/fog preparation, and LRCLIB HTTPS fetching.
    pub fn spawn_worker(
        hwnd_raw: isize,
        msg_id: u32,
        blur_radius: usize,
        queue: Arc<Mutex<VecDeque<MediaSnapshot>>>,
    ) -> MediaWorker {
        let stop = Arc::new(AtomicBool::new(false));
        let wake = Arc::new((Mutex::new(true), Condvar::new()));

        let stop_bg = Arc::clone(&stop);
        let wake_bg = Arc::clone(&wake);

        let handle = thread::Builder::new()
            .name("sonic-media-worker".into())
            .spawn(move || {
                worker_main(hwnd_raw, msg_id, blur_radius, queue, stop_bg, wake_bg);
            })
            .expect("failed to spawn sonic-media-worker thread");

        MediaWorker {
            stop,
            wake,
            handle: Some(handle),
        }
    }

    fn signal_wake(wake: &(Mutex<bool>, Condvar)) {
        if let Ok(mut dirty) = wake.0.lock() {
            *dirty = true;
            wake.1.notify_one();
        }
    }

    fn push_snapshot(
        hwnd_raw: isize,
        msg_id: u32,
        queue: &Mutex<VecDeque<MediaSnapshot>>,
        snapshot: MediaSnapshot,
    ) {
        if let Ok(mut q) = queue.lock() {
            super::push_coalesced_snapshot(&mut q, MAX_PENDING_SNAPSHOTS, snapshot);
        }
        unsafe {
            let hwnd = HWND(hwnd_raw as *mut core::ffi::c_void);
            let _ = PostMessageW(hwnd, msg_id, WPARAM(0), LPARAM(0));
        }
    }

    fn worker_main(
        hwnd_raw: isize,
        msg_id: u32,
        blur_radius: usize,
        queue: Arc<Mutex<VecDeque<MediaSnapshot>>>,
        stop: Arc<AtomicBool>,
        wake: Arc<(Mutex<bool>, Condvar)>,
    ) {
        // Initialize WinRT MTA for SMTC and COM MTA for WIC decoding on this worker thread.
        let winrt_ok = unsafe { RoInitialize(RO_INIT_MULTITHREADED).is_ok() };
        let com_ok = if !winrt_ok {
            unsafe { CoInitializeEx(None, COINIT_MULTITHREADED).is_ok() }
        } else {
            false
        };

        let mut cache = LyricsCache::new(lyrics::MAX_CACHED_TRACKS);
        let mut last_track_key = String::new();
        let mut last_is_playing: bool;

        let mut manager: Option<GlobalSystemMediaTransportControlsSessionManager> = None;
        let mut manager_token: Option<i64> = None;

        let mut attached_session_id = String::new();
        let mut attached_session: Option<GlobalSystemMediaTransportControlsSession> = None;
        let mut session_tokens: Option<(i64, i64, i64)> = None;

        while !stop.load(Ordering::Acquire) {
            if manager.is_none() {
                if let Some(mgr) = GlobalSystemMediaTransportControlsSessionManager::RequestAsync()
                    .and_then(|op| op.get())
                    .ok()
                {
                    let wake_cb = Arc::clone(&wake);
                    let handler = TypedEventHandler::new(move |_, _| {
                        signal_wake(&wake_cb);
                        Ok(())
                    });
                    manager_token = mgr.CurrentSessionChanged(&handler).ok().map(|t| t.Value);
                    manager = Some(mgr);
                }
            }

            let session = manager
                .as_ref()
                .and_then(|m| m.GetCurrentSession().ok());

            let session_id = session
                .as_ref()
                .and_then(|s| s.SourceAppUserModelId().ok())
                .map(|s| s.to_string())
                .unwrap_or_default();

            if session_id != attached_session_id {
                detach_session(&attached_session, session_tokens.take());
                attached_session_id = session_id;
                if let Some(ref s) = session {
                    session_tokens = attach_session(s, &wake);
                }
                attached_session = session.clone();
            }

            let read = session.as_ref().and_then(|s| read_session_track(s).ok()).flatten();

            match read {
                Some((track, thumb_ref)) => {
                    let track_key = lyrics::track_cache_key(&track.title, &track.artist);
                    let track_changed = track_key != last_track_key;
                    last_is_playing = track.is_playing;

                    if track_changed {
                        last_track_key = track_key.clone();

                        // Decode thumbnail off the UI thread; missing/failed artwork is non-fatal.
                        let decoded_art = thumb_ref
                            .and_then(|r| read_thumbnail_bytes(&r))
                            .and_then(|bytes| decode_and_blur_artwork(&bytes, blur_radius));
                        let (artwork_bgra, sharp_artwork_bgra) = match decoded_art {
                            Some((blur, sharp)) => (Some(blur), Some(sharp)),
                            None => (None, None),
                        };

                        // Push track + artwork immediately so the overlay updates before HTTPS returns.
                        push_snapshot(
                            hwnd_raw,
                            msg_id,
                            &queue,
                            MediaSnapshot {
                                track: Some(track.clone()),
                                artwork_changed: true,
                                artwork_bgra,
                                sharp_artwork_bgra,
                                lyrics_update: LyricsUpdate::Unchanged,
                            },
                        );

                        // Lookup/fetch synced lyrics on the worker thread.
                        let lyrics_update = match cache.get_lines(&track_key) {
                            CacheLookup::Hit(lines) => LyricsUpdate::Loaded(lines.to_vec()),
                            CacheLookup::Negative => LyricsUpdate::NoneFound,
                            CacheLookup::Miss => {
                                if let Some(lines) =
                                    lyrics::fetch_lrclib(&track.title, &track.artist, track.duration_secs)
                                {
                                    cache.insert_lines(track_key, lines.clone());
                                    LyricsUpdate::Loaded(lines)
                                } else {
                                    cache.insert_negative(track_key);
                                    LyricsUpdate::NoneFound
                                }
                            }
                        };

                        push_snapshot(
                            hwnd_raw,
                            msg_id,
                            &queue,
                            MediaSnapshot {
                                track: Some(track),
                                artwork_changed: false,
                                artwork_bgra: None,
                                sharp_artwork_bgra: None,
                                lyrics_update,
                            },
                        );
                    } else {
                        push_snapshot(
                            hwnd_raw,
                            msg_id,
                            &queue,
                            MediaSnapshot {
                                track: Some(track),
                                artwork_changed: false,
                                artwork_bgra: None,
                                sharp_artwork_bgra: None,
                                lyrics_update: LyricsUpdate::Unchanged,
                            },
                        );
                    }
                }
                None => {
                    last_is_playing = false;
                    if !last_track_key.is_empty() {
                        last_track_key.clear();
                        push_snapshot(
                            hwnd_raw,
                            msg_id,
                            &queue,
                            MediaSnapshot {
                                track: None,
                                artwork_changed: true,
                                artwork_bgra: None,
                                sharp_artwork_bgra: None,
                                lyrics_update: LyricsUpdate::NoneFound,
                            },
                        );
                    }
                }
            }

            // Sleep until an SMTC event wakes us, or a gentle fallback interval (low CPU).
            let timeout = if last_is_playing {
                Duration::from_millis(1500)
            } else {
                Duration::from_millis(3000)
            };

            let (lock, cvar) = &*wake;
            if let Ok(mut dirty) = lock.lock() {
                if !*dirty && !stop.load(Ordering::Acquire) {
                    let (mut guard, _) = cvar.wait_timeout(dirty, timeout).unwrap_or_else(|e| e.into_inner());
                    *guard = false;
                } else {
                    *dirty = false;
                }
            }
        }

        detach_session(&attached_session, session_tokens);
        if let (Some(ref mgr), Some(tok)) = (&manager, manager_token) {
            let _ = mgr.RemoveCurrentSessionChanged(windows::Foundation::EventRegistrationToken {
                Value: tok,
            });
        }

        unsafe {
            if com_ok {
                CoUninitialize();
            }
            if winrt_ok {
                RoUninitialize();
            }
        }
    }

    fn attach_session(
        session: &GlobalSystemMediaTransportControlsSession,
        wake: &Arc<(Mutex<bool>, Condvar)>,
    ) -> Option<(i64, i64, i64)> {
        let w1 = Arc::clone(wake);
        let t1 = session
            .MediaPropertiesChanged(&TypedEventHandler::new(move |_, _| {
                signal_wake(&w1);
                Ok(())
            }))
            .ok()?;

        let w2 = Arc::clone(wake);
        let Ok(t2) = session.PlaybackInfoChanged(&TypedEventHandler::new(move |_, _| {
            signal_wake(&w2);
            Ok(())
        })) else {
            let _ = session.RemoveMediaPropertiesChanged(t1);
            return None;
        };

        let w3 = Arc::clone(wake);
        let Ok(t3) = session.TimelinePropertiesChanged(&TypedEventHandler::new(move |_, _| {
            signal_wake(&w3);
            Ok(())
        })) else {
            let _ = session.RemoveMediaPropertiesChanged(t1);
            let _ = session.RemovePlaybackInfoChanged(t2);
            return None;
        };

        Some((t1.Value, t2.Value, t3.Value))
    }

    fn detach_session(
        session: &Option<GlobalSystemMediaTransportControlsSession>,
        tokens: Option<(i64, i64, i64)>,
    ) {
        if let (Some(s), Some((t1, t2, t3))) = (session, tokens) {
            let _ = s.RemoveMediaPropertiesChanged(windows::Foundation::EventRegistrationToken { Value: t1 });
            let _ = s.RemovePlaybackInfoChanged(windows::Foundation::EventRegistrationToken { Value: t2 });
            let _ = s.RemoveTimelinePropertiesChanged(windows::Foundation::EventRegistrationToken { Value: t3 });
        }
    }

    fn read_session_track(
        session: &GlobalSystemMediaTransportControlsSession,
    ) -> windows::core::Result<Option<(TrackInfo, Option<IRandomAccessStreamReference>)>> {
        let props = session.TryGetMediaPropertiesAsync()?.get()?;
        let title = props.Title().map(|s| s.to_string()).unwrap_or_default();
        if title.trim().is_empty() {
            return Ok(None);
        }
        let artist = props.Artist().map(|s| s.to_string()).unwrap_or_default();
        let album = props.AlbumTitle().map(|s| s.to_string()).unwrap_or_default();
        let thumbnail = props.Thumbnail().ok();

        let playback = session.GetPlaybackInfo()?;
        let is_playing = playback.PlaybackStatus()?
            == GlobalSystemMediaTransportControlsSessionPlaybackStatus::Playing;

        let (duration_secs, position_secs, last_updated) = match session.GetTimelineProperties() {
            Ok(timeline) => {
                let start_ticks = timeline.StartTime().map(|t| t.Duration).unwrap_or(0);
                let end_ticks = timeline.EndTime().map(|t| t.Duration).unwrap_or(0);
                let pos_ticks = timeline.Position().map(|t| t.Duration).unwrap_or(0);

                let dur = ((end_ticks - start_ticks) as f64) / 10_000_000.0;
                let pos = ((pos_ticks - start_ticks) as f64) / 10_000_000.0;

                let now_inst = Instant::now();
                let updated_inst = timeline
                    .LastUpdatedTime()
                    .ok()
                    .and_then(|dt| {
                        let unix_ticks = dt.UniversalTime.checked_sub(FILETIME_UNIX_DIFF_TICKS)?;
                        if unix_ticks < 0 {
                            return None;
                        }
                        let report_secs = (unix_ticks as f64) / 10_000_000.0;
                        let now_secs = SystemTime::now().duration_since(UNIX_EPOCH).ok()?.as_secs_f64();
                        let max_age = super::max_timeline_age_secs(dur);
                        let age = (now_secs - report_secs).clamp(0.0, max_age);
                        now_inst.checked_sub(Duration::from_secs_f64(age))
                    })
                    .unwrap_or(now_inst);

                (dur.max(0.0), pos.max(0.0), updated_inst)
            }
            Err(_) => (0.0, 0.0, Instant::now()),
        };

        Ok(Some((
            TrackInfo {
                title,
                artist,
                album,
                duration_secs,
                position_secs,
                is_playing,
                last_updated,
            },
            thumbnail,
        )))
    }

    fn read_thumbnail_bytes(thumb: &IRandomAccessStreamReference) -> Option<Vec<u8>> {
        let stream = thumb.OpenReadAsync().ok()?.get().ok()?;
        let size = stream.Size().ok()?;
        if size == 0 || size > MAX_THUMBNAIL_BYTES {
            return None;
        }
        let len = size as usize;
        let reader = DataReader::CreateDataReader(&stream).ok()?;
        let loaded = reader.LoadAsync(size as u32).ok()?.get().ok()? as usize;
        if loaded == 0 {
            return None;
        }
        let mut buf = vec![0u8; loaded.min(len)];
        reader.ReadBytes(&mut buf).ok()?;
        Some(buf)
    }

    fn decode_and_blur_artwork(
        encoded_bytes: &[u8],
        blur_radius: usize,
    ) -> Option<((usize, usize, Vec<u8>), (usize, usize, Vec<u8>))> {
        unsafe {
            let factory: IWICImagingFactory =
                CoCreateInstance(&CLSID_WICImagingFactory, None, CLSCTX_INPROC_SERVER).ok()?;
            let stream = factory.CreateStream().ok()?;
            stream.InitializeFromMemory(encoded_bytes).ok()?;

            let decoder = factory
                .CreateDecoderFromStream(&stream, core::ptr::null(), WICDecodeMetadataCacheOnLoad)
                .ok()?;
            let frame = decoder.GetFrame(0).ok()?;

            let mut width: u32 = 0;
            let mut height: u32 = 0;
            frame.GetSize(&mut width, &mut height).ok()?;
            if width == 0 || height == 0 || width > 8192 || height > 8192 {
                return None;
            }

            let converter = factory.CreateFormatConverter().ok()?;
            converter
                .Initialize(
                    &frame,
                    &GUID_WICPixelFormat32bppRGBA,
                    WICBitmapDitherTypeNone,
                    None,
                    0.0,
                    WICBitmapPaletteTypeCustom,
                )
                .ok()?;

            let stride = width.checked_mul(4)?;
            let total = stride.checked_mul(height)? as usize;
            let mut rgba = vec![0u8; total];
            converter.CopyPixels(core::ptr::null(), stride, &mut rgba).ok()?;

            let blurred = backdrop::make_blurred_backdrop(
                &rgba,
                width as usize,
                height as usize,
                backdrop::MAX_DIMENSION,
                blur_radius,
            )?;
            let sharp = backdrop::make_sharp_backdrop(
                &rgba,
                width as usize,
                height as usize,
                backdrop::MAX_DIMENSION,
            )?;
            let blur_bgra = blurred.to_premultiplied_bgra();
            let sharp_bgra = sharp.to_premultiplied_bgra();
            Some((
                (blurred.width, blurred.height, blur_bgra),
                (sharp.width, sharp.height, sharp_bgra),
            ))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::VecDeque;
    use std::time::Duration;

    fn sample_track(title: &str, artist: &str, pos: f64, dur: f64, playing: bool) -> TrackInfo {
        TrackInfo {
            title: title.to_string(),
            artist: artist.to_string(),
            album: String::new(),
            duration_secs: dur,
            position_secs: pos,
            is_playing: playing,
            last_updated: Instant::now(),
        }
    }

    #[test]
    fn max_timeline_age_does_not_freeze_long_tracks_at_60s() {
        assert!((max_timeline_age_secs(240.0) - 300.0).abs() < 1e-6);
        assert!((max_timeline_age_secs(0.0) - 3600.0).abs() < 1e-6);
        assert!((max_timeline_age_secs(f64::NAN) - 3600.0).abs() < 1e-6);

        let now = Instant::now();
        let mut t = sample_track("Long Song", "Artist", 0.0, 240.0, true);
        t.last_updated = now.checked_sub(Duration::from_secs(90)).unwrap();
        assert!((t.extrapolated_position(now) - 90.0).abs() < 0.01);
        t.last_updated = now.checked_sub(Duration::from_secs(500)).unwrap();
        assert!((t.extrapolated_position(now) - 240.0).abs() < 0.01);
    }

    #[test]
    fn coalesced_queue_preserves_artwork_and_lyrics_for_same_track() {
        let mut q = VecDeque::new();
        let track = sample_track("Song", "Artist", 1.0, 200.0, true);

        push_coalesced_snapshot(
            &mut q,
            2,
            MediaSnapshot {
                track: Some(track.clone()),
                artwork_changed: true,
                artwork_bgra: Some((1, 1, vec![1, 2, 3, 255])),
                sharp_artwork_bgra: Some((1, 1, vec![4, 5, 6, 255])),
                lyrics_update: LyricsUpdate::Unchanged,
            },
        );
        push_coalesced_snapshot(
            &mut q,
            2,
            MediaSnapshot {
                track: Some(track.clone()),
                artwork_changed: false,
                artwork_bgra: None,
                sharp_artwork_bgra: None,
                lyrics_update: LyricsUpdate::Loaded(vec![LyricLine {
                    start_secs: 0.0,
                    end_secs: 2.0,
                    text: "Hello".into(),
                    words: Vec::new(),
                }]),
            },
        );
        // Queue is full (len == 2). Incoming periodic tick must preserve artwork from dropped front.
        push_coalesced_snapshot(
            &mut q,
            2,
            MediaSnapshot {
                track: Some(track.clone()),
                artwork_changed: false,
                artwork_bgra: None,
                sharp_artwork_bgra: None,
                lyrics_update: LyricsUpdate::Unchanged,
            },
        );

        assert_eq!(q.len(), 2);
        let merged = q.back().unwrap();
        assert!(merged.artwork_changed);
        assert_eq!(merged.artwork_bgra.as_ref().unwrap().2, vec![1, 2, 3, 255]);
        assert_eq!(merged.sharp_artwork_bgra.as_ref().unwrap().2, vec![4, 5, 6, 255]);

        // Another periodic tick preserves Loaded lyrics from front.
        push_coalesced_snapshot(
            &mut q,
            2,
            MediaSnapshot {
                track: Some(track),
                artwork_changed: false,
                artwork_bgra: None,
                sharp_artwork_bgra: None,
                lyrics_update: LyricsUpdate::Unchanged,
            },
        );
        assert_eq!(q.len(), 2);
        assert!(matches!(q.back().unwrap().lyrics_update, LyricsUpdate::Loaded(_)));
    }

    #[test]
    fn coalesced_queue_does_not_leak_old_track_deltas_onto_new_track() {
        let mut q = VecDeque::new();
        push_coalesced_snapshot(
            &mut q,
            1,
            MediaSnapshot {
                track: Some(sample_track("Old", "A", 0.0, 100.0, true)),
                artwork_changed: true,
                artwork_bgra: Some((1, 1, vec![9, 9, 9, 255])),
                sharp_artwork_bgra: Some((1, 1, vec![8, 8, 8, 255])),
                lyrics_update: LyricsUpdate::Loaded(vec![]),
            },
        );
        push_coalesced_snapshot(
            &mut q,
            1,
            MediaSnapshot {
                track: Some(sample_track("New", "B", 0.0, 100.0, true)),
                artwork_changed: false,
                artwork_bgra: None,
                sharp_artwork_bgra: None,
                lyrics_update: LyricsUpdate::Unchanged,
            },
        );
        let back = q.back().unwrap();
        assert!(!back.artwork_changed);
        assert!(back.sharp_artwork_bgra.is_none());
        assert!(matches!(back.lyrics_update, LyricsUpdate::Unchanged));
    }
}
