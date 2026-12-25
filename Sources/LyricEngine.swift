import Combine
import Foundation

/// Owns the lyrics for the current track and answers "where are we in the song" for every frame.
final class LyricEngine: ObservableObject {
    static let lyricDelayStep = 1.0
    static let lyricDelayLimit = 20.0

    @Published private(set) var lyrics: TimedLyrics?
    /// True from a track change until its lyrics lookup finishes, so the UI can tell "looking" from "none found".
    @Published private(set) var isFetching = false
    /// Seconds the lyrics are held back for the current song only (negative = earlier). Not saved.
    @Published private(set) var lyricDelay = 0.0
    private var delayedTrack: Track?
    let monitor: NowPlayingMonitor
    private let settings: AppSettings
    private let provider = LyricsProvider()
    private var trackObserver: AnyCancellable?
    private var nextTrackObserver: AnyCancellable?
    private var fetchTask: Task<Void, Never>?
    private var prefetchTask: Task<Void, Never>?
    private var memoryCache: [Track: TimedLyrics] = [:]
    private var memoryOrder: [Track] = []
    private static let maxMemoryCache = 8

    init(monitor: NowPlayingMonitor, settings: AppSettings) {
        self.monitor = monitor
        self.settings = settings
        trackObserver = monitor.$track.removeDuplicates().sink { [weak self] in self?.load($0) }
        nextTrackObserver = monitor.$nextTrack.sink { [weak self] upcoming in
            guard let upcoming else { return }
            self?.prefetchNext(upcoming.track)
        }
    }

    /// Seeks the active player to `seconds` and immediately updates the playback anchor.
    func seek(to seconds: Double) {
        monitor.seek(to: seconds)
    }

    /// Pre-loads the next song's lyrics into memory and disk cache so song switches show lyrics with zero delay.
    func prefetchNext(_ track: Track) {
        if memoryCache[track] != nil { return }
        prefetchTask?.cancel()
        prefetchTask = Task { @MainActor [weak self, provider] in
            guard let found = await provider.prefetch(for: track), !Task.isCancelled, let self else { return }
            WordVisuals.shared.prepare(words: found.words.map(\.text))
            self.remember(found, for: track)
            log("lyrics: prefetched next track \(track.artist) — \(track.title) (\(found.words.count) words)")
        }
    }

    private func remember(_ found: TimedLyrics, for track: Track) {
        memoryCache[track] = found
        memoryOrder.removeAll { $0 == track }
        memoryOrder.append(track)
        while memoryOrder.count > Self.maxMemoryCache {
            let evicted = memoryOrder.removeFirst()
            memoryCache[evicted] = nil
        }
    }

    /// Song position for a frame drawn at `date`: the display lead, the user's standing sync offset,
    /// and this song's own nudge.
    func position(at date: Date) -> Double {
        monitor.anchor.position(at: date) + Timing.displayLead + settings.syncOffset - lyricDelay
    }

    /// Moves this song's lyrics later (positive) or earlier (negative), within ±`lyricDelayLimit`.
    func shiftLyrics(by seconds: Double) {
        let shifted = min(Self.lyricDelayLimit, max(-Self.lyricDelayLimit, lyricDelay + seconds))
        guard shifted != lyricDelay else { return }
        lyricDelay = shifted
        if settings.extraPerTrackSync, let track = monitor.track {
            settings.setPerTrackSyncOffset(shifted, for: track)
        }
        log(String(format: "lyric timing for this song %+.0fs", shifted))
    }

    func resetLyricDelay() {
        guard lyricDelay != 0 else { return }
        lyricDelay = 0
        if settings.extraPerTrackSync, let track = monitor.track {
            settings.setPerTrackSyncOffset(0, for: track)
        }
        log("lyric timing for this song → default")
    }

    private func load(_ track: Track?) {
        fetchTask?.cancel()
        guard let track else {
            lyrics = nil
            isFetching = false
            return
        }
        // The nudge belongs to one song: restore saved per-track timing when enabled, otherwise reset to 0.
        if delayedTrack != track {
            delayedTrack = track
            let saved = settings.extraPerTrackSync ? settings.perTrackSyncOffset(for: track) : 0
            if lyricDelay != saved { lyricDelay = saved }
        }
        // Instant swap if this song was already prefetched or played recently.
        if let cached = memoryCache[track] {
            lyrics = cached
            isFetching = false
            return
        }
        lyrics = nil
        isFetching = true
        fetchTask = Task { @MainActor [weak self, provider] in
            let raw = await provider.lyrics(for: track)
            // The track may have changed while the request was in flight.
            guard !Task.isCancelled, let self else { return }
            if let raw {
                let (aligned, summary) = LyricsParsing.autoAlign(raw, to: track)
                log("auto-sync: \(summary)")
                WordVisuals.shared.prepare(words: aligned.words.map(\.text))
                self.remember(aligned, for: track)
                self.lyrics = aligned
            } else {
                self.lyrics = nil
            }
            self.isFetching = false
        }
    }
}
