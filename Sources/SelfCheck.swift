import AppKit

/// Assert-style checks of the pure logic, run by `Sonic --self-check` (build.sh does this after every build).
func runSelfCheck() {
    var failures = 0
    func check(_ condition: Bool, _ what: String) {
        guard !condition else { return }
        failures += 1
        print("FAILED: \(what)")
    }
    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.0001 }
    let track = Track(title: "Lanterns (Remastered 2011)", artist: "Harbour Lights & Friends", duration: 266.8)

    // Word-level lyrics
    let wordLevel = LyricsParsing.parseWordLevel("""
        {"t":0,"c":[{"tx":"作词: "},{"tx":"Someone"}]}
        [1000,900](1000,300,0)Paint (1300,200,0)the (1500,400,0)(quiet) (1900,100,0)!
        [5000,500](5000,500,0)Producer: (5500,100,0)Nobody
        [9000,500](9000,500,0)harbour
        """)
    check(wordLevel.map(\.text) == ["Paint", "the", "(quiet)!", "harbour"], "word-level: metadata and credit lines dropped, punctuation glued, brackets kept")
    check(wordLevel.map(\.line) == [0, 0, 0, 1], "word-level: lines numbered without gaps")
    check(near(wordLevel[0].start, 1) && near(wordLevel[0].end, 1.3) && near(wordLevel[2].end, 2.0), "word-level: milliseconds become seconds")

    // Line-level lyrics and interpolation
    let lineLevel = LyricsParsing.parseLineLevel("[00:10.50]hello world\n[00:12.00]\n[01:05.250][00:20.00]bye\n[00:01.00]Lyrics by: X\nplain")
    check(lineLevel.map(\.text) == ["hello world", "bye", "bye"] && near(lineLevel[0].time, 10.5) && near(lineLevel[2].time, 65.25),
          "line-level: tags parsed, repeats expanded, blank/credit/untagged lines dropped")
    let spread = LyricsParsing.interpolate([(time: 10, text: "hello world"), (time: 30, text: "bye")])
    // "hello world": 10 letters → span = min(20, 10 × 0.18 + 1.2) = 3.0 s, split 5:5.
    check(near(spread[0].start, 10) && near(spread[1].start, 11.5) && near(spread[1].end, 13), "interpolation: capped span split by letter count")
    check(near(spread[2].end - spread[2].start, 3 * 0.18 + 1.2), "interpolation: last line uses the default length cap")

    // Matching
    check(LyricsParsing.normalize("Lanterns (feat. Someone) [Live] - 2011 Remaster") == "lanterns", "normalize strips title noise")
    check(LyricsParsing.isCredit("作曲 : Chris") && !LyricsParsing.isCredit("I said: stay"), "credit detection")
    check(TrackMatch.sameSong(title: "Lanterns", artists: ["Harbour Lights"], as: track), "match: same title, shared artist word")
    check(!TrackMatch.sameSong(title: "Lanternsmith", artists: ["Harbour Lights"], as: track), "match: whole words only")
    check(!TrackMatch.sameSong(title: "Lanterns", artists: ["Someone Else"], as: track), "match: artist must overlap")
    check(TrackMatch.durationMatches(268, track) && !TrackMatch.durationMatches(411, track), "match: duration tolerance")
    let mixed = [TimedWord(text: "hello", start: 0, end: 1, line: 0), TimedWord(text: "你好", start: 0.1, end: 1, line: 1),
                 TimedWord(text: "彩虹", start: 5, end: 6, line: 2)]
    check(LyricsParsing.dropTranslationLines(mixed, track: track).map(\.text) == ["hello", "彩虹"],
          "a Chinese line paired in time with an original line is a translation; one standing alone is lyrics")
    let duet = LyricsParsing.parseWordLevel("[1000,3000](1000,500,0)a (2000,500,0)b (3000,500,0)c\n[1800,1000](1800,400,0)x (2300,400,0)y")
    check(TimedLyrics(tier: .wordLevel, words: duet).lines.map { $0.map(\.text) } == [["a", "b", "c"], ["x", "y"]], "overlapping lines stay whole")
    let odd = LyricsParsing.parseLineLevel("[00:12.5]half\n[００:２０.００]fullwidth digits\n[00:30.00]<00:30.00>tagged <00:30.50>words")
    check(odd.map(\.text) == ["half", "tagged words"] && near(odd[0].time, 12.5), "line-level: short fractions, non-ASCII digits ignored, inline word tags stripped")
    check(LyricsParsing.normalize("(Say It Twice)") == "say it twice", "a title that is all 'noise' keeps its words")
    check(!TrackMatch.sameSong(title: "Harbour", artists: ["The Lamplights"], as: Track(title: "Harbour", artist: "The Tidewaters", duration: 0)),
          "match: sharing only 'the' is not the same artist")

    // Timeline
    let lyrics = TimedLyrics(tier: .wordLevel, words: wordLevel)
    check(lyrics.lines.count == 2 && lyrics.activeLine(at: 0.5) == nil, "timeline: nothing before the first word")
    check(lyrics.activeLine(at: 1.4)?.shown == 2 && lyrics.activeLine(at: 2.5)?.index == 0, "timeline: shown count and linger")
    check(lyrics.activeLine(at: 2.0 + Timing.lineLinger + 0.01) == nil && lyrics.activeLine(at: 9.1)?.index == 1, "timeline: gap, then next line")
    check(near(wordLevel[0].progress(at: 1.15), 0.5), "timeline: progress within a word")
    let decoded = try? JSONDecoder().decode(TimedLyrics.self, from: JSONEncoder().encode(lyrics))
    check(decoded == lyrics, "cache format round-trips")
    let anchor = Anchor(position: 10, date: Date(timeIntervalSince1970: 100), rate: 1)
    check(near(anchor.position(at: Date(timeIntervalSince1970: 102.5)), 12.5) && near(Anchor.idle.position(at: Date()), 0), "anchor extrapolation")

    // Colours
    check(NSColor(hex: "#FF8000B3")?.hexString == "#FF8000B3" && NSColor(hex: "#12345") == nil, "hex colours round-trip, bad input rejected")
    let artwork = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
        NSColor.darkGray.setFill()
        rect.fill()
        NSColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 3, height: 8).fill()
        return true
    }
    let accent = artwork.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(AccentExtractor.accent(of:))
    check((accent?.redComponent ?? 0) > 0.7 && (accent?.greenComponent ?? 1) < 0.3, "accent prefers the vivid colour over the larger grey area")

    // Blurred backdrop generation: downscales preserving aspect ratio, never upscales, blurs sharp edges, keeps opaque edges.
    func solidSplitImage(width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return ctx.makeImage()
    }
    func pixel(of image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8)? {
        guard let data = image.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else { return nil }
        let bpp = image.bitsPerPixel / 8
        let offset = y * image.bytesPerRow + x * bpp
        return (ptr[offset], ptr[offset + 1], ptr[offset + 2], ptr[offset + 3])
    }
    if let large = solidSplitImage(width: 600, height: 300),
       let blurredLarge = ArtworkColorSync.makeBlurredBackdrop(from: large) {
        check(blurredLarge.width == ArtworkColorSync.backdropMaxDimension && blurredLarge.height == 128,
              "backdrop: large image downscales preserving aspect ratio to max \(ArtworkColorSync.backdropMaxDimension)px")
    } else {
        check(false, "backdrop: failed to generate blurred backdrop for 600x300 input")
    }
    if let hd = solidSplitImage(width: 800, height: 400),
       let soft = ArtworkColorSync.makeBlurredBackdrop(from: hd,
                                                       maxDimension: ArtworkColorSync.softBackdropMaxDimension,
                                                       radius: ArtworkColorSync.softBackdropBlurRadius) {
        check(soft.width == ArtworkColorSync.softBackdropMaxDimension && soft.height == 256,
              "backdrop: soft-focus preset preserves detail up to \(ArtworkColorSync.softBackdropMaxDimension)px")
        let corner = pixel(of: soft, x: 0, y: 0)
        check((corner?.a ?? 0) == 255, "backdrop: soft-focus preset keeps edge pixels opaque")
    } else {
        check(false, "backdrop: failed to generate soft-focus backdrop for 800x400 input")
    }
    if let small = solidSplitImage(width: 64, height: 64),
       let blurredSmall = ArtworkColorSync.makeBlurredBackdrop(from: small, radius: 12) {
        check(blurredSmall.width == 64 && blurredSmall.height == 64, "backdrop: small image is not upscaled")
        let boundary = pixel(of: blurredSmall, x: 32, y: 32)
        let corner = pixel(of: blurredSmall, x: 0, y: 0)
        check((boundary?.r ?? 0) > 40 && (boundary?.b ?? 0) > 40, "backdrop: Gaussian blur blends across a sharp boundary")
        check((corner?.a ?? 0) == 255, "backdrop: clampedToExtent keeps edge pixels opaque")
    } else {
        check(false, "backdrop: failed to generate blurred backdrop for 64x64 input")
    }
    check(LockClockStyle.allCases.count == 10, "clock: exposes exactly 10 digital lock-screen clock styles")
    check(StudioRoute.allCases.contains(.lockScreen) && Diagnostics.galleryViews.contains("lockscreen")
          && Diagnostics.galleryViews.contains("clock"),
          "clock: exposed in Lock Screen studio route and --render-gallery views")
    check(LockClockFormat.timeString(hour: 0, minute: 5, use24Hour: false) == "12:05"
          && LockClockFormat.timeString(hour: 0, minute: 5, use24Hour: true) == "00:05"
          && LockClockFormat.timeString(hour: 12, minute: 30, use24Hour: false) == "12:30"
          && LockClockFormat.timeString(hour: 13, minute: 7, use24Hour: false) == "1:07"
          && LockClockFormat.timeString(hour: 13, minute: 7, use24Hour: true) == "13:07",
          "clock: 12h and 24h midnight/noon/afternoon formatting is exact")
    check(OverlayController.shouldShowToggle(locked: true, idle: false, yielding: false)
          && !OverlayController.shouldShowToggle(locked: false, idle: false, yielding: false)
          && !OverlayController.shouldShowToggle(locked: true, idle: true, yielding: false)
          && !OverlayController.shouldShowToggle(locked: true, idle: false, yielding: true),
          "overlay: lock-screen toggle button shows only when locked, active, and not yielding")
    let slowWords = (0..<4).map { TimedWord(text: "slow\($0)", start: Double($0) * 0.8, end: Double($0) * 0.8 + 0.6, line: 0) }
    let midWords = (0..<14).map { TimedWord(text: "mid\($0)", start: Double($0) * 0.22, end: Double($0) * 0.22 + 0.2, line: 0) }
    let fastWords = (0..<24).map { TimedWord(text: "fast\($0)", start: Double($0) * 0.14, end: Double($0) * 0.14 + 0.12, line: 0) }
    check(SupersonicSpeed.intensity(in: nil, at: 0) == 0,
          "supersonic: missing lyrics keep airflow intensity at zero")
    check(SupersonicSpeed.intensity(in: TimedLyrics(tier: .wordLevel, words: slowWords), at: 1.5) == 0,
          "supersonic: slow lyrics keep airflow intensity at zero")
    let midIntensity = SupersonicSpeed.intensity(in: TimedLyrics(tier: .wordLevel, words: midWords), at: 1.5)
    check(midIntensity > 0 && midIntensity < 1,
          "supersonic: moderate-fast lyrics ramp smoothly between 0 and 1")
    check(SupersonicSpeed.intensity(in: TimedLyrics(tier: .wordLevel, words: fastWords), at: 1.6) == 1,
          "supersonic: rapid lyrics trigger full supersonic airflow intensity")
    let negProgress = SupersonicLinesView.particleProgress(clock: -12.3, phase: 0.1, speed: 0.4)
    check(negProgress >= 0 && negProgress < 1,
          "supersonic: particle progress stays normalized in [0, 1) even for negative clock values")
    let pA = SupersonicLinesView.particleProgress(clock: 819_832_000.0, phase: 0.37, speed: 0.4)
    let pB = SupersonicLinesView.particleProgress(clock: 819_832_000.016, phase: 0.37, speed: 0.4)
    check(abs(pB - pA - 0.0064) < 0.0005,
          "supersonic: particle progress advances continuously at live wall-clock timestamps")

    // (a) SupersonicSpeed cadenceProfile & integratedPhaseTime
    let slowLyrics = TimedLyrics(tier: .wordLevel, words: slowWords)
    let midLyrics = TimedLyrics(tier: .wordLevel, words: midWords)
    let fastLyrics = TimedLyrics(tier: .wordLevel, words: fastWords)
    let nilCadence = SupersonicSpeed.cadenceProfile(in: nil, at: 0)
    let slowCadence = SupersonicSpeed.cadenceProfile(in: slowLyrics, at: 1.5)
    let midCadence = SupersonicSpeed.cadenceProfile(in: midLyrics, at: 1.5)
    let fastCadence = SupersonicSpeed.cadenceProfile(in: fastLyrics, at: 1.6)
    check(nilCadence.densityRatio == 0 && nilCadence.intensity == 0,
          "supersonic cadence: nil lyrics keep density and intensity at zero")
    check(slowCadence.speedMultiplier < midCadence.speedMultiplier && midCadence.speedMultiplier < fastCadence.speedMultiplier,
          "supersonic cadence: speedMultiplier increases monotonically slow < mid < fast")
    check(slowCadence.densityRatio < midCadence.densityRatio && midCadence.densityRatio < fastCadence.densityRatio,
          "supersonic cadence: densityRatio increases monotonically slow < mid < fast")
    check(slowCadence.streakFactor < fastCadence.streakFactor,
          "supersonic cadence: streakFactor scales up on fast verses")
    // (a2) Particle amount slider scaling combined with automatic lyric-speed cadence
    check(SupersonicLinesView.maxParticleCount(amountScale: 0.25) == 12
          && SupersonicLinesView.maxParticleCount(amountScale: 1.0) == 48
          && SupersonicLinesView.maxParticleCount(amountScale: 2.5) == 120
          && SupersonicLinesView.maxParticleCount(amountScale: -1.0) == 0
          && SupersonicLinesView.maxParticleCount(amountScale: 9.0) == 120
          && SupersonicLinesView.maxParticleCount(amountScale: .nan) == 48,
          "supersonic amount: maxParticleCount scales and clamps slider values safely")
    let lowSlowCount = SupersonicLinesView.effectiveParticleCount(densityRatio: slowCadence.densityRatio, amountScale: 0.25)
    let lowFastCount = SupersonicLinesView.effectiveParticleCount(densityRatio: fastCadence.densityRatio, amountScale: 0.25)
    let defSlowCount = SupersonicLinesView.effectiveParticleCount(densityRatio: slowCadence.densityRatio, amountScale: 1.0)
    let defMidCount = SupersonicLinesView.effectiveParticleCount(densityRatio: midCadence.densityRatio, amountScale: 1.0)
    let defFastCount = SupersonicLinesView.effectiveParticleCount(densityRatio: fastCadence.densityRatio, amountScale: 1.0)
    let highFastCount = SupersonicLinesView.effectiveParticleCount(densityRatio: fastCadence.densityRatio, amountScale: 2.5)
    let nilHighCount = SupersonicLinesView.effectiveParticleCount(densityRatio: nilCadence.densityRatio, amountScale: 2.5)
    check(nilHighCount == 0
          && SupersonicLinesView.effectiveParticleCount(densityRatio: .nan, amountScale: 1.0) == 0
          && SupersonicLinesView.effectiveParticleCount(densityRatio: .infinity, amountScale: 1.0) == 0
          && SupersonicLinesView.effectiveParticleCount(densityRatio: 0.5, amountScale: .nan) == 24
          && lowSlowCount < lowFastCount
          && defSlowCount < defMidCount && defMidCount < defFastCount
          && lowFastCount < defFastCount && defFastCount < highFastCount,
          "supersonic amount: effective particle count scales with both slider amount and lyric speed")
    let phaseSamples = stride(from: 0.0, through: 3.6, by: 0.07).map {
        SupersonicSpeed.integratedPhaseTime(in: Diagnostics.sceneLyrics, at: $0)
    }
    let strictlyMonotonicPhase = zip(phaseSamples, phaseSamples.dropFirst()).allSatisfy { a, b in b > a }
    let jumpFreePhase = zip(phaseSamples, phaseSamples.dropFirst()).allSatisfy { a, b in (b - a) < 0.25 }
    check(strictlyMonotonicPhase && jumpFreePhase,
          "supersonic phase: integratedPhaseTime is strictly monotonic and jump-free across cadence transitions")

    // (b) WaterBackdropMath playback vs paused / reduceMotion
    let wPhase1 = WaterBackdropMath.effectivePhase(clock: 1.25, isPlaying: true, reduceMotion: false, paused: false)
    let wPhase2 = WaterBackdropMath.effectivePhase(clock: 2.85, isPlaying: true, reduceMotion: false, paused: false)
    let wave1 = WaterBackdropMath.waveOffset(u: 0.35, v: 0.62, time: wPhase1, amplitude: 8.0)
    let wave2 = WaterBackdropMath.waveOffset(u: 0.35, v: 0.62, time: wPhase2, amplitude: 8.0)
    let lens1 = WaterBackdropMath.lensClearFactor(u: 0.35, v: 0.62, time: wPhase1)
    let lens2 = WaterBackdropMath.lensClearFactor(u: 0.35, v: 0.62, time: wPhase2)
    check(hypot(wave2.width - wave1.width, wave2.height - wave1.height) > 0.1
          && abs(lens2 - lens1) > 0.005,
          "water backdrop: active playback advances UV wave displacement and liquid-lens clear factor")
    let pausedP1 = WaterBackdropMath.effectivePhase(clock: 1.25, isPlaying: false, reduceMotion: false, paused: false)
    let pausedP2 = WaterBackdropMath.effectivePhase(clock: 2.85, isPlaying: false, reduceMotion: false, paused: false)
    let rmP1 = WaterBackdropMath.effectivePhase(clock: 1.25, isPlaying: true, reduceMotion: true, paused: false)
    let rmP2 = WaterBackdropMath.effectivePhase(clock: 2.85, isPlaying: true, reduceMotion: true, paused: false)
    check(pausedP1 == pausedP2 && rmP1 == rmP2
          && WaterBackdropMath.waveOffset(u: 0.35, v: 0.62, time: pausedP1, amplitude: 8.0)
             == WaterBackdropMath.waveOffset(u: 0.35, v: 0.62, time: pausedP2, amplitude: 8.0)
          && WaterBackdropMath.lensClearFactor(u: 0.35, v: 0.62, time: rmP1)
             == WaterBackdropMath.lensClearFactor(u: 0.35, v: 0.62, time: rmP2),
          "water backdrop: phase, waves, and lenses freeze with zero delta when paused or Reduce Motion is enabled")

    // (c) AeroplaneFlowModel smooth monotonic cursor across words & line boundaries + bounded non-overlapping layout
    let flowLyrics = Diagnostics.sceneLyrics
    let cursorTimes = stride(from: -0.2, through: 3.9, by: 0.02).map {
        AeroplaneFlowModel.continuousCursor(in: flowLyrics.words, at: $0)
    }
    let cursorMonotonic = zip(cursorTimes, cursorTimes.dropFirst()).allSatisfy { a, b in b > a }
    let cursorSmooth = zip(cursorTimes, cursorTimes.dropFirst()).allSatisfy { a, b in (b - a) < 0.35 }
    check(cursorMonotonic && cursorSmooth,
          "aeroplane flow: continuousCursor increases strictly monotonically across words and line boundaries without snaps")
    let aeroplaneExcerpt = DemoTrack.lyrics(for: .aeroplane)
    let excerptStates = AeroplaneFlowModel.wordStates(
        in: aeroplaneExcerpt,
        at: (aeroplaneExcerpt.words.first?.start ?? 14.8) + 0.3,
        canvas: CGSize(width: 1440, height: 900),
        band: 504,
        scale: 1.0
    )
    check(!excerptStates.isEmpty && excerptStates.count <= AeroplaneFlowModel.maxVisibleWords,
          "aeroplane flow: handles non-zero line indices and caps simultaneous visible words to \(AeroplaneFlowModel.maxVisibleWords)")
    let sceneStates = AeroplaneFlowModel.wordStates(
        in: flowLyrics,
        at: 1.35,
        canvas: CGSize(width: 1440, height: 900),
        band: 504,
        scale: 1.0
    )
    let orderedByDepth = zip(sceneStates, sceneStates.dropFirst()).allSatisfy { back, front in
        back.depthOffset >= front.depthOffset && back.y < front.y
    }
    let boundedScales = sceneStates.allSatisfy { $0.scale > 0.15 && $0.scale < 3.0 && $0.fontSize >= 12.0 }
    check(sceneStates.count >= 2 && orderedByDepth && boundedScales,
          "aeroplane flow: renders non-overlapping depth-ordered words with bounded scales and font sizes")

    // Aeroplane exit cleanliness: outgoing words carry zero radial ghost streak, zero blur smear,
    // and fade to zero opacity cleanly once past d = -0.36.
    let exitCheckStates = AeroplaneFlowModel.wordStates(
        in: flowLyrics,
        at: 1.35,
        canvas: CGSize(width: 1440, height: 900),
        band: 504,
        scale: 1.0
    )
    let outgoingStates = exitCheckStates.filter { $0.depthOffset < 0 }
    check(outgoingStates.allSatisfy { $0.radialStreakStrength == 0 && $0.blurRadius == 0 },
          "aeroplane flow: outgoing words have zero radial streak and zero blur smear")
    check(outgoingStates.filter { $0.depthOffset <= -0.36 }.allSatisfy { $0.opacity == 0 },
          "aeroplane flow: outgoing words fade completely out by d = -0.36")

    // OverlayRules: strict lock-screen-only gating so ambientFullscreen never overrides showWhenUnlocked == false.
    check(OverlayRules.shouldShowWindow(locked: true, showWhenUnlocked: false, yielding: false)
          && OverlayRules.shouldShowWindow(locked: true, showWhenUnlocked: false, yielding: true)
          && !OverlayRules.shouldShowWindow(locked: false, showWhenUnlocked: false, yielding: false)
          && OverlayRules.shouldShowWindow(locked: false, showWhenUnlocked: true, yielding: false)
          && !OverlayRules.shouldShowWindow(locked: false, showWhenUnlocked: true, yielding: true),
          "overlay rules: window visibility enforces lock-screen-only when showWhenUnlocked is off")
    check(OverlayRules.shouldShowFullscreenBackdrop(locked: true, showWhenUnlocked: false, albumBackdrop: true, ambientFullscreen: false)
          && !OverlayRules.shouldShowFullscreenBackdrop(locked: true, showWhenUnlocked: true, albumBackdrop: false, ambientFullscreen: true)
          && !OverlayRules.shouldShowFullscreenBackdrop(locked: false, showWhenUnlocked: false, albumBackdrop: true, ambientFullscreen: true)
          && !OverlayRules.shouldShowFullscreenBackdrop(locked: false, showWhenUnlocked: true, albumBackdrop: true, ambientFullscreen: false)
          && OverlayRules.shouldShowFullscreenBackdrop(locked: false, showWhenUnlocked: true, albumBackdrop: false, ambientFullscreen: true),
          "overlay rules: fullscreen backdrop requires ambientFullscreen AND showWhenUnlocked when unlocked, albumBackdrop when locked")
    check(OverlayRules.isContentHidden(locked: false, idle: false, lockScreenHidden: false,
                                       showWhenUnlocked: false, ambientFullscreen: true,
                                       hideInFullscreen: false, fullscreenAppActive: false)
          && !OverlayRules.isContentHidden(locked: true, idle: false, lockScreenHidden: false,
                                           showWhenUnlocked: false, ambientFullscreen: false,
                                           hideInFullscreen: true, fullscreenAppActive: true)
          && OverlayRules.isContentHidden(locked: false, idle: false, lockScreenHidden: false,
                                          showWhenUnlocked: true, ambientFullscreen: false,
                                          hideInFullscreen: true, fullscreenAppActive: true)
          && !OverlayRules.isContentHidden(locked: false, idle: false, lockScreenHidden: false,
                                           showWhenUnlocked: true, ambientFullscreen: true,
                                           hideInFullscreen: true, fullscreenAppActive: true),
          "overlay rules: content opacity respects lock-screen-only, idle, lockScreenHidden, and hideInFullscreen")
    check(!OverlayRules.shouldKeepScreenAwake(playing: true, keepScreenAwake: true, locked: false, showWhenUnlocked: false)
          && OverlayRules.shouldKeepScreenAwake(playing: true, keepScreenAwake: true, locked: true, showWhenUnlocked: false)
          && OverlayRules.shouldKeepScreenAwake(playing: true, keepScreenAwake: true, locked: false, showWhenUnlocked: true),
          "overlay rules: keep screen awake only fires when overlay can actually be shown")

    // Word pictures
    check(WordVisuals.key("Burnin'") == "burnin" && WordVisuals.variants("burning").contains("burn") && WordVisuals.variants("eyes").contains("eye")
          && WordVisuals.variants("stopped").contains("stop"), "word stems")

    // Styles
    for failure in webStyleSelfCheck() + messagesStyleSelfCheck() + notificationsStyleSelfCheck() + mapStyleSelfCheck()
        + moneyStyleSelfCheck() + calendarStyleSelfCheck() + voiceMemoStyleSelfCheck() {
        check(false, failure)
    }
    let duetLyrics = TimedLyrics(tier: .wordLevel, words: duet)
    if let second = duetLyrics.activeLine(at: 2.35) {
        let context = StyleContext(line: second, lyrics: duetLyrics, position: 2.35, clock: 0, canvas: CGSize(width: 1440, height: 900),
                                   band: 504, settings: AppSettings.shared)
        check(second.index == 1 && duetLyrics.words[context.newestWordIndex].text == "y", "newest word is found inside the active line of a duet")
    } else {
        check(false, "duet: second line should be active at 2.35 s")
    }
    // Cards kept up through gaps dim like Messages (sample lines start at 1, 5, 9, 13, 15.5 and 30 s).
    func gapPresence(at time: Double) -> Double? {
        Diagnostics.sampleLyrics.line(at: time, alwaysDrawn: true).map {
            StyleContext(line: $0, lyrics: Diagnostics.sampleLyrics, position: time, clock: 0, canvas: CGSize(width: 1440, height: 900),
                         band: 504, settings: AppSettings.shared).gapPresence
        }
    }
    check(gapPresence(at: 16).map { near($0, 1) } == true && gapPresence(at: 25).map { near($0, 0.55) } == true
          && gapPresence(at: 28.5).map { near($0, 1) } == true && gapPresence(at: 45).map { near($0, 0) } == true,
          "gap dimming: full while sung, 55% deep in a gap, awake before the next line, gone after the last")
    let sky = ConstellationMap(seed: 1, width: 1440, band: 504, textScale: 1)
    check(sky.stars.count == 14 && sky.stars == ConstellationMap(seed: 1, width: 1440, band: 504, textScale: 1).stars
          && sky.edges.filter { $0.to - $0.from == 1 }.count == 13, "constellation layout: 14 stars, chained, the same every time")

    for style in LyricStyle.allCases { check(LyricStyle(rawValue: style.rawValue) == style, "style \(style.rawValue) round-trips") }

    for failure in gallerySelfCheck() { check(false, failure) }

    // Lettering: South Asian scripts and Urdu are recognised, Arabic, Chinese and English are not; Roman means Latin.
    check(LyricsScript.isSouthAsian("तुम ही हो") && LyricsScript.isSouthAsian("আমার সোনার বাংলা") && LyricsScript.isSouthAsian("دل ہے")
          && !LyricsScript.isSouthAsian("قلبي") && !LyricsScript.isSouthAsian("我爱你") && !LyricsScript.isSouthAsian("tum hi ho"),
          "lyrics script: South Asian scripts and Urdu are told apart from the rest")
    check(LyricsScript.isRoman("[00:19.00] Kevain tenu mei dikhaawan") && LyricsScript.isRoman("Dil hai, chhota sa")
          && !LyricsScript.isRoman("तुम ही हो") && !LyricsScript.isRoman("আমার সোনার") && !LyricsScript.isRoman("[00:01.00]"),
          "lyrics script: English-letter versions are recognised")
    check(LyricsScript.joinsLetters("আমার") && LyricsScript.joinsLetters("तुम") && LyricsScript.joinsLetters("دل")
          && !LyricsScript.joinsLetters("harbour") && !LyricsScript.joinsLetters("我爱你"),
          "lyrics script: joined scripts are kept whole, separate letters are not")

    // Moving the lyrics: any move on screen or a little past an edge is kept, a wild one stops half a screen out, and
    // zero stays the middle.
    let corner = Layout.clampedOffset(CGPoint(x: -0.55, y: -0.6))
    check(near(corner.x, -0.55) && near(corner.y, -0.6), "lyric offset: a move into a corner, even a little past it, is kept")
    let wild = Layout.clampedOffset(CGPoint(x: 5, y: -5))
    check(near(Layout.defaultCentre.x + wild.x, 1 + Layout.overshoot) && near(Layout.defaultCentre.y + wild.y, -Layout.overshoot),
          "lyric offset: a wild move stops half a screen past the edge")
    check(Layout.clampedOffset(.zero) == .zero, "lyric offset: zero is the middle")

    // Login launch: only the open-app event flagged as a login item keeps the window closed.
    let openEvent = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
                                           targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
    check(!LoginItem.launchedAtLogin(openEvent), "launch: an ordinary open still shows the window")
    check(!LoginItem.launchedAtLogin(nil), "launch: no event means the window shows")
    let asProperty = openEvent.copy() as! NSAppleEventDescriptor
    asProperty.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: keyAEPropData)
    check(LoginItem.launchedAtLogin(asProperty), "launch: a login-item open (flag as the property) keeps the window closed")
    openEvent.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: AEKeyword(keyAELaunchedAsLogInItem))
    check(LoginItem.launchedAtLogin(openEvent), "launch: a login-item open (flag as a parameter) keeps the window closed")

    // Installed-location check for login items.
    check(LoginItem.isInstalledPath("/Applications/Sonic.app", home: "/Users/test"), "login item: /Applications counts as installed")
    check(LoginItem.isInstalledPath("/Users/test/Applications/Sonic.app", home: "/Users/test"), "login item: ~/Applications counts as installed")
    check(LoginItem.isInstalledPath("/Users/test/Applications/Sonic.app", home: "/Users/test/"), "login item: trailing slash on home still matches")
    check(!LoginItem.isInstalledPath("/Applications/../Users/test/Desktop/Sonic.app", home: "/Users/test"), "login item: path traversal out of /Applications does not count")
    check(!LoginItem.isInstalledPath("/Applications/", home: "/Users/test"), "login item: bare /Applications directory does not count")
    check(!LoginItem.isInstalledPath("/Users/test/Desktop/sonic-app/build/Sonic.app", home: "/Users/test"), "login item: Desktop build does not count as installed")
    check(!LoginItem.isInstalledPath("/Volumes/Sonic/Sonic.app", home: "/Users/test"), "login item: DMG volume does not count as installed")

    // Sparkle updater configuration check.
    let validKey = Data(repeating: 0x01, count: 32).base64EncodedString()
    check(AppUpdater.isConfigured(publicKey: validKey, feedURL: "https://github.com/owner/repo/releases/latest/download/appcast.xml"),
          "updater: valid 32-byte key and https feed URL are configured")
    check(AppUpdater.isConfigured(publicKey: validKey, feedURL: "http://127.0.0.1:8000/appcast.xml"),
          "updater: valid key and http feed URL with host are configured")
    check(!AppUpdater.isConfigured(publicKey: "", feedURL: "https://github.com/owner/repo/releases/latest/download/appcast.xml"),
          "updater: empty key is not configured")
    check(!AppUpdater.isConfigured(publicKey: "not-a-valid-key", feedURL: "https://github.com/owner/repo/releases/latest/download/appcast.xml"),
          "updater: invalid base64 key is not configured")
    check(!AppUpdater.isConfigured(publicKey: Data(repeating: 0x01, count: 16).base64EncodedString(), feedURL: "https://github.com/owner/repo/releases/latest/download/appcast.xml"),
          "updater: short key is not configured")
    check(!AppUpdater.isConfigured(publicKey: validKey, feedURL: "https:///appcast.xml"),
          "updater: feed URL without host is not configured")
    check(!AppUpdater.isConfigured(publicKey: validKey, feedURL: "ftp://example.com/appcast.xml"),
          "updater: non-http(s) feed URL is not configured")
    check(AppUpdater.isConfigured, "updater: this build's Info.plist has a valid SUPublicEDKey and SUFeedURL")

    // Extra features metadata: exactly 12 unique descriptors.
    let extraIDs = Set(ExtraFeatureDescriptor.all.map(\.id))
    check(ExtraFeatureDescriptor.all.count == 12 && extraIDs.count == 12,
          "extra features: exactly 12 unique feature descriptors are registered")

    // LRC formatting: metadata headers and centisecond timestamps.
    let sampleLyrics = TimedLyrics(tier: .wordLevel, words: [
        TimedWord(text: "Hello", start: 65.5, end: 66.2, line: 0),
        TimedWord(text: "world", start: 66.2, end: 67.0, line: 0),
        TimedWord(text: "Again", start: 75.0, end: 76.0, line: 1),
    ])
    let sampleTrack = Track(title: "Test Song", artist: "Test Artist", duration: 180)
    let lrc = LyricExporter.formatLRC(lyrics: sampleLyrics, track: sampleTrack)
    check(lrc.contains("[ti:Test Song]") && lrc.contains("[ar:Test Artist]")
          && lrc.contains("[01:05.50]Hello world") && lrc.contains("[01:15.00]Again"),
          "lrc export: formats metadata and timestamps accurately")
    check(sampleLyrics.nextLine(at: 65.8) == "Again", "next line: returns the upcoming lyric line")
    check((sampleLyrics.timeUntilNextLine(at: 70.0) ?? 0) > 4.9, "interlude gap: measures silent time until next line")

    // Per-track sync offset memory: stores non-zero, clears zero, caps max entries.
    var syncDict: [String: Double] = [:]
    syncDict = AppSettings.storePerTrackOffset(2.0, for: "a", in: syncDict, maxEntries: 2)
    syncDict = AppSettings.storePerTrackOffset(-1.0, for: "b", in: syncDict, maxEntries: 2)
    syncDict = AppSettings.storePerTrackOffset(1.0, for: "c", in: syncDict, maxEntries: 2)
    check(syncDict.count == 2 && syncDict["c"] == 1.0, "per-track sync: caps stored offsets at maxEntries")
    syncDict = AppSettings.storePerTrackOffset(0, for: "c", in: syncDict, maxEntries: 2)
    check(syncDict["c"] == nil, "per-track sync: zero removes the stored entry")

    // YouTube metadata cleaning & Chrome AppleScript reply parsing
    let ytm = YouTubeMetadata.clean(rawTitle: "Tum Hi Ho", artist: "Arijit Singh - Topic", channel: "T-Series", site: "music.youtube.com")
    check(ytm.title == "Tum Hi Ho" && ytm.artist == "Arijit Singh", "youtube metadata: strips - Topic on YouTube Music")
    let ytVid = YouTubeMetadata.clean(rawTitle: "The Weeknd - Blinding Lights (Official Video)", artist: "", channel: "TheWeekndVEVO", site: "www.youtube.com")
    check(ytVid.title == "Blinding Lights" && ytVid.artist == "The Weeknd", "youtube metadata: splits Artist - Title and strips (Official Video)")
    let ytPipe = YouTubeMetadata.clean(rawTitle: "Artist - Song [Official Audio] | Lyrics", artist: "", channel: "SomeChannel", site: "www.youtube.com")
    check(ytPipe.title == "Song" && ytPipe.artist == "Artist", "youtube metadata: strips brackets and trailing pipe")
    let ytNoDash = YouTubeMetadata.clean(rawTitle: "Starboy (Official Audio)", artist: "", channel: "TheWeekndVEVO", site: "www.youtube.com")
    check(ytNoDash.title == "Starboy" && ytNoDash.artist == "TheWeeknd", "youtube metadata: falls back to cleaned channel name")

    let sep = "\u{1F}"
    let chromeReply = ["music.youtube.com", "Song", "Artist - Topic", "T-Series", "200000", "12500", "true", "https://i.ytimg.com/vi/abc/hqdefault.jpg"].joined(separator: sep)
    let parsedChrome = PlayerProbe.parseChromeReply(chromeReply, sampledAt: Date())
    check(parsedChrome?.sample.player == Player.youtube.rawValue
          && parsedChrome?.sample.track.artist == "Artist"
          && parsedChrome?.sample.track.duration == 200
          && parsedChrome?.sample.position == 12.5
          && parsedChrome?.sample.isPlaying == true
          && parsedChrome?.artworkURL?.host == "i.ytimg.com",
          "chrome probe: parses valid YouTube reply")
    let badChromeReply = ["www.youtube.com", "Song", "", "Channel", "0", "-1", "true", ""].joined(separator: sep)
    check(PlayerProbe.parseChromeReply(badChromeReply, sampledAt: Date()) == nil, "chrome probe: rejects zero duration / negative position")
    check(PlayerProbe.validatedYouTubeArtworkURL("https://i.ytimg.com/vi/abc/hqdefault.jpg") != nil
          && PlayerProbe.validatedYouTubeArtworkURL("https://evil.example.com/a.jpg") == nil
          && PlayerProbe.validatedYouTubeArtworkURL("http://i.ytimg.com/vi/abc/hqdefault.jpg") == nil,
          "chrome probe: enforces https and allowlisted artwork hosts")

    // LyricFlowDirection: AeroplaneFlowModel reverses Z-depth cleanly between backward->forward and forward->backward.
    let dirTestLyrics = TimedLyrics(tier: .wordLevel, words: [
        TimedWord(text: "One", start: 0.0, end: 0.5, line: 0),
        TimedWord(text: "Two", start: 0.5, end: 1.0, line: 0),
        TimedWord(text: "Three", start: 1.0, end: 1.5, line: 0),
        TimedWord(text: "Four", start: 1.5, end: 2.0, line: 0),
    ])
    let flowCanvas = CGSize(width: 1280, height: 720)
    let flowBand: CGFloat = 400
    let b2f = AeroplaneFlowModel.wordStates(
        in: dirTestLyrics, at: 0.55, canvas: flowCanvas, band: flowBand, scale: 1.0,
        flowDirection: .backwardToForward
    )
    let f2b = AeroplaneFlowModel.wordStates(
        in: dirTestLyrics, at: 0.55, canvas: flowCanvas, band: flowBand, scale: 1.0,
        flowDirection: .forwardToBackward
    )
    let b2fPrevDepth = b2f.first(where: { $0.id == 0 })?.depthOffset
    let b2fNextDepth = b2f.first(where: { $0.id == 2 })?.depthOffset
    let f2bPrevDepth = f2b.first(where: { $0.id == 0 })?.depthOffset
    let f2bNextDepth = f2b.first(where: { $0.id == 2 })?.depthOffset
    let directionsFlipped = (b2fPrevDepth ?? 0) < 0 && (b2fNextDepth ?? 0) > 0
        && (f2bPrevDepth ?? 0) > 0 && (f2bNextDepth ?? 0) < 0
    check(LyricFlowDirection.allCases.count == 2 && directionsFlipped,
          "lyric flow direction: flips Z-depth sign between backward-to-forward and forward-to-backward")
    check(f2b.count <= AeroplaneFlowModel.maxVisibleWords
          && zip(f2b, f2b.dropFirst()).allSatisfy { $0.depthOffset >= $1.depthOffset },
          "lyric flow direction: forward-to-backward keeps bounded back-to-front depth order")

    // ScrollAdjust.GestureFilter: vertical trackpad scroll with initial jitter must NOT activate a slider.
    var filter = ScrollAdjust.GestureFilter()
    let jitterVerticalRejected =
        !filter.shouldConsume(phase: .mayBegin, momentumPhase: [], hasPreciseDeltas: true, deltaX: 0, deltaY: 0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: .began, momentumPhase: [], hasPreciseDeltas: true, deltaX: 0, deltaY: 0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: .changed, momentumPhase: [], hasPreciseDeltas: true, deltaX: 1.0, deltaY: 0.0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: .changed, momentumPhase: [], hasPreciseDeltas: true, deltaX: 0.2, deltaY: -8.0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: .changed, momentumPhase: [], hasPreciseDeltas: true, deltaX: 0.0, deltaY: -12.0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: .ended, momentumPhase: [], hasPreciseDeltas: true, deltaX: 0, deltaY: 0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: [], momentumPhase: .changed, hasPreciseDeltas: true, deltaX: 0, deltaY: -6.0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: [], momentumPhase: .ended, hasPreciseDeltas: true, deltaX: 0, deltaY: 0, inside: true, isEnabled: true)
    check(jitterVerticalRejected && filter.state == .idle,
          "scroll adjust: vertical trackpad scroll with 1px horizontal jitter passes through")

    // Deliberate horizontal trackpad swipe claims ownership and keeps momentum until ended.
    let horizontalOwned =
        !filter.shouldConsume(phase: .began, momentumPhase: [], hasPreciseDeltas: true, deltaX: 0, deltaY: 0, inside: true, isEnabled: true)
        && filter.shouldConsume(phase: .changed, momentumPhase: [], hasPreciseDeltas: true, deltaX: -6.0, deltaY: 0.5, inside: true, isEnabled: true)
        && filter.shouldConsume(phase: .changed, momentumPhase: [], hasPreciseDeltas: true, deltaX: -2.0, deltaY: 5.0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: .ended, momentumPhase: [], hasPreciseDeltas: true, deltaX: 0, deltaY: 0, inside: true, isEnabled: true)
        && filter.shouldConsume(phase: [], momentumPhase: .changed, hasPreciseDeltas: true, deltaX: -3.0, deltaY: 0, inside: true, isEnabled: true)
        && filter.shouldConsume(phase: [], momentumPhase: .ended, hasPreciseDeltas: true, deltaX: 0, deltaY: 0, inside: true, isEnabled: true)
    check(horizontalOwned && filter.state == .idle,
          "scroll adjust: deliberate horizontal trackpad swipe adjusts slider and ends cleanly")

    // Disabled sliders ignore all scroll events, including discrete mouse wheels.
    let disabledIgnored =
        !filter.shouldConsume(phase: .began, momentumPhase: [], hasPreciseDeltas: true, deltaX: -10, deltaY: 0, inside: true, isEnabled: false)
        && !filter.shouldConsume(phase: [], momentumPhase: [], hasPreciseDeltas: false, deltaX: 0, deltaY: 1, inside: true, isEnabled: false)
    check(disabledIgnored, "scroll adjust: disabled sliders ignore trackpad and mouse wheel events")

    // Unphased precise diagonal jitter is rejected; clear horizontal unphased swipe is consumed.
    let unphasedCheck =
        !filter.shouldConsume(phase: [], momentumPhase: [], hasPreciseDeltas: true, deltaX: 1.0, deltaY: 0.8, inside: true, isEnabled: true)
        && filter.shouldConsume(phase: [], momentumPhase: [], hasPreciseDeltas: true, deltaX: 5.0, deltaY: 0.5, inside: true, isEnabled: true)
        && filter.shouldConsume(phase: [], momentumPhase: [], hasPreciseDeltas: false, deltaX: 0, deltaY: 1.0, inside: true, isEnabled: true)
        && !filter.shouldConsume(phase: [], momentumPhase: [], hasPreciseDeltas: false, deltaX: 0, deltaY: 1.0, inside: false, isEnabled: true)
    check(unphasedCheck, "scroll adjust: unphased precise requires horizontal ratio and discrete wheel checks bounds")

    // Horizontal delta helper ignores vertical drift and respects natural scrolling inversion.
    let hDeltaNatural = ScrollAdjust.horizontalChange(deltaX: -40.0, inverted: true, hasPreciseDeltas: true, span: 1.0)
    let hDeltaClassic = ScrollAdjust.horizontalChange(deltaX: -40.0, inverted: false, hasPreciseDeltas: true, span: 1.0)
    check(hDeltaNatural == -0.1 && hDeltaClassic == 0.1,
          "scroll adjust: horizontalChange computes exact signed delta for natural and classic scrolling")

    guard failures == 0 else {
        print("self-check: \(failures) failure(s)")
        exit(1)
    }
    print("self-check passed")
}
