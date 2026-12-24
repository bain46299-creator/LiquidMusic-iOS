import Foundation

enum OfficialMusic: String, CaseIterable, Identifiable {
    case netease, qq
    var id: String { rawValue }
    var title: String { self == .netease ? "网易云音乐" : "QQ 音乐" }
    var host: String { self == .netease ? "music.163.com" : "y.qq.com" }
    var home: URL { URL(string: "https://" + host + "/")! }
    var libraryPath: String { self == .netease ? "/my/" : "/n/ryqq_v2/profile" }
    var profileID: UUID {
        UUID(uuidString: self == .netease ? "BB03DC92-AD61-4284-8899-86248B4C9750" :
            "44D386E7-6F09-4820-8F5C-F8C8EEED593C")!
    }
    // Limit top-level documents and windows. Provider-served embedded frames
    // remain subject to WebKit's native cross-origin protections.
    func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let h = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        let allowed = self == .netease
            ? ["music.163.com", "s.music.163.com", "reg.163.com", "dl.reg.163.com", "passport.163.com"]
            : ["y.qq.com", "i.y.qq.com", "graph.qq.com", "xui.ptlogin2.qq.com",
               "ssl.xui.ptlogin2.qq.com", "ssl.ptlogin2.qq.com", "ptlogin2.qq.com",
               "accounts.qq.com", "open.weixin.qq.com", "open.work.weixin.qq.com"]
        return allowed.contains(h)
    }
}

enum PlaybackRules {
    static func successor(index: Int, count: Int, loop: Bool) -> Int? {
        guard index >= 0, index < count else { return nil }
        if index + 1 < count { return index + 1 }
        return loop ? 0 : nil
    }

    static func unique<T>(_ tracks: [T], id: (T) -> String) -> [T] {
        var seen = Set<String>()
        return tracks.filter { seen.insert(id($0)).inserted }
    }

    static func encoded(_ value: String) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: safe) ?? ""
    }

    static func remoteURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), let host = url.host, !host.isEmpty,
              ["http","https"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    /// Upgrades provider artwork thumbnails to a hi-res variant so the
    /// full-screen cover is sharp: NetEase (music.126.net) gets
    /// param=800y800 (replacing any existing param, other query items
    /// kept), QQ (y.gtimg.cn) T002R<w>x<h> becomes T002R800x800.
    /// http is upgraded to https; other hosts pass through unchanged.
    static func hiResArtworkURL(_ value: String?) -> URL? {
        guard var text = value, !text.isEmpty else { return nil }
        if text.hasPrefix("http://") {
            text = "https://" + text.dropFirst(7)
        }
        guard let url = remoteURL(text), let host = url.host?.lowercased(),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        if host == "music.126.net" || host.hasSuffix(".music.126.net") {
            var items = (components.queryItems ?? []).filter { $0.name != "param" }
            items.append(URLQueryItem(name: "param", value: "800y800"))
            components.queryItems = items
        } else if host == "y.gtimg.cn" {
            components.path = components.path.replacingOccurrences(
                of: #"T002R\d+x\d+"#, with: "T002R800x800", options: .regularExpression)
        }
        return components.url
    }

    // iOS can give Documents a new container UUID on an upgrade.
    // Only a plain file name directly inside ImportedAudio is accepted, so a
    // crafted ".." component can never escape the import directory.
    static func importedPath(_ original: String?, documents: URL? = nil) -> String? {
        guard let original, !original.isEmpty else { return nil }
        let components = original.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !components.contains(".."), !components.contains("."),
              let name = components.last, !name.isEmpty,
              components.count >= 2, components[components.count - 2] == "ImportedAudio",
              let root = documents ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return nil }
        return root.appendingPathComponent("ImportedAudio", isDirectory: true)
            .appendingPathComponent(name).path
    }

    // MARK: - Stable identifiers

    /// Deterministic FNV-1a identifier. The same song imported twice keeps the
    /// same id, so favorites / recents / dedup survive re-imports.
    static func stableID(prefix: String, parts: [String]) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in parts.joined(separator: "\u{1f}").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return prefix + "-" + String(hash, radix: 16)
    }

    // MARK: - Cross-source matching

    static func normalizedText(_ value: String) -> String {
        var text = value.lowercased()
        for marker in ["（", "(", "【", "["] {
            if let range = text.range(of: marker) {
                text = String(text[..<range.lowerBound])
            }
        }
        var result = ""
        result.unicodeScalars.append(contentsOf: text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        return result
    }

    /// 0...1 similarity between the requested song and a candidate from
    /// another source. Title dominates; artist breaks ties.
    static func matchScore(title: String, artist: String,
                           candidateTitle: String, candidateArtist: String) -> Double {
        let wantedTitle = normalizedText(title)
        let gotTitle = normalizedText(candidateTitle)
        guard !wantedTitle.isEmpty, !gotTitle.isEmpty else { return 0 }
        var titleScore = 0.0
        if wantedTitle == gotTitle {
            titleScore = 1.0
        } else if gotTitle.contains(wantedTitle) || wantedTitle.contains(gotTitle) {
            titleScore = 0.8
        }
        let wantedArtist = normalizedText(artist.components(separatedBy: CharacterSet(charactersIn: "/&、,")).first ?? artist)
        let gotArtist = normalizedText(candidateArtist)
        var artistScore = 0.5
        if !wantedArtist.isEmpty, !gotArtist.isEmpty {
            if wantedArtist == gotArtist {
                artistScore = 1.0
            } else if gotArtist.contains(wantedArtist) || wantedArtist.contains(gotArtist) {
                artistScore = 0.8
            } else {
                artistScore = 0.0
            }
        }
        return titleScore * 0.75 + artistScore * 0.25
    }

    static func isAcceptableMatch(title: String, artist: String,
                                  candidateTitle: String, candidateArtist: String) -> Bool {
        matchScore(title: title, artist: artist,
                   candidateTitle: candidateTitle, candidateArtist: candidateArtist) >= 0.7
    }

    // MARK: - Playlist id extraction

    /// Prefer an explicit playlist context (playlist?id= / disstid= /
    /// playlist/<id>) over any long number that happens to be in the text.
    static func playlistID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed.allSatisfy({ $0.isNumber }), trimmed.count >= 5 {
            return trimmed
        }
        let patterns = [#"(?:playlist|disstid)[^0-9]{0,24}?id=(\d+)"#,
                        #"disstid=(\d+)"#,
                        #"playlist/(\d+)"#,
                        #"[?&#]id=(\d+)"#,
                        #"(\d{6,})"#]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let range = Range(match.range(at: 1), in: trimmed) {
                return String(trimmed[range])
            }
        }
        return nil
    }

    // MARK: - Lyrics

    struct ParsedLyric: Equatable {
        let time: Double
        let text: String
    }

    /// Parses LRC text, skipping [ti:]/[ar:]/[al:]/[by:]/[length:] metadata,
    /// applying [offset:] (milliseconds; positive offset shifts lyrics
    /// earlier, per the LRC convention), and stripping word-level
    /// <mm:ss.xx> karaoke tags.
    static func parseLyrics(_ raw: String) -> [ParsedLyric] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var offset = 0.0
        let stampPattern = #"\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]"#
        let stampRegex = try? NSRegularExpression(pattern: stampPattern)
        let wordTagRegex = try? NSRegularExpression(pattern: #"<\d{1,3}:\d{2}(?:\.\d{1,3})?>"#)
        // NetEase karaoke (klyric) word timing: (startMs,durationMs)word
        let klyricTagRegex = try? NSRegularExpression(pattern: #"\(\d+,\d+(?:,\d+)?\)"#)
        let metaRegex = try? NSRegularExpression(pattern: #"\[(ti|ar|al|by|length|re|ve):[^\]]*\]"#, options: [.caseInsensitive])
        let offsetRegex = try? NSRegularExpression(pattern: #"\[offset:\s*([+-]?\d+)\s*\]"#, options: [.caseInsensitive])
        var result: [ParsedLyric] = []
        var untimed: [String] = []

        for line in trimmed.components(separatedBy: .newlines) {
            let nsLine = line as NSString
            let full = NSRange(location: 0, length: nsLine.length)
            if let offsetRegex, let match = offsetRegex.firstMatch(in: line, range: full),
               match.range(at: 1).location != NSNotFound {
                offset = (Double(nsLine.substring(with: match.range(at: 1))) ?? 0) / 1000.0
                continue
            }
            var text = line
            if let metaRegex {
                text = metaRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
            }
            let matches = stampRegex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
            if let stampRegex {
                text = stampRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
            }
            if let wordTagRegex {
                text = wordTagRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
            }
            if let klyricTagRegex {
                text = klyricTagRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
            }
            text = text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            if matches.isEmpty {
                untimed.append(text)
            } else {
                // Ranges from the cleaned text may not map back to the raw
                // line, so re-scan the original line for the timestamps.
                let rawMatches = stampRegex?.matches(in: line, range: full) ?? []
                for match in rawMatches {
                    let minutes = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                    let seconds = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                    var fraction = 0.0
                    if match.range(at: 3).location != NSNotFound {
                        let digits = nsLine.substring(with: match.range(at: 3)).padding(toLength: 3, withPad: "0", startingAt: 0)
                        fraction = (Double(digits) ?? 0) / 1000.0
                    }
                    result.append(ParsedLyric(time: minutes * 60 + seconds + fraction, text: text))
                }
            }
        }
        if result.isEmpty {
            return untimed.enumerated().map { ParsedLyric(time: Double($0.offset) * 4.5, text: $0.element) }
        }
        return result
            .map { ParsedLyric(time: max(0, $0.time - offset), text: $0.text) }
            .sorted { $0.time < $1.time }
    }

    /// Index of the lyric line active at `time`: the last line whose
    /// timestamp is <= time, or 0 before the first line. Binary search so
    /// long lyrics stay cheap at 4 updates/second.
    static func activeLyricIndex(times: [Double], at time: Double) -> Int {
        guard !times.isEmpty else { return 0 }
        var lo = 0
        var hi = times.count - 1
        var answer = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if times[mid] <= time {
                answer = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return answer
    }

    /// QQ's official lyric endpoint returns HTML-escaped text
    /// (&apos; &#39; &quot; &amp; &lt; &gt; &#10; ...). Decode it so the
    /// lyrics page never shows raw entities.
    static func decodeHTMLEntities(_ value: String) -> String {
        var text = value
        let named = ["&apos;": "'", "&#39;": "'", "&quot;": "\"",
                     "&lt;": "<", "&gt;": ">", "&nbsp;": " "]
        for (entity, replacement) in named {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        if let regex = try? NSRegularExpression(pattern: #"&#(\d{1,6});"#) {
            var result = ""
            var cursor = text.startIndex
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text),
                      let digits = Range(match.range(at: 1), in: text),
                      let code = UInt32(text[digits]),
                      let scalar = UnicodeScalar(code) else { continue }
                result += text[cursor..<range.lowerBound]
                result.unicodeScalars.append(scalar)
                cursor = range.upperBound
            }
            result += text[cursor...]
            text = result
        }
        // &amp; last so "&amp;apos;" stays a literal "&apos;".
        return text.replacingOccurrences(of: "&amp;", with: "&")
    }

    // MARK: - Official QQ / NetEase endpoints (pure URL building)

    /// QQ album artwork from an album mid, hi-res variant.
    static func qqArtworkURL(albumMid: String?) -> String? {
        guard let albumMid, !albumMid.isEmpty,
              albumMid.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return "https://y.gtimg.cn/music/photo_new/T002R800x800M000\(albumMid).jpg"
    }

    /// File names QQ's vkey service expects, best quality first:
    /// C400 = AAC 128k, M500 = MP3 128k, M800 = MP3 320k (VIP).
    static func qqStreamFilenames(songMid: String, preferHighQuality: Bool) -> [String] {
        guard !songMid.isEmpty else { return [] }
        return preferHighQuality
            ? ["M800\(songMid).mp3", "C400\(songMid).m4a", "M500\(songMid).mp3"]
            : ["C400\(songMid).m4a", "M500\(songMid).mp3"]
    }

    /// NetEase official player URL endpoint (web API). With the user's
    /// own MUSIC_U cookie attached this returns their entitled stream;
    /// without login it still serves free songs.
    static func neteasePlayerURLString(songId: Int, bitrate: Int) -> String {
        "https://music.163.com/api/song/enhance/player/url?id=\(songId)&ids=%5B\(songId)%5D&br=\(bitrate)"
    }

    /// Builds a Cookie header from web-view cookies, keeping only those
    /// whose domain matches the request host (exact or parent domain).
    /// Cookies for other sites are never forwarded.
    static func cookieHeader(cookies: [(name: String, value: String, domain: String)],
                             forHost host: String) -> String? {
        let target = host.lowercased()
        var seen = Set<String>()
        var pairs: [String] = []
        for cookie in cookies {
            var domain = cookie.domain.lowercased()
            if domain.hasPrefix(".") { domain.removeFirst() }
            guard !cookie.name.isEmpty, !domain.isEmpty,
                  target == domain || target.hasSuffix("." + domain),
                  seen.insert(cookie.name).inserted else { continue }
            pairs.append("\(cookie.name)=\(cookie.value)")
        }
        return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
    }

    /// Clamps a seek target so seeking to the very end cannot trigger the
    /// end-of-track handler by accident.
    static func clampedSeek(_ seconds: Double, duration: Double) -> Double? {
        guard seconds.isFinite, duration.isFinite, duration > 0 else { return nil }
        return max(0, min(max(0, duration - 0.5), seconds))
    }
}
