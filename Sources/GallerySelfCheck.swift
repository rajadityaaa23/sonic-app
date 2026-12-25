import AppKit
import Carbon.HIToolbox

/// Checks of the pure logic of the window and of the app shell around it, run as part of `--self-check`.
/// Returns what failed.
func gallerySelfCheck() -> [String] {
    (demoSongChecks() + demoLoopChecks() + pinAndLayoutChecks() + playerChecks() + youtubeGuideChecks() + stillPassChecks()).map { "gallery: " + $0 }
        + shellChecks().map { "shell: " + $0 }
}

private struct Checks {
    private(set) var failures: [String] = []

    mutating func check(_ condition: Bool, _ what: String) {
        if !condition { failures.append(what) }
    }
}

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.0001 }

private func demoSongChecks() -> [String] {
    var checks = Checks()
    let lines = DemoTrack.lyrics.lines
    checks.check(lines.count == 10 && DemoTrack.lines.contains { $0.hasSuffix("?") }, "ten demo lines, one of them a question")
    checks.check(lines.enumerated().allSatisfy { near($1[0].start, 0.8 + 1.75 * Double($0)) }, "demo lines start 1.75 s apart from 0.8 s")
    checks.check(lines.allSatisfy { near(($0.last?.end ?? 0) - $0[0].start, 1.5) }, "every demo line is sung in 1.5 s")
    checks.check(lines.allSatisfy { line in zip(line, line.dropFirst()).allSatisfy { near($0.end, $1.start) } },
                 "demo words follow on without gaps")
    // "Who taught the rain to keep time?": weights 5 8 5 6 4 6 and (4 + 2) × 1.7 = 10.2, total 44.2.
    checks.check(near(lines[4][0].end - lines[4][0].start, 5 * 1.5 / 44.2) && near(lines[4][6].end - lines[4][6].start, 10.2 * 1.5 / 44.2),
                 "demo words are weighted by letters + 2, the last one stretched")
    // A style without history gets its two lines only, so nothing lingers from the line before.
    checks.check(DemoTrack.lyrics(for: .fisheye).lines.map { $0[0].line } == [2, 3]
                 && DemoTrack.lyrics(for: .messages).lines.map { $0[0].line } == [0, 1, 2, 3], "each style is given its own part of the demo song")
    return checks.failures
}

private func demoLoopChecks() -> [String] {
    var checks = Checks()
    let lines = DemoTrack.lyrics.lines
    for style in LyricStyle.allCases {
        let demo = StyleDemo(style: style)
        let first = style.demoFirstLine
        checks.check(first % 2 == 0 && first + 1 < lines.count, "\(style.rawValue) plays a pair of demo lines")
        checks.check(near(demo.window.upperBound - demo.window.lowerBound, 3.95), "\(style.rawValue) loops over 3.95 s")
        checks.check(near(demo.window.lowerBound, lines[first][0].start - 0.2) && near(demo.still, lines[first + 1][0].start + 1.23),
                     "\(style.rawValue) loop starts 0.2 s early and its still is 1.23 s into the second line")
        checks.check(!style.summary.isEmpty && style.palette.count == 4, "\(style.rawValue) has a description and four colours")
    }
    let since = Date(timeIntervalSinceReferenceDate: 1000)
    func at(_ seconds: Double) -> Date { since.addingTimeInterval(seconds) }
    let playing = StyleDemo(style: .ship, playingSince: since)
    checks.check(near(playing.position(at: at(1)), playing.window.lowerBound + 1)
                 && near(playing.position(at: at(3.95 + 1)), playing.window.lowerBound + 1), "a playing demo wraps around its window")
    checks.check(near(playing.opacity(at: at(0.08)), 0.5) && near(playing.opacity(at: at(2)), 1) && near(playing.opacity(at: at(3.95 - 0.12)), 0.5),
                 "the loop fades in over 0.16 s and out over 0.24 s")
    let still = StyleDemo(style: .ship)
    checks.check(near(still.position(at: at(7)), still.still) && still.opacity(at: at(7)) == 1, "a demo that is not playing sits on its still frame")
    return checks.failures
}

private func pinAndLayoutChecks() -> [String] {
    var checks = Checks()
    // Pins: the pure logic only. The setter would write to the real preferences.
    let pins = AppSettings.togglingPin(.web, in: AppSettings.togglingPin(.ship, in: []))
    checks.check(pins == [.ship, .web] && AppSettings.togglingPin(.ship, in: pins) == [.web], "pinning toggles one style in and out")
    checks.check(AppSettings.rawPins(pins) == ["Ship", "Web"] && AppSettings.pins(from: AppSettings.rawPins(pins) + ["No Such Style"]) == pins,
                 "pins round-trip through their stored names, unknown names dropped")
    checks.check(AppSettings.pins(from: []).isEmpty, "nothing is pinned by default")
    let favouriteMenu = AppSettings.menuGroups(favourites: pins, current: .web)
    let otherInUse = AppSettings.menuGroups(favourites: pins, current: .map)
    let plainMenu = AppSettings.menuGroups(favourites: [], current: .ship)
    checks.check(favouriteMenu.map(\.title) == ["Favourites"] && favouriteMenu[0].styles == [.ship, .web]
                 && otherInUse.map(\.title) == ["Favourites", "In Use"] && otherInUse[1].styles == [.map]
                 && plainMenu.map(\.title) == ["Kinetic type", "Motion scenes", "Phone screens"]
                 && plainMenu.flatMap(\.styles) == LyricStyle.allCases,
                 "the menu lists only favourites (and the style in use) when there are any, else every style by category")

    let styles = LyricStyle.allCases
    checks.check(GalleryModel.stepped(from: .ship, by: -1) == styles.last && GalleryModel.stepped(from: styles.last!, by: 1) == .ship
                 && GalleryModel.stepped(from: .fisheye, by: 1) == .visual, "stepping wraps around all the styles")
    // Each category is one unbroken run in gallery order, and the phone screens close it.
    let runs = styles.map(\.category).reduce(into: [String]()) { runs, category in if runs.last != category { runs.append(category) } }
    checks.check(runs == ["Kinetic type", "Motion scenes", "Phone screens"]
                 && styles.filter { $0.category == "Phone screens" }.allSatisfy(\.isPhoneScreen), "categories follow gallery order")
    // Sonic Studio shell geometry & Effects Store filters.
    checks.check(StudioRoute.allCases.count == 6 && StudioLayout.railWidth == 216 && StudioLayout.inspectorWidth == 320,
                 "studio: exposes 6 routes with 216px rail and 320px inspector")
    checks.check(LyricStyle.money.capabilityBadges.contains("Artwork-reactive")
                 && LyricStyle.money.capabilityBadges.contains("Whole song")
                 && LyricStyle.map.capabilityBadges.contains("Map visuals")
                 && LyricStyle.departureBoard.capabilityBadges.contains("Persistent card"),
                 "studio: capability badges reflect style capabilities")
    checks.check(LyricStyle.departureBoard.matches(searchQuery: "split-flap")
                 && LyricStyle.money.matches(capability: .artworkReactive)
                 && !LyricStyle.ship.matches(capability: .mapVisuals),
                 "studio: store search and capability filtering behave accurately")
    checks.check(Diagnostics.galleryViews.contains("effects") && Diagnostics.galleryViews.contains("appearance")
                 && Diagnostics.galleryViews.contains("lockscreen") && Diagnostics.galleryViews.contains("players")
                 && Diagnostics.galleryViews.contains("features") && Diagnostics.galleryViews.contains("settings")
                 && Diagnostics.galleryViews.contains("menubar")
                 && Diagnostics.galleryViews.contains("discover") && Diagnostics.galleryViews.contains("youtube-guide"),
                 "studio: all routes and menubar are registered in Diagnostics.galleryViews")
    checks.check(Diagnostics.size(from: "1200x760") == CGSize(width: 1200, height: 760) && Diagnostics.size(from: "wide") == nil,
                 "render size parsing")
    return checks.failures
}

private func playerChecks() -> [String] {
    var checks = Checks()
    func states(_ health: PlayerHealth) -> [PlayerStep.State] {
        PlayerSteps.connection(player: .spotify, health: health, trackTitle: "Song", otherIsSource: false).map(\.state)
    }
    checks.check(states(.closed) == [.next, .later, .later] && states(.notAsked) == [.done, .next, .later]
                 && states(.denied) == [.done, .blocked, .later] && states(.idle) == [.done, .done, .next]
                 && states(.playing) == [.done, .done, .done], "player steps progress with health")
    let fixes = [PlayerHealth.closed, .notAsked, .unverified, .denied].map {
        PlayerSteps.connection(player: .music, health: $0, trackTitle: nil, otherIsSource: false).compactMap(\.fix)
    }
    checks.check(fixes == [[.open], [.allow], [.checkNow], [.openSettings]], "each player problem offers exactly its own fix")
    // A link nobody watches never probes, so this one stays as it is before its first answer.
    let unprobed = PlayerLink().health(of: .spotify, source: nil, isPlaying: false)
    checks.check(unprobed == .checking && unprobed.label != PlayerHealth.notInstalled.label,
                 "a player that has not been checked yet is not called missing")
    checks.check(states(.checking) == [.later, .later, .later]
                 && PlayerSteps.connection(player: .spotify, health: .checking, trackTitle: nil, otherIsSource: false).allSatisfy { $0.fix == nil },
                 "nothing is asked of the user before the first player check is back")
    checks.check(PlayerSteps.connection(player: .music, health: .idle, trackTitle: nil, otherIsSource: true)[2].detail != nil
                 && PlayerSteps.connection(player: .music, health: .idle, trackTitle: nil, otherIsSource: false)[2].detail == nil,
                 "an idle player explains itself only while the other one is being followed")
    checks.check(PlayerSteps.lyrics(tier: nil, isFetching: true).state == .next && PlayerSteps.lyrics(tier: nil, isFetching: false).state == .blocked
                 && PlayerSteps.lyrics(tier: .wordLevel, isFetching: false).state == .done, "lyric status tells looking, found and none apart")
    checks.check(PlayerSteps.delayReadout(0) == "0 s" && PlayerSteps.delayReadout(3) == "+3 s" && PlayerSteps.delayReadout(-2) == "−2 s"
                 && PlayerSteps.offsetReadout(-0.0) == "0.00 s" && PlayerSteps.offsetReadout(0.25) == "+0.25 s", "timing readouts")
    let ytStep = PlayerSteps.connection(player: .youtube, health: .notAsked, trackTitle: nil, otherIsSource: false)[1]
    checks.check(ytStep.title == "Allow Chrome JavaScript (one-time)" && ytStep.fix == .checkNow
                 && (ytStep.detail ?? "").contains("Allow JavaScript from Apple Events"),
                 "youtube steps guide the one-time Chrome Apple Events JS toggle")
    return checks.failures
}

private func youtubeGuideChecks() -> [String] {
    var checks = Checks()
    let notInstalled = YouTubeSetupVerifier.evaluate(.init(installed: false, running: false, automation: .unknown))
    checks.check(notInstalled.overall == .blocked && notInstalled.checks[0].state == .fail && notInstalled.checks[1].state == .pending,
                 "youtube guide: missing Chrome is blocked at step 1")

    let closed = YouTubeSetupVerifier.evaluate(.init(installed: true, running: false, automation: .unknown))
    checks.check(closed.overall == .actionNeeded && closed.checks[1].action == .openChrome && closed.checks[2].state == .pending,
                 "youtube guide: closed Chrome offers Open Chrome")

    let denied = YouTubeSetupVerifier.evaluate(.init(installed: true, running: true, automation: .denied))
    checks.check(denied.overall == .blocked && denied.checks[2].state == .fail && denied.checks[2].action == .openAutomationSettings,
                 "youtube guide: denied Automation (-1743) offers Open Settings")

    let notAsked = YouTubeSetupVerifier.evaluate(.init(installed: true, running: true, automation: .notAsked))
    checks.check(notAsked.overall == .actionNeeded && notAsked.checks[2].state == .warn && notAsked.checks[2].action == .askAutomation,
                 "youtube guide: unasked Automation (-1744) offers Allow Permission")

    let noWindows = YouTubeSetupVerifier.evaluate(.init(installed: true, running: true, automation: .allowed, windowCount: 0, chromeJS: .unknown))
    checks.check(noWindows.overall == .actionNeeded && noWindows.checks[3].state == .warn && noWindows.checks[4].state == .pending,
                 "youtube guide: 0 Chrome windows never falsely passes JS check")

    let jsOff = YouTubeSetupVerifier.evaluate(.init(installed: true, running: true, automation: .allowed, windowCount: 1, chromeJS: .disabled, rawError: "12: JavaScript through AppleScript is turned off"))
    checks.check(jsOff.overall == .blocked && jsOff.checks[3].state == .fail && jsOff.checks[3].action == .recheck,
                 "youtube guide: Chrome JS disabled (error 12) blocks step 4")

    let noTab = YouTubeSetupVerifier.evaluate(.init(installed: true, running: true, automation: .allowed, windowCount: 1, chromeJS: .enabled, hasYouTubeTab: false))
    checks.check(noTab.overall == .actionNeeded && noTab.checks[4].state == .warn && noTab.checks[4].action == .openYouTubeMusic,
                 "youtube guide: missing YouTube tab warns at step 5")

    let shorts = YouTubeSetupVerifier.evaluate(.init(installed: true, running: true, automation: .allowed, windowCount: 1, chromeJS: .enabled, tabURL: "https://www.youtube.com/shorts/abc", hasYouTubeTab: true, isShorts: true))
    checks.check(shorts.overall == .actionNeeded && shorts.checks[4].summary.contains("Shorts"),
                 "youtube guide: Shorts URL is flagged as skipped")

    let adPlaying = YouTubeSetupVerifier.evaluate(.init(installed: true, running: true, automation: .allowed, windowCount: 1, chromeJS: .enabled, tabURL: "https://www.youtube.com/watch?v=abc", hasYouTubeTab: true, isAdPlaying: true))
    checks.check(adPlaying.overall == .actionNeeded && adPlaying.checks[4].summary.contains("ad"),
                 "youtube guide: active ad is flagged as skipped")

    let playing = YouTubeSetupVerifier.evaluate(.init(
        installed: true, running: true, automation: .allowed, windowCount: 1, chromeJS: .enabled,
        tabURL: "https://music.youtube.com/watch?v=abc", hasYouTubeTab: true,
        trackTitle: "Midnight City", trackArtist: "M83", duration: 243, position: 61, isPlaying: true
    ))
    checks.check(playing.overall == .working && playing.passedCount == 5 && playing.checks[4].summary.contains("1:01 / 4:03"),
                 "youtube guide: live playing track passes all 5 checks")

    let paused = YouTubeSetupVerifier.evaluate(.init(
        installed: true, running: true, automation: .allowed, windowCount: 1, chromeJS: .enabled,
        tabURL: "https://music.youtube.com/watch?v=abc", hasYouTubeTab: true,
        trackTitle: "Midnight City", trackArtist: "M83", duration: 243, position: 0, isPlaying: false
    ))
    checks.check(paused.overall == .ready && paused.passedCount == 5,
                 "youtube guide: paused valid track reports ready")
    return checks.failures
}

private func stillPassChecks() -> [String] {
    var checks = Checks()
    let late = StyleStills.lateDataStyles(wordIconsChanged: true)
    checks.check(late == [.visual, .fisheyeVisual, .aeroplane, .codestyleVisual, .branches, .money, .notifications, .map],
                 "only the styles with word pictures or map pictures get a later still pass")
    checks.check(StyleStills.lateDataStyles(wordIconsChanged: false) == [.money, .map],
                 "with no new word pictures a later still pass redoes the map-backed styles only")
    checks.check(StyleStills.queue([.map, .ship], adding: [.money, .map]) == [.map, .ship, .money]
                 && StyleStills.queue([], adding: late) == late && StyleStills.queue(LyricStyle.allCases, adding: late) == LyricStyle.allCases,
                 "a later still pass joins the queue without dropping or doubling a style")
    return checks.failures
}

private func shellChecks() -> [String] {
    var checks = Checks()
    let early = Date(timeIntervalSinceReferenceDate: 1000), late = early.addingTimeInterval(0.2)
    checks.check(AppDelegate.yields((late, 10), to: (early, 20)) && !AppDelegate.yields((early, 20), to: (late, 10)),
                 "of two copies the one launched later exits, whatever their process numbers")
    checks.check(AppDelegate.yields((early, 20), to: (early, 10)) != AppDelegate.yields((early, 10), to: (early, 20))
                 && AppDelegate.yields((nil, 20), to: (early, 10)) != AppDelegate.yields((early, 10), to: (nil, 20))
                 && !AppDelegate.yields((nil, 10), to: (nil, 20)), "copies launched at the same instant: exactly one exits, the higher process number")
    let fetchable = ["https://i.scdn.co/image/abc", "HTTPS://i.scdn.co/image/abc"].compactMap(URL.init(string:))
    let refused = ["http://i.scdn.co/image/abc", "file:///etc/hosts", "/etc/hosts", "data:text/plain,x"].compactMap(URL.init(string:))
    // Shortcuts: pure checks only, nothing registered or saved.
    let controlOptionL = KeyCombo.make(keyCode: UInt16(kVK_ANSI_L), flags: [.control, .option], characters: "l")
    checks.check(controlOptionL == KeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥L"),
                 "shortcut: ⌃⌥L is recorded with its Carbon modifiers and reads in menu order")
    checks.check([[.option, .shift], [], [.command], [.command, .shift], [.control]].allSatisfy {
                     KeyCombo.make(keyCode: UInt16(kVK_ANSI_V), flags: $0, characters: "v") == nil },
                 "shortcut: fewer than two of ⌃ ⌥ ⌘ is not recorded, so ⌘V and the like stay with every app")
    checks.check(KeyCombo.make(keyCode: UInt16(kVK_RightArrow), flags: [.command, .option, .shift], characters: "\u{F703}")?.label == "⌥⇧⌘→",
                 "shortcut: special keys get their own names")
    let saved = controlOptionL.flatMap { try? JSONEncoder().encode($0) }
    checks.check(controlOptionL != nil && GlobalShortcuts.decode(saved) == controlOptionL && GlobalShortcuts.decode(nil) == nil
                 && GlobalShortcuts.decode(Data("junk".utf8)) == nil, "shortcut: saved and read back; nothing or junk means none")
    if let combo = controlOptionL {
        checks.check(GlobalShortcuts.conflict(combo, for: .nextStyle, in: [.toggleLyrics: combo]) == .toggleLyrics
                     && GlobalShortcuts.conflict(combo, for: .toggleLyrics, in: [.toggleLyrics: combo]) == nil,
                     "shortcut: the same keys cannot do two things, but can be set again for the same one")
    }
    let all = LyricStyle.allCases, menuOrder = AppSettings.menuGroups(favourites: [], current: all[0]).flatMap(\.styles)
    checks.check(AppSettings.nextStyle(after: menuOrder[0], favourites: []) == menuOrder[1]
                 && AppSettings.nextStyle(after: menuOrder[menuOrder.count - 1], favourites: []) == menuOrder[0],
                 "next style: with no favourites, every style in menu order, round again at the end")
    let favourites: Set<LyricStyle> = [all[2], all[5]]
    checks.check(AppSettings.nextStyle(after: all[2], favourites: favourites) == all[5]
                 && AppSettings.nextStyle(after: all[5], favourites: favourites) == all[2]
                 && AppSettings.nextStyle(after: all[0], favourites: favourites) == all[2],
                 "next style: through the favourites only; from another style, to the first favourite")
    // What's New: the changelog read back, and which releases a copy is shown.
    let sample = WhatsNew.parse("# Changelog\n\nIntro.\n\n## 0.4.10\n\n- **Bold** note\n  that wraps\n- Two:\n  - sub\n\n## 0.4.9\n\n- Old\n\n## 0.4.1\n\n- Older\n")
    checks.check(sample.map(\.version) == ["0.4.10", "0.4.9", "0.4.1"] && WhatsNew.parse("## 0.5.0 (soon)\n- x").first?.version == "0.5.0"
                 && sample[0].items == [.init(text: "**Bold** note that wraps", indented: false), .init(text: "Two:", indented: false),
                                        .init(text: "sub", indented: true)], "what's new: sections, notes, sub-notes and wrapped lines parsed")
    checks.check(WhatsNew.isNewer("0.4.10", than: "0.4.9") && !WhatsNew.isNewer("0.4.9", than: "0.4.9") && WhatsNew.isNewer("1.0", than: "0.9.9"),
                 "what's new: versions compared number by number")
    checks.check(WhatsNew.toShow(in: sample, current: "0.4.10", lastSeen: nil, onboardingDone: true).map(\.version) == ["0.4.10", "0.4.9"]
                 && WhatsNew.toShow(in: sample, current: "0.4.10", lastSeen: "0.4.9", onboardingDone: true).map(\.version) == ["0.4.10"]
                 && WhatsNew.toShow(in: sample, current: "0.4.10", lastSeen: "0.4.10", onboardingDone: true).isEmpty
                 && WhatsNew.toShow(in: sample, current: "0.4.9", lastSeen: "0.4.1", onboardingDone: true).map(\.version) == ["0.4.9"]
                 && WhatsNew.toShow(in: sample, current: "0.4.10", lastSeen: nil, onboardingDone: false).isEmpty,
                 "what's new: everything since the last one seen (after 0.4.7 for older copies), once; nothing for a new user")
    let topNotes = WhatsNew.bundled().first?.version ?? "none"
    checks.check(topNotes == AppUpdater.currentVersion,
                 "what's new: CHANGELOG.md in the app must start with notes for \(AppUpdater.currentVersion), but its first is \(topNotes)")
    checks.check(fetchable.count == 2 && fetchable.allSatisfy(ArtworkColorSync.isFetchable)
                 && refused.count == 4 && !refused.contains(where: ArtworkColorSync.isFetchable), "album art is fetched over https only")
    return checks.failures
}
