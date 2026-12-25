import Foundation

/// Pure text-to-timing functions: no network, no state. Covered by SelfCheck.swift.
enum LyricsParsing {
    static let lastLineSeconds = 5.0
    static let minLineSeconds = 0.2
    static let secondsPerCharacter = 0.18
    static let lineBaseSeconds = 1.2
    static let maxCreditHeadLength = 13
    static let translationPairingSeconds = 0.5
    // Artist words too common to prove two artists are the same one.
    static let artistNoiseWords: Set<Substring> = ["the", "and", "dj", "feat", "ft", "with", "band", "orchestra"]

    // Credit lines look like "Producer: Someone" / "作词: 某人"; they are metadata, not lyrics.
    private static let creditKeywords = [
        "作词", "作曲", "编曲", "制作", "出品", "混音", "母带", "监制", "录音", "和声", "吉他", "贝斯", "键盘", "鼓", "发行", "词", "曲",
        "producer", "composed", "lyrics by", "written by", "arranged", "mixed by", "mastered by",
    ]

    // Title noise that stops a store title matching a lyrics-database title.
    // Applied to already-lowercased text. The patterns are constants, so a failure to compile is a programmer error.
    private static let titleNoise: [Regex<AnyRegexOutput>] = [
        #"\((feat|ft|with|featuring)[.\s][^)]*\)"#,
        #"\[[^\]]*\]"#,
        #"\((from|theme from|music from)[^)]*\)"#,
        #"\((\d{4} )?(re-?master(ed)?|deluxe|bonus|explicit|single|album|radio)[^)]*\)"#,
        #"\s-\s.*(remix|version|edit|mix|remaster|acoustic|live|instrumental).*$"#,
    ].map { try! Regex($0) }

    /// Lowercased, accent-folded, noise-stripped, alphanumerics-only form used to compare titles and artists.
    static func normalize(_ text: String) -> String {
        func words(_ text: String) -> String {
            String(String.UnicodeScalarView(text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? $0 : " " }))
                .split(separator: " ").joined(separator: " ")
        }
        let folded = text.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        let stripped = words(titleNoise.reduce(folded) { $0.replacing($1, with: " ") })
        // A title that is nothing but "noise", like "(Say It Twice)" or "[Untitled]", keeps its words.
        return stripped.isEmpty ? words(folded) : stripped
    }

    static func isCredit(_ text: String) -> Bool {
        let lowered = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard let colon = lowered.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return false }
        let head = lowered[..<colon].trimmingCharacters(in: .whitespaces)
        return head.count < maxCreditHeadLength && creditKeywords.contains { head.contains($0) }
    }

    // MARK: Word-level ("yrc"): [lineStart,lineDur](wordStart,wordDur,0)word (wordStart,wordDur,0)word …

    static func parseWordLevel(_ text: String) -> [TimedWord] {
        let tag = #/\((\d+),(\d+)(?:,-?\d+)?\)/#
        let lines: [[TimedWord]] = text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.hasPrefix("{"), let header = line.firstIndex(of: "]") else { return nil }
            let body = line[line.index(after: header)...]
            let tags = body.matches(of: tag)
            // Text for a tag runs to the next tag, so words containing "(" survive.
            let words: [TimedWord] = tags.indices.compactMap { index in
                let textEnd = index + 1 < tags.count ? tags[index + 1].range.lowerBound : body.endIndex
                let word = body[tags[index].range.upperBound..<textEnd].trimmingCharacters(in: .whitespaces)
                guard !word.isEmpty, let startMS = Double(tags[index].1), let durationMS = Double(tags[index].2) else { return nil }
                return TimedWord(text: word, start: startMS / 1000, end: (startMS + durationMS) / 1000, line: 0)
            }
            return words.isEmpty || isCredit(words.map(\.text).joined(separator: " ")) ? nil : words
        }
        return clean(numbered(lines))
    }

    // MARK: Line-level (LRC): [mm:ss.xx]text, possibly several time tags per line, plus [offset:+/-ms]

    /// Extracts an LRC `[offset:+/-ms]` header in seconds (positive shifts lyrics earlier, matching LRC spec).
    static func parseLRCOffset(_ text: String) -> Double {
        let pattern = #/\[\s*offset\s*:\s*([+-]?[0-9]+)\s*\]/#
        for raw in text.split(whereSeparator: \.isNewline) {
            if let match = raw.trimmingCharacters(in: .whitespaces).prefixMatch(of: pattern),
               let ms = Double(match.1) {
                // Clamp absurd header values to ±30s so malformed tags never ruin a song.
                return min(30.0, max(-30.0, ms / 1000.0))
            }
        }
        return 0.0
    }

    static func parseLineLevel(_ text: String) -> [(time: Double, text: String)] {
        // [0-9], not \d: \d also matches full-width and other Unicode digits, which Double() cannot read.
        let tag = #/\[([0-9]+):([0-9]+)(?:[.:]([0-9]+))?\]/#
        let inlineWordTag = #/<[0-9]+:[0-9]+(?:[.:][0-9]+)?>/#
        let offsetSeconds = parseLRCOffset(text)
        let entries: [(time: Double, text: String)] = text.split(whereSeparator: \.isNewline).flatMap { raw -> [(time: Double, text: String)] in
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [Double] = []
            while let match = rest.prefixMatch(of: tag) {
                if let minutes = Double(match.1), let seconds = Double("\(match.2).\(match.3 ?? "0")") {
                    times.append(max(0.0, minutes * 60 + seconds - offsetSeconds))
                }
                rest = rest[match.range.upperBound...]
            }
            let lyric = rest.replacing(inlineWordTag, with: "").trimmingCharacters(in: .whitespaces)
            return lyric.isEmpty || isCredit(lyric) ? [] : times.map { ($0, lyric) }
        }
        return entries.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
    }

    /// Parses enhanced LRC lines containing inline `<mm:ss.xx>word` timestamps when present.
    static func parseEnhancedLRC(_ text: String) -> [TimedWord]? {
        let lineTag = #/^\[([0-9]+):([0-9]+)(?:[.:]([0-9]+))?\]/#
        let wordTag = #/<([0-9]+):([0-9]+)(?:[.:]([0-9]+))?>/#
        let offsetSeconds = parseLRCOffset(text)
        var parsedLines: [[TimedWord]] = []
        var sawInlineTag = false

        for raw in text.split(whereSeparator: \.isNewline) {
            let trimmed = Substring(raw.trimmingCharacters(in: .whitespaces))
            guard let lineMatch = trimmed.prefixMatch(of: lineTag),
                  let lm = Double(lineMatch.1),
                  let ls = Double("\(lineMatch.2).\(lineMatch.3 ?? "0")") else { continue }
            let body = trimmed[lineMatch.range.upperBound...]
            let matches = body.matches(of: wordTag)
            guard !matches.isEmpty else { continue }
            sawInlineTag = true
            let lineStart = max(0.0, lm * 60 + ls - offsetSeconds)
            var words: [TimedWord] = []
            for idx in matches.indices {
                guard let wm = Double(matches[idx].1),
                      let ws = Double("\(matches[idx].2).\(matches[idx].3 ?? "0")") else { continue }
                let start = max(0.0, wm * 60 + ws - offsetSeconds)
                let endIndex = idx + 1 < matches.count ? matches[idx + 1].range.lowerBound : body.endIndex
                let token = body[matches[idx].range.upperBound..<endIndex].trimmingCharacters(in: .whitespaces)
                guard !token.isEmpty else { continue }
                let nextStart: Double
                if idx + 1 < matches.count,
                   let nm = Double(matches[idx + 1].1),
                   let ns = Double("\(matches[idx + 1].2).\(matches[idx + 1].3 ?? "0")") {
                    nextStart = max(start + 0.06, nm * 60 + ns - offsetSeconds)
                } else {
                    nextStart = start + max(0.25, Double(token.count) * 0.09)
                }
                words.append(TimedWord(text: token, start: max(lineStart, start), end: nextStart, line: 0))
            }
            if !words.isEmpty && !isCredit(words.map(\.text).joined(separator: " ")) {
                parsedLines.append(words)
            }
        }
        guard sawInlineTag, !parsedLines.isEmpty else { return nil }
        let cleaned = clean(numbered(parsedLines))
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Automatically checks loaded lyrics against the playing track and repairs common sync issues:
    /// - non-monotonic / overlapping / zero-length word timestamps
    /// - lyrics shifted past `track.duration` or starting before `0.0`
    static func autoAlign(_ lyrics: TimedLyrics, to track: Track) -> (lyrics: TimedLyrics, summary: String) {
        guard !lyrics.words.isEmpty else { return (lyrics, "empty") }
        var repairedOverlaps = 0
        var clampedToDuration = false

        var fixed = lyrics.words.map { w -> TimedWord in
            let start = max(0.0, w.start)
            let end = max(start + 0.05, w.end)
            if end != w.end || start != w.start { repairedOverlaps += 1 }
            return TimedWord(text: w.text, start: start, end: end, line: w.line)
        }

        // Ensure strictly non-decreasing starts within each line so word-by-word highlight never jumps backward.
        for i in 1..<fixed.count {
            if fixed[i].line == fixed[i - 1].line && fixed[i].start < fixed[i - 1].start + 0.02 {
                let newStart = fixed[i - 1].start + 0.02
                fixed[i] = TimedWord(text: fixed[i].text, start: newStart, end: max(newStart + 0.05, fixed[i].end), line: fixed[i].line)
                repairedOverlaps += 1
            }
        }

        // If the last lyric finishes well past the track duration, scale gently down only when it's a clear drift.
        if track.duration > 10.0, let firstStart = fixed.first?.start, let lastEnd = fixed.last?.end, lastEnd > track.duration + 1.5 {
            let excess = lastEnd - track.duration
            if excess <= 20.0 {
                let shift = min(firstStart, excess)
                fixed = fixed.map { TimedWord(text: $0.text, start: max(0.0, $0.start - shift), end: max(0.05, $0.end - shift), line: $0.line) }
                clampedToDuration = true
            }
        }

        let first = fixed.first?.start ?? 0
        let last = fixed.last?.end ?? 0
        var notes: [String] = []
        if repairedOverlaps > 0 { notes.append("repaired \(repairedOverlaps) word timings") }
        if clampedToDuration { notes.append("shifted to fit duration") }
        let noteText = notes.isEmpty ? "ok" : notes.joined(separator: ", ")
        return (TimedLyrics(tier: lyrics.tier, words: fixed), String(format: "%@ (span %.1f–%.1fs / %.1fs)", noteText, first, last, track.duration))
    }

    /// Spreads word times across each line by letter count, capped so a line before a long gap does not crawl.
    static func interpolate(_ lines: [(time: Double, text: String)]) -> [TimedWord] {
        let perLine: [[TimedWord]] = lines.indices.map { index in
            let start = lines[index].time
            let next = index + 1 < lines.count ? lines[index + 1].time : start + lastLineSeconds
            let tokens = lines[index].text.split(separator: " ")
            let weights = tokens.map { max(1.0, Double($0.filter { $0.isLetter || $0.isNumber }.count)) }
            let total = weights.reduce(0, +)
            let span = max(minLineSeconds, min(next - start, total * secondsPerCharacter + lineBaseSeconds))
            return tokens.indices.map { word in
                let before = weights[..<word].reduce(0, +)
                return TimedWord(text: String(tokens[word]), start: start + span * before / total,
                                 end: start + span * (before + weights[word]) / total, line: 0)
            }
        }
        return clean(numbered(perLine))
    }

    /// Drops Chinese lines that are a translation printed alongside a non-Chinese original line.
    /// A translation shares its timestamp with the line it translates; a Chinese line that stands alone
    /// in time is real lyrics (a Mandarin song with Latin metadata, or kanji-only Japanese) and is kept.
    static func dropTranslationLines(_ words: [TimedWord], track: Track) -> [TimedWord] {
        func isHan(_ scalar: Unicode.Scalar) -> Bool {
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value) || (0xF900...0xFAFF).contains(scalar.value)
        }
        func isKana(_ scalar: Unicode.Scalar) -> Bool { (0x3040...0x30FF).contains(scalar.value) }
        guard !(track.title + track.artist).unicodeScalars.contains(where: isHan) else { return words }
        let lines = Dictionary(grouping: words, by: \.line)
        func isHanLine(_ lineWords: [TimedWord]) -> Bool {
            let scalars = lineWords.flatMap { $0.text.unicodeScalars }.filter { CharacterSet.alphanumerics.contains($0) }
            return !scalars.isEmpty && !scalars.contains(where: isKana) && scalars.filter(isHan).count * 2 > scalars.count
        }
        let originalStarts = lines.values.filter { !isHanLine($0) }.compactMap { $0.map(\.start).min() }
        let translated = Set(lines.compactMap { line, lineWords -> Int? in
            guard isHanLine(lineWords), let start = lineWords.map(\.start).min() else { return nil }
            return originalStarts.contains { abs($0 - start) <= translationPairingSeconds } ? line : nil
        })
        return translated.isEmpty ? words : words.filter { !translated.contains($0.line) }
    }

    // MARK: Helpers

    /// Numbers lines in start order. Words stay grouped by line, so overlapping lines (duets) do not interleave.
    private static func numbered(_ lines: [[TimedWord]]) -> [TimedWord] {
        lines.filter { !$0.isEmpty }.enumerated()
            .sorted { ($0.element[0].start, $0.offset) < ($1.element[0].start, $1.offset) }
            .enumerated().flatMap { index, line in
                line.element.map { TimedWord(text: $0.text, start: $0.start, end: $0.end, line: index) }
            }
    }

    /// Removes full-width brackets and glues punctuation-only tokens onto the word before them.
    private static func clean(_ words: [TimedWord]) -> [TimedWord] {
        words.reduce(into: [TimedWord]()) { cleaned, word in
            let text = word.text.replacingOccurrences(of: "（", with: "").replacingOccurrences(of: "）", with: "")
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return }
            let hasAlphanumeric = text.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
            if hasAlphanumeric {
                cleaned.append(TimedWord(text: text, start: word.start, end: word.end, line: word.line))
            } else if let previous = cleaned.last, previous.line == word.line {
                cleaned[cleaned.count - 1] = TimedWord(text: previous.text + text, start: previous.start,
                                                       end: max(previous.end, word.end), line: previous.line)
            }
        }
    }
}

/// Cleans noisy YouTube and YouTube Music titles/channels into track title + artist for lyric lookup.
enum YouTubeMetadata {
    private static let noisePatterns: [Regex<AnyRegexOutput>] = [
        #"\s*\([^)]*(official|music video|lyric|lyrics|audio|visualizer|mv|m/v|4k|hd|full song|video)[^)]*\)"#,
        #"\s*\[[^\]]*(official|music video|lyric|lyrics|audio|visualizer|mv|m/v|4k|hd|full song|video)[^\]]*\]"#,
        #"\s*\|.*$"#,
    ].map { try! Regex($0).ignoresCase() }

    private static let channelSuffixes = [
        #"\s*-\s*Topic$"#,
        #"\s*Official$"#,
        #"VEVO$"#,
    ].map { try! Regex($0).ignoresCase() }

    static func clean(rawTitle: String, artist: String?, channel: String?, site: String) -> (title: String, artist: String) {
        let cleanedChannel = stripChannel(channel ?? "")
        let cleanedArtist = stripChannel(artist ?? "")

        // YouTube Music provides clean MediaSession title + artist directly.
        if site.lowercased().contains("music.youtube.com"), !cleanedArtist.isEmpty {
            return (stripNoise(rawTitle), cleanedArtist)
        }

        let strippedTitle = stripNoise(rawTitle)
        for separator in [" - ", " – ", " — "] {
            if let range = strippedTitle.range(of: separator) {
                let left = strippedTitle[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let right = strippedTitle[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !left.isEmpty, !right.isEmpty {
                    let chosenArtist = (!cleanedArtist.isEmpty && cleanedArtist.lowercased() != cleanedChannel.lowercased())
                        ? cleanedArtist : left
                    return (right, chosenArtist)
                }
            }
        }
        return (strippedTitle, !cleanedArtist.isEmpty ? cleanedArtist : cleanedChannel)
    }

    private static func stripNoise(_ text: String) -> String {
        let cleaned = noisePatterns.reduce(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            $0.replacing($1, with: "")
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripChannel(_ text: String) -> String {
        let cleaned = channelSuffixes.reduce(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            $0.replacing($1, with: "")
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
