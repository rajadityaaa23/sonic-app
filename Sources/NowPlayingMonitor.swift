import AppKit
import Combine

enum Artwork {
    case url(URL)
    case data(Data)
}

/// Talks to Spotify / Music over AppleScript. Use only from `queue`: NSAppleScript is not thread-safe.
final class PlayerProbe {
    let queue = DispatchQueue(label: "sonic.applescript")
    // Spotify reports duration in milliseconds, Music in seconds. Replies use whole milliseconds so they
    // never contain a locale-dependent decimal separator.
    private let players = [
        (bundleID: "com.spotify.client", app: "Spotify", durationMS: "(duration of current track)"),
        (bundleID: "com.apple.Music", app: "Music", durationMS: "(((duration of current track) * 1000) as integer)"),
    ]
    // ASCII "unit separator": unlike a tab, it cannot appear in a track title.
    private static let fieldSeparator = "\u{1F}"
    private var compiled: [String: NSAppleScript] = [:]
    private var lastErrors: [String: String] = [:]
    private(set) var chromeJSDisabled = false
    private var lastYouTubeArtworkURL: URL?

    private static let allowedArtworkHosts: Set<String> = [
        "i.ytimg.com",
        "lh3.googleusercontent.com",
        "yt3.ggpht.com",
    ]

    /// The playing player's state, or failing that a paused one's.
    func sample() -> Sample? {
        var samples = players.filter { isRunning($0.bundleID) }.compactMap(sample)
        if isRunning(Player.youtube.bundleID), let yt = sampleChromeYouTube() {
            samples.append(yt)
        } else if !isRunning(Player.youtube.bundleID) {
            chromeJSDisabled = false
            lastYouTubeArtworkURL = nil
        }
        return samples.first(where: \.isPlaying) ?? samples.first
    }

    /// Reads the active or first YouTube / YouTube Music tab in Google Chrome via AppleScript.
    /// No browser extension required. For live `<video>` timestamps, Chrome requires the one-time toggle:
    /// View › Developer › Allow JavaScript from Apple Events.
    private func sampleChromeYouTube() -> Sample? {
        let js = #"""
        (() => {
          const p = location.pathname || "";
          if (p.startsWith("/shorts/")) return "";
          if (location.hostname === "www.youtube.com" && !p.startsWith("/watch")) return "";
          if (document.querySelector(".ad-showing, .ad-interrupting")) return "";
          const vids = Array.from(document.querySelectorAll("video"));
          const v = vids.find(x => !x.paused && x.readyState >= 1) || vids[0];
          if (!v || !Number.isFinite(v.duration) || v.duration <= 0) return "";
          const meta = navigator.mediaSession && navigator.mediaSession.metadata;
          const h1 = document.querySelector("h1.ytd-watch-metadata yt-formatted-string, h1.title yt-formatted-string");
          const rawTitle = (meta && meta.title) || (h1 && h1.textContent) || document.title.replace(/\s*-\s*YouTube(\s+Music)?$/i, "");
          const artist = (meta && meta.artist) || "";
          const chEl = document.querySelector("#owner #channel-name a, ytd-channel-name a, ytmusic-player-bar .byline a");
          const channel = chEl ? chEl.textContent : "";
          let art = "";
          if (meta && Array.isArray(meta.artwork) && meta.artwork.length) {
            const best = meta.artwork.slice().sort((a, b) => {
              const area = i => { const m = String(i.sizes || "").match(/(\d+)x(\d+)/); return m ? (+m[1]) * (+m[2]) : 0; };
              return area(b) - area(a);
            })[0];
            if (best && best.src && best.src.startsWith("https://")) art = best.src;
          }
          if (!art) {
            const vid = new URLSearchParams(location.search).get("v");
            if (vid) art = "https://i.ytimg.com/vi/" + vid + "/hqdefault.jpg";
          }
          const sep = "\u001f";
          return [
            location.hostname,
            String(rawTitle || "").trim(),
            String(artist || "").trim(),
            String(channel || "").trim(),
            Math.round(v.duration * 1000),
            Math.round(Math.max(0, v.currentTime) * 1000),
            (!v.paused && !v.ended) ? "true" : "false",
            art
          ].join(sep);
        })()
        """#
        let escapedJS = js
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        let script = """
            if application "Google Chrome" is not running then return ""
            with timeout of 2 seconds
                tell application "Google Chrome"
                    if (count of windows) is 0 then return ""
                    set targetTab to missing value
                    set activeT to active tab of front window
                    set activeURL to URL of activeT
                    if activeURL contains "music.youtube.com" or activeURL contains "youtube.com/watch" then
                        set targetTab to activeT
                    else
                        repeat with w in windows
                            repeat with t in tabs of w
                                set u to URL of t
                                if u contains "music.youtube.com" or u contains "youtube.com/watch" then
                                    set targetTab to t
                                    exit repeat
                                end if
                            end repeat
                            if targetTab is not missing value then exit repeat
                        end repeat
                    end if
                    if targetTab is missing value then return ""
                    return execute targetTab javascript "\(escapedJS)"
                end tell
            end timeout
            """
        let before = Date()
        let reply = run("sample-ChromeYouTube", script)?.stringValue ?? ""
        let after = Date()
        if let err = lastErrors["sample-ChromeYouTube"] {
            chromeJSDisabled = err.hasPrefix("12:") || err.localizedCaseInsensitiveContains("JavaScript through AppleScript is turned off")
        } else {
            chromeJSDisabled = false
        }
        let sampledAt = before.addingTimeInterval(after.timeIntervalSince(before) / 2)
        guard let parsed = Self.parseChromeReply(reply, sampledAt: sampledAt) else { return nil }
        lastYouTubeArtworkURL = parsed.artworkURL
        return parsed.sample
    }

    static func validatedYouTubeArtworkURL(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              allowedArtworkHosts.contains(host) else {
            return nil
        }
        return url
    }

    static func parseChromeReply(_ reply: String, sampledAt: Date) -> (sample: Sample, artworkURL: URL?)? {
        let fields = reply.components(separatedBy: fieldSeparator)
        guard fields.count == 8,
              let durationMS = Double(fields[4]), durationMS > 0,
              let positionMS = Double(fields[5]), positionMS >= 0 else {
            return nil
        }
        let cleaned = YouTubeMetadata.clean(rawTitle: fields[1], artist: fields[2], channel: fields[3], site: fields[0])
        guard !cleaned.title.isEmpty else { return nil }
        let sample = Sample(
            player: Player.youtube.rawValue,
            track: Track(title: cleaned.title, artist: cleaned.artist, duration: durationMS / 1000),
            position: min(positionMS, durationMS) / 1000,
            isPlaying: fields[6] == "true",
            sampledAt: sampledAt
        )
        return (sample, validatedYouTubeArtworkURL(fields[7]))
    }

    /// Checks whether Google Chrome allows JavaScript execution via AppleScript without scanning video DOM.
    /// Returns `false` when Chrome has no open windows (cannot be verified without a tab) or JS is disabled.
    static func checkChromeJSEnabled() -> Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Player.youtube.bundleID).isEmpty else {
            return false
        }
        let script = NSAppleScript(source: """
            tell application "Google Chrome"
                if (count of windows) is 0 then return "no-window"
                return execute active tab of front window javascript "1"
            end tell
            """)
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error).stringValue
        guard error == nil else { return false }
        return result != "no-window"
    }

    /// Runs a detailed diagnostic probe for YouTube / YouTube Music in Google Chrome.
    /// Safe to call from a background queue; never modifies Chrome state or activates it.
    static func inspectChromeForYouTube() -> YouTubeProbeSnapshot {
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Player.youtube.bundleID) != nil
        guard installed else {
            return YouTubeProbeSnapshot(installed: false, running: false, automation: .unknown, checkedAt: Date())
        }
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: Player.youtube.bundleID).isEmpty
        guard running else {
            return YouTubeProbeSnapshot(installed: true, running: false, automation: .unknown, checkedAt: Date())
        }

        let automation: PlayerAccess
        if let desc = NSAppleEventDescriptor(bundleIdentifier: Player.youtube.bundleID).aeDesc {
            switch AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, false) {
            case noErr: automation = .allowed
            case -1743: automation = .denied
            case -1744: automation = .notAsked
            default: automation = .unknown
            }
        } else {
            automation = .unknown
        }

        guard automation == .allowed else {
            return YouTubeProbeSnapshot(
                installed: true,
                running: true,
                automation: automation,
                checkedAt: Date()
            )
        }

        // First locate window count and any YouTube / YouTube Music tab without running JS yet.
        // Mirrors sampleChromeYouTube(): prefers music.youtube.com or youtube.com/watch over /shorts/.
        let tabScript = NSAppleScript(source: """
            with timeout of 2 seconds
                tell application "Google Chrome"
                    set winCount to count of windows
                    if winCount is 0 then return "NO_WINDOWS"
                    set sep to (ASCII character 31)
                    set activeT to active tab of front window
                    set activeURL to URL of activeT
                    if activeURL contains "music.youtube.com" or activeURL contains "youtube.com/watch" then
                        return "TAB" & sep & winCount & sep & activeURL
                    end if
                    repeat with w in windows
                        repeat with t in tabs of w
                            set u to URL of t
                            if u contains "music.youtube.com" or u contains "youtube.com/watch" then
                                return "TAB" & sep & winCount & sep & u
                            end if
                        end repeat
                    end repeat
                    if activeURL contains "youtube.com/shorts" then
                        return "SHORTS" & sep & winCount & sep & activeURL
                    end if
                    repeat with w in windows
                        repeat with t in tabs of w
                            set u to URL of t
                            if u contains "youtube.com/shorts" then
                                return "SHORTS" & sep & winCount & sep & u
                            end if
                        end repeat
                    end repeat
                    return "NO_TAB" & sep & winCount & sep & activeURL
                end tell
            end timeout
            """)
        var tabErr: NSDictionary?
        let tabReply = tabScript?.executeAndReturnError(&tabErr).stringValue ?? ""
        if let tabErr {
            let code = tabErr[NSAppleScript.errorNumber] ?? "?"
            let msg = tabErr[NSAppleScript.errorMessage] ?? "unknown error"
            return YouTubeProbeSnapshot(
                installed: true,
                running: true,
                automation: automation,
                windowCount: 0,
                rawError: "\(code): \(msg)",
                checkedAt: Date()
            )
        }

        if tabReply == "NO_WINDOWS" {
            return YouTubeProbeSnapshot(
                installed: true,
                running: true,
                automation: automation,
                windowCount: 0,
                checkedAt: Date()
            )
        }

        let tabParts = tabReply.components(separatedBy: fieldSeparator)
        let tabKind = tabParts.first ?? "NO_TAB"
        let hasYouTubeTab = tabKind == "TAB" || tabKind == "SHORTS"
        let windowCount = tabParts.count > 1 ? max(1, Int(tabParts[1]) ?? 1) : 1
        let matchedURL = tabParts.count > 2 ? tabParts[2] : ""

        // Verify JavaScript from Apple Events against a real tab (preferring watch/music over Shorts).
        let jsProbe = #"""
        (() => {
          const p = location.pathname || "";
          const h = location.hostname || "";
          const ad = !!document.querySelector(".ad-showing, .ad-interrupting");
          const vids = Array.from(document.querySelectorAll("video"));
          const v = vids.find(x => !x.paused && x.readyState >= 1) || vids[0];
          const meta = navigator.mediaSession && navigator.mediaSession.metadata;
          const h1 = document.querySelector("h1.ytd-watch-metadata yt-formatted-string, h1.title yt-formatted-string");
          const rawTitle = (meta && meta.title) || (h1 && h1.textContent) || document.title.replace(/\s*-\s*YouTube(\s+Music)?$/i, "");
          const artist = (meta && meta.artist) || "";
          const chEl = document.querySelector("#owner #channel-name a, ytd-channel-name a, ytmusic-player-bar .byline a");
          const channel = chEl ? chEl.textContent : "";
          const sep = "\u001f";
          return [
            h,
            p,
            ad ? "true" : "false",
            v && Number.isFinite(v.duration) && v.duration > 0 ? Math.round(v.duration * 1000) : 0,
            v && Number.isFinite(v.currentTime) ? Math.round(Math.max(0, v.currentTime) * 1000) : 0,
            v && !v.paused && !v.ended ? "true" : "false",
            String(rawTitle || "").trim(),
            String(artist || "").trim(),
            String(channel || "").trim()
          ].join(sep);
        })()
        """#
        let escapedJS = jsProbe
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")

        let jsScriptSource = """
            with timeout of 2 seconds
                tell application "Google Chrome"
                    set activeT to active tab of front window
                    set activeURL to URL of activeT
                    set targetTab to missing value
                    if activeURL contains "music.youtube.com" or activeURL contains "youtube.com/watch" then
                        set targetTab to activeT
                    end if
                    if targetTab is missing value then
                        repeat with w in windows
                            repeat with t in tabs of w
                                set u to URL of t
                                if u contains "music.youtube.com" or u contains "youtube.com/watch" then
                                    set targetTab to t
                                    exit repeat
                                end if
                            end repeat
                            if targetTab is not missing value then exit repeat
                        end repeat
                    end if
                    if targetTab is missing value and activeURL contains "youtube.com/shorts" then
                        set targetTab to activeT
                    end if
                    if targetTab is missing value then
                        repeat with w in windows
                            repeat with t in tabs of w
                                set u to URL of t
                                if u contains "youtube.com/shorts" then
                                    set targetTab to t
                                    exit repeat
                                end if
                            end repeat
                            if targetTab is not missing value then exit repeat
                        end repeat
                    end if
                    if targetTab is missing value then set targetTab to activeT
                    return execute targetTab javascript "\(escapedJS)"
                end tell
            end timeout
            """
        var jsErr: NSDictionary?
        let jsReply = NSAppleScript(source: jsScriptSource)?.executeAndReturnError(&jsErr).stringValue ?? ""
        if let jsErr {
            let code = "\(jsErr[NSAppleScript.errorNumber] ?? "?")"
            let msg = "\(jsErr[NSAppleScript.errorMessage] ?? "unknown error")"
            let jsDisabled = code == "12" || msg.localizedCaseInsensitiveContains("JavaScript through AppleScript is turned off")
            return YouTubeProbeSnapshot(
                installed: true,
                running: true,
                automation: automation,
                windowCount: windowCount,
                chromeJS: jsDisabled ? .disabled : .error,
                tabURL: matchedURL.isEmpty ? nil : matchedURL,
                hasYouTubeTab: hasYouTubeTab,
                rawError: "\(code): \(msg)",
                checkedAt: Date()
            )
        }

        let parts = jsReply.components(separatedBy: fieldSeparator)
        guard parts.count == 9 else {
            return YouTubeProbeSnapshot(
                installed: true,
                running: true,
                automation: automation,
                windowCount: windowCount,
                chromeJS: .enabled,
                tabURL: matchedURL.isEmpty ? nil : matchedURL,
                hasYouTubeTab: hasYouTubeTab,
                checkedAt: Date()
            )
        }

        let host = parts[0]
        let path = parts[1]
        let isAd = parts[2] == "true"
        let durationMS = Double(parts[3]) ?? 0
        let positionMS = Double(parts[4]) ?? 0
        let isPlaying = parts[5] == "true"
        let cleaned = YouTubeMetadata.clean(rawTitle: parts[6], artist: parts[7], channel: parts[8], site: host)

        return YouTubeProbeSnapshot(
            installed: true,
            running: true,
            automation: automation,
            windowCount: windowCount,
            chromeJS: .enabled,
            tabURL: matchedURL.isEmpty ? nil : matchedURL,
            hasYouTubeTab: hasYouTubeTab,
            isShorts: path.hasPrefix("/shorts/"),
            isAdPlaying: isAd,
            trackTitle: cleaned.title.isEmpty ? nil : cleaned.title,
            trackArtist: cleaned.artist.isEmpty ? nil : cleaned.artist,
            duration: durationMS / 1000,
            position: positionMS / 1000,
            isPlaying: isPlaying,
            checkedAt: Date()
        )
    }

    private func sample(_ player: (bundleID: String, app: String, durationMS: String)) -> Sample? {
        let before = Date()
        // The "is running" guard stops `tell` from relaunching a player that quit a moment ago, and the
        // timeout stops a hung player from freezing the lyrics for AppleScript's default two minutes.
        let reply = run("sample-\(player.app)", """
            if application "\(player.app)" is not running then return ""
            set sep to (ASCII character 31)
            with timeout of 2 seconds
                tell application "\(player.app)"
                    if player state is stopped then return ""
                    return (name of current track) & sep & (artist of current track) & sep & \(player.durationMS) & sep & ¬
                        (((player position) * 1000) as integer) & sep & (player state is playing)
                end tell
            end timeout
            """)?.stringValue ?? ""
        let after = Date()
        let fields = reply.components(separatedBy: Self.fieldSeparator)
        guard fields.count == 5, let durationMS = Double(fields[2]), let positionMS = Double(fields[3]) else { return nil }
        // Timestamp the sample at the middle of the round trip: the player answered somewhere in between.
        let sampledAt = before.addingTimeInterval(after.timeIntervalSince(before) / 2)
        return Sample(player: player.app, track: Track(title: fields[0], artist: fields[1], duration: durationMS / 1000),
                      position: positionMS / 1000, isPlaying: fields[4] == "true", sampledAt: sampledAt)
    }

    func artwork(player: String) -> Artwork? {
        switch player {
        case "Spotify":
            let reply = run("artwork-Spotify", """
                if application "Spotify" is not running then return ""
                with timeout of 2 seconds
                    tell application "Spotify" to return artwork url of current track
                end timeout
                """)
            return reply?.stringValue.flatMap(URL.init(string:)).map(Artwork.url)
        case "Music":
            let reply = run("artwork-Music", """
                if application "Music" is not running then return ""
                with timeout of 5 seconds
                    tell application "Music"
                        if (count of artworks of current track) is 0 then return ""
                        return raw data of artwork 1 of current track
                    end tell
                end timeout
                """)
            return reply.flatMap { $0.data.isEmpty ? nil : Artwork.data($0.data) }
        case "YouTube":
            return lastYouTubeArtworkURL.map(Artwork.url)
        default:
            return nil
        }
    }

    func seek(player: String, to seconds: Double) {
        let target = max(0, seconds)
        switch player {
        case "Spotify":
            _ = runDynamic("seek-Spotify", """
                if application "Spotify" is not running then return
                with timeout of 2 seconds
                    tell application "Spotify" to set player position to \(String(format: "%.3f", target))
                end timeout
                """)
        case "Music":
            _ = runDynamic("seek-Music", """
                if application "Music" is not running then return
                with timeout of 2 seconds
                    tell application "Music" to set player position to \(String(format: "%.3f", target))
                end timeout
                """)
        default:
            break
        }
    }

    /// Best-effort lookahead for the next track in Apple Music's current playlist.
    /// Spotify's AppleScript dictionary does not expose the upcoming queue.
    func peekNextTrack(player: String) -> (track: Track, artwork: Artwork?)? {
        guard player == "Music" else { return nil }
        let sep = Self.fieldSeparator
        let reply = run("next-Music", """
            if application "Music" is not running then return ""
            set sep to (ASCII character 31)
            with timeout of 2 seconds
                tell application "Music"
                    if player state is stopped then return ""
                    set curPlaylist to current playlist
                    set nextIdx to (index of current track) + 1
                    if nextIdx > (count of tracks of curPlaylist) then return ""
                    set nt to track nextIdx of curPlaylist
                    return (name of nt) & sep & (artist of nt) & sep & (((duration of nt) * 1000) as integer)
                end tell
            end timeout
            """)?.stringValue ?? ""
        let fields = reply.components(separatedBy: sep)
        guard fields.count == 3, let durationMS = Double(fields[2]), durationMS > 0, !fields[0].isEmpty else {
            return nil
        }
        let nextTrack = Track(title: fields[0], artist: fields[1], duration: durationMS / 1000)
        let artReply = run("next-art-Music", """
            if application "Music" is not running then return ""
            with timeout of 3 seconds
                tell application "Music"
                    set curPlaylist to current playlist
                    set nextIdx to (index of current track) + 1
                    if nextIdx > (count of tracks of curPlaylist) then return ""
                    set nt to track nextIdx of curPlaylist
                    if (count of artworks of nt) is 0 then return ""
                    return raw data of artwork 1 of nt
                end tell
            end timeout
            """)
        let art = artReply.flatMap { $0.data.isEmpty ? nil : Artwork.data($0.data) }
        return (nextTrack, art)
    }

    private func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Scripts with dynamic parameters (like seek position) must not be cached by key,
    /// otherwise subsequent calls would re-execute the first compiled value.
    private func runDynamic(_ key: String, _ source: String) -> NSAppleEventDescriptor? {
        let script = NSAppleScript(source: source)
        var error: NSDictionary?
        let reply = script?.executeAndReturnError(&error)
        let message = error.map { "\($0[NSAppleScript.errorNumber] ?? "?"): \($0[NSAppleScript.errorMessage] ?? "unknown error")" }
        if let message, message != lastErrors[key] {
            let hint = message.hasPrefix("-1743") ? " Allow Sonic under System Settings > Privacy & Security > Automation." : ""
            log("player query failed (\(message)).\(hint)")
        }
        lastErrors[key] = message
        return reply
    }

    /// Scripts are compiled lazily and only for a running player: one naming an app that is not installed fails to compile.
    private func run(_ key: String, _ source: String) -> NSAppleEventDescriptor? {
        let script = compiled[key] ?? NSAppleScript(source: source)
        compiled[key] = script
        var error: NSDictionary?
        let reply = script?.executeAndReturnError(&error)
        let message = error.map { "\($0[NSAppleScript.errorNumber] ?? "?"): \($0[NSAppleScript.errorMessage] ?? "unknown error")" }
        // Log each script's error once per streak, not twice a second.
        if let message, message != lastErrors[key] {
            let hint = message.hasPrefix("-1743") ? " Allow Sonic under System Settings > Privacy & Security > Automation." : ""
            log("player query failed (\(message)).\(hint)")
        }
        lastErrors[key] = message
        return reply
    }
}

/// Polls the players and keeps a playback anchor that the overlay extrapolates from every frame.
final class NowPlayingMonitor: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var isPlaying = false
    /// Best-effort lookahead of the upcoming track (populated when the player exposes its queue, e.g. Apple Music).
    @Published private(set) var nextTrack: (track: Track, artwork: Artwork?)?
    private(set) var anchor = Anchor.idle
    private(set) var player: String?
    let probe = PlayerProbe()
    private var timer: Timer?
    private var pollInFlight = false
    private var lastPeekedForTrack: Track?
    private var peekInFlight = false
    private var lastSeekAt: Date = .distantPast

    func seek(to seconds: Double) {
        guard let currentTrack = track, let player else { return }
        let clamped = min(max(0, seconds), max(0, currentTrack.duration))
        let now = Date()
        lastSeekAt = now
        anchor = Anchor(position: clamped, date: now, rate: isPlaying ? 1 : 0)
        probe.queue.async { [probe] in
            probe.seek(player: player, to: clamped)
        }
    }

    func start() {
        let timer = Timer(timeInterval: Timing.pollInterval, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    private func poll() {
        // A player that stops answering must not queue up a backlog of queries.
        guard !pollInFlight else { return }
        pollInFlight = true
        probe.queue.async { [weak self, probe] in
            let sample = probe.sample()
            DispatchQueue.main.async {
                self?.pollInFlight = false
                self?.apply(sample)
            }
        }
    }

    private func apply(_ sample: Sample?) {
        guard let sample else {
            if track != nil {
                log("nothing playing")
                track = nil
                player = nil
                anchor = .idle
            }
            if isPlaying { isPlaying = false }
            return
        }
        let sameTrack = track == sample.track
        if !sameTrack {
            log("now playing (\(sample.player)): \(sample.track.artist) — \(sample.track.title) (\(Int(sample.track.duration))s)")
            player = sample.player
            track = sample.track
            nextTrack = nil
            lastPeekedForTrack = nil
        }
        if isPlaying != sample.isPlaying { isPlaying = sample.isPlaying }
        // Ignore stale in-flight poll samples taken before the user's most recent seek so the slider doesn't snap back.
        if sameTrack && sample.sampledAt < lastSeekAt {
            return
        }
        let fresh = Anchor(position: sample.position, date: sample.sampledAt, rate: sample.isPlaying ? 1 : 0)
        let now = Date()
        let predicted = anchor.position(at: now)
        let measured = fresh.position(at: now)
        let drift = measured - predicted
        if !sameTrack || fresh.rate != anchor.rate || abs(drift) > Timing.resyncThreshold {
            // Track change, pause/play toggle, or real seek: snap immediately.
            anchor = fresh
        } else if abs(drift) > Timing.softResyncThreshold {
            // Gentle phase-locked correction (35% blend per poll) eliminates steady drift with zero visible jump.
            anchor = Anchor(position: predicted + drift * 0.35, date: now, rate: fresh.rate)
        }

        // Pre-peek the upcoming song once playback has settled past 3s (or within 25s of the end).
        if sample.isPlaying, lastPeekedForTrack != sample.track, !peekInFlight,
           sample.position >= 3.0 || (sample.track.duration > 0 && sample.track.duration - sample.position <= 25.0) {
            lastPeekedForTrack = sample.track
            peekInFlight = true
            let activePlayer = sample.player
            let activeTrack = sample.track
            probe.queue.async { [weak self, probe] in
                let upcoming = probe.peekNextTrack(player: activePlayer)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.peekInFlight = false
                    if self.track == activeTrack {
                        self.nextTrack = upcoming
                    }
                }
            }
        }
    }
}
