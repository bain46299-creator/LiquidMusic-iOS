import Foundation
import AVFoundation
import UIKit

enum SourceError: LocalizedError {
    case invalidURL
    case missingServerConfig(String)
    case emptyResult(String)
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "接口地址格式无效"
        case .missingServerConfig(let m): return m
        case .emptyResult(let m): return m
        case .networkFailure(let m): return m
        }
    }
}

struct LocalImportReport {
    var tracks: [Track] = []
    var failures: [String] = []
}

/// Multi-platform music source engine supporting NetEase Cloud Music, Bodian/Kuwo aggregators,
/// Apple iTunes public live search, M3U/M3U8 & JSON playlists, custom search APIs, and local lossless audio.
actor MusicSourceService {
    static let shared = MusicSourceService()

    private let gdStudioBase = "https://music-api.gdstudio.xyz/api.php"
    private let metingBase = "https://api.injahow.cn/meting/"

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 25
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
        ]
        return URLSession(configuration: cfg)
    }()

    private func response(from url: URL, referer: String? = nil) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        guard PlaybackRules.remoteURL(url.absoluteString) != nil else { throw SourceError.invalidURL }
        var req = URLRequest(url: url)
        if let referer { req.setValue(referer, forHTTPHeaderField: "Referer") }
        let (data, reply) = try await session.data(for: req)
        try Task.checkCancellation()
        guard let http = reply as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError.networkFailure("音源暂时无法访问，请检查地址和服务状态。")
        }
        return (data, reply)
    }

    // MARK: - JSON value helpers

    /// JSONSerialization values are not always String: NSNull must not become
    /// "<null>" and NSNumber 123 must not become "123.0".
    private func stringValue(_ value: Any?) -> String? {
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? NSNumber {
            let double = number.doubleValue
            if double == Double(Int64(double)) {
                return String(Int64(double))
            }
            return String(double)
        }
        return nil
    }

    private func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private func validatedStream(_ raw: String?) -> String? {
        guard let raw, let url = PlaybackRules.remoteURL(upgradeHTTPS(raw)) else { return nil }
        return url.absoluteString
    }

    // MARK: - 1. NetEase Cloud Music (Zero-Config Built-in + Optional Self-Hosted NetEaseCloudMusicApi)

    func testNeteaseConnection(baseURL: String) async throws -> String {
        let clean = normalizeBase(baseURL)
        if clean.isEmpty {
            let probe = try await searchNeteaseDirect(query: "晴天", limit: 1)
            return probe.isEmpty ? "内置网易云通道已就绪" : "内置网易云免配置通道连接成功"
        }
        guard let url = URL(string: "\(clean)/search/hot") else { throw SourceError.invalidURL }
        _ = try await response(from: url)
        return "自建网易云 API 连接成功"
    }

    func importNeteasePlaylist(input: String, config: SourceConfig) async throws -> [Track] {
        guard let playlistId = extractNeteasePlaylistId(from: input) else {
            throw SourceError.emptyResult("未能识别网易云歌单 ID，请粘贴分享链接或纯数字 ID（如 3778678）")
        }

        // 1) Self-hosted NetEaseCloudMusicApi if configured
        let clean = normalizeBase(config.neteaseApiBase)
        if !clean.isEmpty, let url = URL(string: "\(clean)/playlist/track/all?id=\(playlistId)&limit=50"),
           let (data, _) = try? await response(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let songs = json["songs"] as? [[String: Any]], !songs.isEmpty {
            let parsed = songs.compactMap { parseNeteaseSong($0) }
            if !parsed.isEmpty { return parsed }
        }
        try Task.checkCancellation()

        // 2) Built-in zero-config Meting playlist (returns tracks + direct playable audio/pic/lrc)
        if let meting = try? await fetchMetingPlaylist(server: "netease", playlistId: playlistId), !meting.isEmpty {
            return meting
        }
        try Task.checkCancellation()

        // 3) Direct NetEase v6 playlist detail fallback
        guard let directURL = URL(string: "https://music.163.com/api/v6/playlist/detail?id=\(playlistId)&n=40") else {
            throw SourceError.invalidURL
        }
        let (data, _) = try await response(from: directURL, referer: "https://music.163.com/")
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let playlist = json?["playlist"] as? [String: Any]
        let songs = playlist?["tracks"] as? [[String: Any]] ?? []
        guard !songs.isEmpty else {
            throw SourceError.emptyResult("歌单为空或未公开，请到官方网页扫码查看")
        }
        let parsed = Array(songs.prefix(40)).compactMap { parseNeteaseSong($0) }
        guard !parsed.isEmpty else {
            throw SourceError.emptyResult("歌单为空或未公开，请到官方网页扫码查看")
        }
        return parsed
    }

    func searchNetease(query: String, config: SourceConfig) async throws -> [Track] {
        let clean = normalizeBase(config.neteaseApiBase)
        let encoded = PlaybackRules.encoded(query)

        // 1) Self-hosted NetEaseCloudMusicApi if configured
        if !clean.isEmpty, let url = URL(string: "\(clean)/cloudsearch?keywords=\(encoded)&limit=20&type=1"),
           let (data, _) = try? await response(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let result = json["result"] as? [String: Any],
           let songs = result["songs"] as? [[String: Any]], !songs.isEmpty {
            let parsed = songs.compactMap { parseNeteaseSong($0) }
            if !parsed.isEmpty { return parsed }
        }
        try Task.checkCancellation()

        // 2) Built-in direct NetEase search (no rate limit + high-res cover!)
        if let direct = try? await searchNeteaseDirect(query: query, limit: 20), !direct.isEmpty {
            return direct
        }
        try Task.checkCancellation()

        // 3) GDStudio NetEase aggregator fallback
        let fallback = try await searchGDStudio(query: query, source: "netease", targetType: .netease, quality: config.bodianQuality)
        guard !fallback.isEmpty else { throw SourceError.emptyResult("未找到网易云歌曲，请换个关键词再试。") }
        return fallback
    }

    private func searchNeteaseDirect(query: String, limit: Int) async throws -> [Track] {
        let encoded = PlaybackRules.encoded(query)
        guard let url = URL(string: "https://music.163.com/api/cloudsearch/pc?s=\(encoded)&type=1&limit=\(limit)&offset=0") else {
            throw SourceError.invalidURL
        }
        let (data, _) = try await response(from: url, referer: "https://music.163.com/")
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let result = json?["result"] as? [String: Any]
        let songs = result?["songs"] as? [[String: Any]] ?? []
        return songs.compactMap { parseNeteaseSong($0) }
    }

    func resolveNeteasePlayback(songId: Int, title: String = "", artist: String = "", config: SourceConfig) async -> (url: String?, lrc: String?) {
        let clean = normalizeBase(config.neteaseApiBase)
        var resolvedURL: String?
        var resolvedLrc: String?
        // Lyrics fetch in parallel with stream resolution, not after it.
        async let officialLyric = fetchNeteaseLyric(songId: songId)

        // 1) Self-hosted NetEaseCloudMusicApi if configured
        if !clean.isEmpty, let url = URL(string: "\(clean)/song/url/v1?id=\(songId)&level=exhigh"),
           let (data, _) = try? await response(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let arr = json["data"] as? [[String: Any]],
           let first = arr.first,
           let raw = stringValue(first["url"]) {
            resolvedURL = validatedStream(raw)
        }
        if Task.isCancelled { return (nil, nil) }

        // 2) Built-in GDStudio NetEase 320k/FLAC stream resolver
        if resolvedURL == nil {
            let br = config.bodianQuality.isEmpty ? "320" : config.bodianQuality
            resolvedURL = await fetchGDStudioStreamURL(source: "netease", id: "\(songId)", br: br)
        }

        // 3) Built-in Meting NetEase resolver fallback
        if resolvedURL == nil, !Task.isCancelled {
            resolvedURL = await probeRedirectAudioURL("\(metingBase)?server=netease&type=url&id=\(songId)")
        }

        // 4) Cross-source fallback (Tencent/JOOX) when unavailable on NetEase
        if resolvedURL == nil, !title.isEmpty, !Task.isCancelled {
            let cross = await crossResolveViaTencent(title: title, artist: artist, br: config.bodianQuality)
            resolvedURL = cross.url
            if resolvedLrc == nil { resolvedLrc = cross.lrc }
        }

        if let lyric = await officialLyric {
            resolvedLrc = lyric
        }
        return (resolvedURL, resolvedLrc)
    }

    private func fetchNeteaseLyric(songId: Int) async -> String? {
        guard let lrcURL = URL(string: "https://music.163.com/api/song/lyric?id=\(songId)&lv=1&tv=-1"),
              let (data, _) = try? await response(from: lrcURL, referer: "https://music.163.com/"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lrcObj = json["lrc"] as? [String: Any] else { return nil }
        return stringValue(lrcObj["lyric"])
    }

    // MARK: - 1B. QQ Music (Zero-Config Built-in Tencent/JOOX 320k + Meting Playlist)

    func searchQQMusic(query: String, config: SourceConfig) async throws -> [Track] {
        if let joox = try? await searchGDStudio(query: query, source: "joox", targetType: .qq, quality: config.bodianQuality), !joox.isEmpty {
            return joox
        }
        try Task.checkCancellation()
        if let tencent = try? await searchGDStudio(query: query, source: "tencent", targetType: .qq, quality: config.bodianQuality), !tencent.isEmpty {
            return tencent
        }
        throw SourceError.emptyResult("QQ 音乐聚合通道暂时繁忙，请 10 秒后重试或在首页打开官方 QQ 音乐扫码听歌。")
    }

    func importQQPlaylist(input: String) async throws -> [Track] {
        guard let playlistId = extractNeteasePlaylistId(from: input) else {
            throw SourceError.emptyResult("未能识别 QQ 音乐歌单 ID，请粘贴分享链接或纯数字 ID（如 7812286666）")
        }
        let list = try await fetchMetingPlaylist(server: "tencent", playlistId: playlistId)
        guard !list.isEmpty else {
            throw SourceError.emptyResult("未获取到 QQ 音乐歌单曲目，请确认歌单已公开或使用官方扫码听歌")
        }
        return list
    }

    func resolveQQPlayback(track: Track, config: SourceConfig) async -> (url: String?, lrc: String?, art: String?) {
        let br = config.bodianQuality.isEmpty ? "320" : config.bodianQuality
        var streamURL: String?
        var lrcText: String?
        var artURL: String?

        if let aggSrc = track.aggregatorSource, let aggId = track.aggregatorId, !aggId.isEmpty {
            async let stream = fetchGDStudioStreamURL(source: aggSrc, id: aggId, br: br)
            async let lyric = fetchGDStudioLyric(source: aggSrc, id: aggId)
            streamURL = await stream
            lrcText = await lyric
            if track.artworkURL == nil, let picId = track.aggregatorPicId, !picId.isEmpty, !Task.isCancelled {
                artURL = await fetchGDStudioPic(source: aggSrc, picId: picId)
            }
        }

        if streamURL == nil, let raw = track.audioURL, raw.contains("meting"), !Task.isCancelled {
            streamURL = await probeRedirectAudioURL(raw)
        }

        if streamURL == nil, !Task.isCancelled {
            let cross = await crossResolveViaTencent(title: track.title, artist: track.artist, br: br)
            streamURL = cross.url
            if lrcText == nil { lrcText = cross.lrc }
            if artURL == nil { artURL = cross.art }
        }

        if lrcText == nil, let lrcStr = track.lyricURL, !Task.isCancelled {
            lrcText = await fetchRemoteLyrics(urlString: lrcStr)
        }

        return (validatedStream(streamURL), lrcText, artURL)
    }

    func fetchRemoteLyrics(urlString: String) async -> String? {
        guard let url = PlaybackRules.remoteURL(urlString),
              let (data, _) = try? await response(from: url),
              let text = String(data: data, encoding: .utf8),
              text.contains("[") else { return nil }
        return text
    }

    // MARK: - 2. Bodian Music (波点 / 酷我聚合源)

    func searchBodian(query: String, config: SourceConfig) async throws -> [Track] {
        let clean = normalizeBase(config.bodianApiBase)
        let encoded = PlaybackRules.encoded(query)
        if !clean.isEmpty, clean.contains("{query}"), let url = URL(string: clean.replacingOccurrences(of: "{query}", with: encoded)),
           let (data, _) = try? await response(from: url) {
            let parsed = parseAggregatorList(data, source: .bodian, label: "波点音乐", aggSource: "kuwo")
            if !parsed.isEmpty { return parsed }
        }
        try Task.checkCancellation()
        if let kuwo = try? await searchGDStudio(query: query, source: "kuwo", targetType: .bodian, quality: config.bodianQuality), !kuwo.isEmpty {
            return kuwo
        }
        try Task.checkCancellation()
        let fallback = try await searchGDStudio(query: query, source: "netease", targetType: .bodian, quality: config.bodianQuality)
        guard !fallback.isEmpty else { throw SourceError.emptyResult("未找到波点歌曲，请换个关键词再试。") }
        return fallback
    }

    func resolveBodianPlayback(bodianId: String, source: String = "netease", config: SourceConfig) async -> (url: String?, lrc: String?) {
        let br = config.bodianQuality.isEmpty ? "320" : config.bodianQuality
        async let stream = fetchGDStudioStreamURL(source: source, id: bodianId, br: br)
        async let lyric = fetchGDStudioLyric(source: source, id: bodianId)
        let u = await stream
        let l = await lyric
        return (validatedStream(u), l)
    }

    // MARK: - Internal GDStudio & Meting Helpers

    private func searchGDStudio(query: String, source: String, targetType: MusicSourceType, quality: String) async throws -> [Track] {
        let encoded = PlaybackRules.encoded(query)
        guard let url = URL(string: "\(gdStudioBase)?types=search&source=\(source)&name=\(encoded)&count=20&pages=1") else {
            throw SourceError.invalidURL
        }
        let (data, _) = try await response(from: url)
        return parseAggregatorList(
            data,
            source: targetType,
            label: targetType == .qq ? "QQ音乐" : (targetType == .netease ? "网易云" : "波点音乐"),
            aggSource: source
        )
    }

    private func parseAggregatorList(_ data: Data, source: MusicSourceType, label: String, aggSource: String) -> [Track] {
        guard let rawObj = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let list: [[String: Any]]
        if let arr = rawObj as? [[String: Any]] {
            list = arr
        } else if let dict = rawObj as? [String: Any] {
            list = (dict["data"] as? [[String: Any]]) ?? (dict["list"] as? [[String: Any]]) ?? []
        } else {
            list = []
        }

        let builtIn: BuiltInArtwork = (source == .qq) ? .qqGreen : (source == .netease ? .neteaseRed : .bodianBlue)
        let parsed: [Track] = list.compactMap { item in
            guard let title = stringValue(item["name"]) ?? stringValue(item["title"]) else { return nil }
            let artist: String
            if let arr = item["artist"] as? [String], !arr.isEmpty {
                artist = arr.joined(separator: " / ")
            } else if let arr = item["artist"] as? [[String: Any]] {
                let names = arr.compactMap { stringValue($0["name"]) }
                artist = names.isEmpty ? label : names.joined(separator: " / ")
            } else {
                artist = stringValue(item["artist"]) ?? stringValue(item["author"]) ?? label
            }
            let rawId = stringValue(item["id"]) ?? stringValue(item["url_id"]) ?? stringValue(item["rid"])
            let picId = stringValue(item["pic_id"])
            let directURL = validatedStream(stringValue(item["url"]))
            var artURL = validatedStream(stringValue(item["pic"]))
            if artURL == nil, let picId, !picId.isEmpty {
                if aggSource == "joox" {
                    artURL = "https://image.joox.com/JOOXcover/0/\(picId)/500"
                } else if aggSource == "tencent" {
                    artURL = "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(picId).jpg"
                }
            }
            let stableID = rawId.map { "\(source.rawValue)-\(aggSource)-\($0)" }
                ?? PlaybackRules.stableID(prefix: "\(source.rawValue)-\(aggSource)", parts: [title, artist, directURL ?? ""])

            return Track(
                id: stableID,
                title: title,
                artist: artist,
                album: stringValue(item["album"]) ?? label,
                source: source,
                sourceLabel: label,
                qualityLabel: "320kbps HQ",
                category: source.rawValue,
                artworkURL: artURL,
                localArtworkPath: nil,
                builtInArtwork: builtIn,
                audioURL: directURL,
                localAudioPath: nil,
                neteaseId: source == .netease ? rawId.flatMap { Int($0) } : nil,
                bodianId: source == .bodian ? rawId : nil,
                aggregatorSource: aggSource,
                aggregatorId: rawId,
                aggregatorPicId: picId,
                lyricURL: nil,
                lrcText: "[00:00.00]\(title) — \(artist)\n[00:05.00]正在加载同步歌词…",
                synthProfile: nil
            )
        }
        return PlaybackRules.unique(parsed, id: { $0.id })
    }

    private func fetchMetingPlaylist(server: String, playlistId: String) async throws -> [Track] {
        guard let url = URL(string: "\(metingBase)?server=\(server)&type=playlist&id=\(playlistId)") else {
            throw SourceError.invalidURL
        }
        let (data, _) = try await response(from: url)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]], !arr.isEmpty else { return [] }

        let isQQ = (server == "tencent")
        let sourceType: MusicSourceType = isQQ ? .qq : .netease
        let label = isQQ ? "QQ音乐" : "网易云"
        let builtIn: BuiltInArtwork = isQQ ? .qqGreen : .neteaseRed

        let parsed: [Track] = Array(arr.prefix(40)).compactMap { item in
            guard let name = stringValue(item["name"]) ?? stringValue(item["title"]) else { return nil }
            let artist = stringValue(item["artist"]) ?? stringValue(item["author"]) ?? label
            let rawAudio = validatedStream(stringValue(item["url"]))
            let rawPic = validatedStream(stringValue(item["pic"]))
            let rawLrc = validatedStream(stringValue(item["lrc"]))
            let extractedId = rawAudio.flatMap { URLComponents(string: $0)?.queryItems?.first(where: { $0.name == "id" })?.value }
            let neId = (!isQQ) ? extractedId.flatMap { Int($0) } : nil
            let stableID = extractedId.map { "mt-\(server)-\($0)" }
                ?? PlaybackRules.stableID(prefix: "mt-\(server)", parts: [name, artist, rawAudio ?? ""])

            return Track(
                id: stableID,
                title: name,
                artist: artist,
                album: isQQ ? "QQ音乐歌单" : "网易云歌单",
                source: sourceType,
                sourceLabel: label,
                qualityLabel: "320kbps HQ",
                category: sourceType.rawValue,
                artworkURL: rawPic,
                localArtworkPath: nil,
                builtInArtwork: builtIn,
                audioURL: isQQ ? nil : rawAudio,
                localAudioPath: nil,
                neteaseId: neId,
                bodianId: nil,
                aggregatorSource: isQQ ? "tencent" : "netease",
                aggregatorId: extractedId,
                aggregatorPicId: nil,
                lyricURL: rawLrc,
                lrcText: "[00:00.00]\(name) — \(artist)\n[00:05.00]正在加载同步歌词…",
                synthProfile: nil
            )
        }
        return PlaybackRules.unique(parsed, id: { $0.id })
    }

    private func fetchGDStudioStreamURL(source: String, id: String, br: String) async -> String? {
        // FLAC (999) is often unavailable; degrade 999 -> 320 -> 128.
        let ladder: [String]
        switch br {
        case "999": ladder = ["999", "320", "128"]
        case "320": ladder = ["320", "128"]
        default: ladder = [br]
        }
        for quality in ladder {
            if Task.isCancelled { return nil }
            let encId = PlaybackRules.encoded(id)
            guard let url = URL(string: "\(gdStudioBase)?types=url&source=\(source)&id=\(encId)&br=\(quality)"),
                  let (data, _) = try? await response(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let stream = validatedStream(stringValue(json["url"])) else { continue }
            return stream
        }
        return nil
    }

    private func fetchGDStudioLyric(source: String, id: String) async -> String? {
        let encId = PlaybackRules.encoded(id)
        guard let url = URL(string: "\(gdStudioBase)?types=lyric&source=\(source)&id=\(encId)"),
              let (data, _) = try? await response(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lyric = stringValue(json["lyric"]) else { return nil }
        return lyric
    }

    private func fetchGDStudioPic(source: String, picId: String) async -> String? {
        if source == "joox" { return "https://image.joox.com/JOOXcover/0/\(picId)/500" }
        let encId = PlaybackRules.encoded(picId)
        guard let url = URL(string: "\(gdStudioBase)?types=pic&source=\(source)&id=\(encId)&size=500"),
              let (data, _) = try? await response(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = validatedStream(stringValue(json["url"])) else { return nil }
        return raw
    }

    private func crossResolveViaTencent(title: String, artist: String, br: String) async -> (url: String?, lrc: String?, art: String?) {
        let firstArtist = artist.components(separatedBy: CharacterSet(charactersIn: "/&、,")).first?.trimmingCharacters(in: .whitespaces) ?? ""
        let query = firstArtist.isEmpty ? title : "\(title) \(firstArtist)"
        guard let candidates = try? await searchGDStudio(query: query, source: "joox", targetType: .qq, quality: br),
              !Task.isCancelled else { return (nil, nil, nil) }
        // Never play a different song just because it ranked first.
        let ranked = candidates
            .map { (track: $0, score: PlaybackRules.matchScore(title: title, artist: artist, candidateTitle: $0.title, candidateArtist: $0.artist)) }
            .sorted { $0.score > $1.score }
        guard let best = ranked.first, best.score >= 0.7,
              let aggId = best.track.aggregatorId else { return (nil, nil, nil) }
        async let stream = fetchGDStudioStreamURL(source: "joox", id: aggId, br: br)
        async let lyric = fetchGDStudioLyric(source: "joox", id: aggId)
        let streamURL = await stream
        let lrc = await lyric
        return (validatedStream(streamURL), lrc, best.track.artworkURL)
    }

    private func probeRedirectAudioURL(_ urlString: String) async -> String? {
        guard let url = PlaybackRules.remoteURL(urlString) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        guard let (_, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let finalURL = http.url?.absoluteString else { return nil }
        let mime = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if mime.contains("audio") || mime.contains("octet-stream") || finalURL.contains(".mp3") || finalURL.contains(".m4a") || finalURL.contains(".flac") {
            return upgradeHTTPS(finalURL)
        }
        return nil
    }

    // MARK: - 3. Apple iTunes Public Live Search (Works Out-of-the-Box!)

    func searchITunes(query: String) async throws -> [Track] {
        let encoded = PlaybackRules.encoded(query)
        guard let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=song&limit=20&country=CN") else {
            throw SourceError.invalidURL
        }
        let (data, _) = try await response(from: url)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = json?["results"] as? [[String: Any]] ?? []
        let parsed: [Track] = items.compactMap { item -> Track? in
            guard let preview = validatedStream(stringValue(item["previewUrl"])) else { return nil }
            let name = stringValue(item["trackName"]) ?? "未知曲目"
            let artist = stringValue(item["artistName"]) ?? "Apple Music"
            let album = stringValue(item["collectionName"]) ?? "单曲"
            let art = stringValue(item["artworkUrl100"])?.replacingOccurrences(of: "100x100bb", with: "512x512bb")
            let stableID = intValue(item["trackId"]).map { "it-\($0)" }
                ?? PlaybackRules.stableID(prefix: "it", parts: [name, artist, preview])
            return Track(
                id: stableID,
                title: name,
                artist: artist,
                album: album,
                source: .itunes,
                sourceLabel: "iTunes 试听",
                qualityLabel: "试听片段",
                category: "bodian",
                artworkURL: validatedStream(art),
                localArtworkPath: nil,
                builtInArtwork: .hits,
                audioURL: preview,
                localAudioPath: nil,
                neteaseId: nil,
                bodianId: nil,
                lrcText: "[00:00.00]\(name) — \(artist)\n[00:05.00]专辑：\(album)\n[00:10.00]Apple iTunes 实时试听流",
                synthProfile: nil
            )
        }
        return PlaybackRules.unique(parsed, id: { $0.id })
    }

    // MARK: - 4. Custom Generic Search API ({query})

    func searchCustomAPI(query: String, template: String) async throws -> [Track] {
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SourceError.missingServerConfig("请先配置自定义搜索 API 模板")
        }
        let encoded = PlaybackRules.encoded(query)
        let finalStr = trimmed.contains("{query}")
            ? trimmed.replacingOccurrences(of: "{query}", with: encoded)
            : "\(trimmed)\(trimmed.contains("?") ? "&" : "?")q=\(encoded)"
        guard let url = URL(string: finalStr) else { throw SourceError.invalidURL }

        let (data, _) = try await response(from: url)
        let obj = try JSONSerialization.jsonObject(with: data)
        let arr: [[String: Any]]
        if let a = obj as? [[String: Any]] {
            arr = a
        } else if let d = obj as? [String: Any] {
            arr = (d["data"] as? [[String: Any]])
                ?? (d["results"] as? [[String: Any]])
                ?? (d["songs"] as? [[String: Any]])
                ?? []
        } else {
            arr = []
        }

        let parsed: [Track] = arr.compactMap { item in
            guard let title = stringValue(item["title"]) ?? stringValue(item["name"]) else { return nil }
            let artist = stringValue(item["artist"]) ?? stringValue(item["author"]) ?? stringValue(item["singer"]) ?? "自定义 API"
            let rawURL = validatedStream(stringValue(item["url"]) ?? stringValue(item["audioUrl"]) ?? stringValue(item["src"]))
            guard let rawURL else { return nil }
            let cover = validatedStream(stringValue(item["cover"]) ?? stringValue(item["pic"]))
            return Track(
                id: PlaybackRules.stableID(prefix: "cust", parts: [title, artist, rawURL]),
                title: title,
                artist: artist,
                album: stringValue(item["album"]) ?? "自定义源",
                source: .custom,
                sourceLabel: "自定义 API",
                qualityLabel: "Stream",
                category: "custom",
                artworkURL: cover,
                localArtworkPath: nil,
                builtInArtwork: .violetDream,
                audioURL: rawURL,
                localAudioPath: nil,
                neteaseId: nil,
                bodianId: nil,
                lrcText: stringValue(item["lrc"]) ?? "[00:00.00]\(title) — \(artist)",
                synthProfile: nil
            )
        }
        return PlaybackRules.unique(parsed, id: { $0.id })
    }

    // MARK: - 5. M3U / M3U8 & JSON & Text Playlist Parsing

    func parseM3UOrJSON(_ text: String) -> [Track] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) {
            let arr: [[String: Any]]
            if let a = obj as? [[String: Any]] {
                arr = a
            } else if let d = obj as? [String: Any] {
                arr = (d["tracks"] as? [[String: Any]]) ?? (d["list"] as? [[String: Any]]) ?? []
            } else {
                arr = []
            }
            let parsed: [Track] = arr.compactMap { item -> Track? in
                guard let u = validatedStream(stringValue(item["url"]) ?? stringValue(item["audioUrl"])) else { return nil }
                let title = stringValue(item["title"]) ?? stringValue(item["name"]) ?? "JSON 曲目"
                let artist = stringValue(item["artist"]) ?? stringValue(item["author"]) ?? "自定义歌单"
                return Track(
                    id: PlaybackRules.stableID(prefix: "json", parts: [title, artist, u]),
                    title: title,
                    artist: artist,
                    album: stringValue(item["album"]) ?? "JSON 导入",
                    source: .custom,
                    sourceLabel: "JSON 源",
                    qualityLabel: "Stream",
                    category: "custom",
                    artworkURL: validatedStream(stringValue(item["cover"]) ?? stringValue(item["pic"])),
                    localArtworkPath: nil,
                    builtInArtwork: .violetDream,
                    audioURL: u,
                    localAudioPath: nil,
                    neteaseId: nil,
                    bodianId: nil,
                    lrcText: stringValue(item["lrc"]) ?? "",
                    synthProfile: nil
                )
            }
            return PlaybackRules.unique(parsed, id: { $0.id })
        }

        var tracks: [Track] = []
        var pendingTitle: String?
        for rawLine in trimmed.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#EXTINF") {
                if let comma = line.firstIndex(of: ",") {
                    pendingTitle = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
                }
            } else if !line.hasPrefix("#"), let stream = validatedStream(line) {
                let title = pendingTitle ?? "M3U8 曲目"
                tracks.append(Track(
                    id: PlaybackRules.stableID(prefix: "m3u", parts: [title, stream]),
                    title: title,
                    artist: "M3U / M3U8 歌单",
                    album: "网络电台与直链",
                    source: .custom,
                    sourceLabel: "M3U8",
                    qualityLabel: "Live Stream",
                    category: "radio",
                    artworkURL: nil,
                    localArtworkPath: nil,
                    builtInArtwork: .hits,
                    audioURL: stream,
                    localAudioPath: nil,
                    neteaseId: nil,
                    bodianId: nil,
                    lrcText: "[00:00.00]\(title)\n[00:05.00]M3U8 网络流媒体播放",
                    synthProfile: nil
                ))
                pendingTitle = nil
            }
        }
        return PlaybackRules.unique(tracks, id: { $0.id })
    }

    func parseBodianTextList(_ text: String) -> [Track] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let parsed: [Track] = lines.enumerated().map { idx, line in
            let parts = line.components(separatedBy: " - ")
            let title = parts.first?.trimmingCharacters(in: .whitespaces) ?? line
            let artist = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : "波点导入歌单"
            return Track(
                id: PlaybackRules.stableID(prefix: "bd-txt", parts: [title, artist]),
                title: title,
                artist: artist,
                album: "波点自定义歌单",
                source: .bodian,
                sourceLabel: "波点音乐",
                qualityLabel: "320kbps HQ",
                category: "bodian",
                artworkURL: nil,
                localArtworkPath: nil,
                builtInArtwork: idx % 2 == 0 ? .bodianBlue : .bodianGold,
                audioURL: nil,
                localAudioPath: nil,
                neteaseId: nil,
                bodianId: nil,
                lrcText: "[00:00.00]\(title) — \(artist)\n[00:05.00]来自波点音乐批量歌单导入",
                synthProfile: SynthProfile(
                    bpm: Double(94 + (idx % 5) * 6),
                    rootHz: Double(220 + (idx % 4) * 28),
                    scale: [0, 2, 4, 7, 9, 12],
                    mood: "pop",
                    duration: 34
                )
            )
        }
        return PlaybackRules.unique(parsed, id: { $0.id })
    }

    // MARK: - 6. Local Audio Import with AVAsset Metadata & Cover Extraction

    func importLocalFiles(urls: [URL]) async -> [Track] {
        await importLocalFilesWithReport(urls: urls).tracks
    }

    func importLocalFilesWithReport(urls: [URL]) async -> LocalImportReport {
        var report = LocalImportReport()
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let importDir = docs.appendingPathComponent("ImportedAudio", isDirectory: true)
        try? fm.createDirectory(at: importDir, withIntermediateDirectories: true)

        var lrcByStem: [String: String] = [:]
        var audioFiles: [(url: URL, stem: String, size: Int64)] = []
        var seenKeys: Set<String> = []
        let supported = ["mp3", "flac", "wav", "m4a", "aac", "aiff", "aif", "caf", "mp4"]
        let unsupported = ["ogg", "opus", "wma", "ape", "dsf", "dff", "mid", "midi"]

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            let ext = url.pathExtension.lowercased()
            if ext == "lrc" {
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    lrcByStem[url.deletingPathExtension().lastPathComponent.lowercased()] = text
                } else {
                    report.failures.append("\(url.lastPathComponent)：歌词文件读取失败")
                }
            } else if supported.contains(ext) {
                let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
                let key = "\(url.lastPathComponent.lowercased())|\(size)"
                if seenKeys.contains(key) {
                    report.failures.append("\(url.lastPathComponent)：重复文件，已跳过")
                } else {
                    seenKeys.insert(key)
                    let stem = url.deletingPathExtension().lastPathComponent
                    let destName = PlaybackRules.stableID(prefix: "file", parts: [url.lastPathComponent, String(size)])
                        + "_" + url.lastPathComponent
                    let dest = importDir.appendingPathComponent(destName)
                    if fm.fileExists(atPath: dest.path) {
                        audioFiles.append((dest, stem, size))
                    } else {
                        do {
                            try fm.copyItem(at: url, to: dest)
                            audioFiles.append((dest, stem, size))
                        } catch {
                            report.failures.append("\(url.lastPathComponent)：复制失败（\(error.localizedDescription)）")
                        }
                    }
                }
            } else if unsupported.contains(ext) {
                report.failures.append("\(url.lastPathComponent)：AVPlayer 不支持 .\(ext) 格式，请先转换为 MP3 / M4A / FLAC")
            } else if !ext.isEmpty {
                report.failures.append("\(url.lastPathComponent)：不支持的文件类型")
            }
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        for file in audioFiles {
            let asset = AVURLAsset(url: file.url)
            var title = file.stem
            var artist = "本地曲库"
            var album = "本地音乐"
            var coverPath: String?

            if let items = try? await asset.load(.commonMetadata) {
                for item in items {
                    guard let key = item.commonKey else { continue }
                    if key == .commonKeyTitle, let v = try? await item.load(.stringValue), !v.isEmpty {
                        title = v
                    } else if key == .commonKeyArtist, let v = try? await item.load(.stringValue), !v.isEmpty {
                        artist = v
                    } else if key == .commonKeyAlbumName, let v = try? await item.load(.stringValue), !v.isEmpty {
                        album = v
                    } else if key == .commonKeyArtwork, let data = try? await item.load(.dataValue), !data.isEmpty {
                        let imgURL = importDir.appendingPathComponent(
                            PlaybackRules.stableID(prefix: "cover", parts: [file.url.lastPathComponent]) + ".jpg")
                        if (try? data.write(to: imgURL)) != nil {
                            coverPath = imgURL.path
                        }
                    }
                }
            }

            let extUpper = file.url.pathExtension.uppercased()
            report.tracks.append(Track(
                id: PlaybackRules.stableID(prefix: "loc", parts: [file.url.lastPathComponent, String(file.size)]),
                title: title,
                artist: artist,
                album: album,
                source: .local,
                sourceLabel: "本地 \(extUpper)",
                qualityLabel: extUpper,
                category: "local",
                artworkURL: nil,
                localArtworkPath: coverPath,
                builtInArtwork: .violetDream,
                audioURL: nil,
                localAudioPath: file.url.path,
                neteaseId: nil,
                bodianId: nil,
                lrcText: lrcByStem[file.stem.lowercased()] ?? "",
                synthProfile: nil
            ))
        }
        report.tracks = PlaybackRules.unique(report.tracks, id: { $0.id })
        return report
    }

    // MARK: - Helpers

    private func parseNeteaseSong(_ s: [String: Any]) -> Track? {
        guard let id = intValue(s["id"]) else { return nil }
        let name = stringValue(s["name"]) ?? "未知歌曲"
        let artists = (s["ar"] as? [[String: Any]] ?? []).compactMap { stringValue($0["name"]) }
        let artist = artists.isEmpty ? "网易云歌手" : artists.joined(separator: " / ")
        let al = s["al"] as? [String: Any]
        let album = stringValue(al?["name"]) ?? "网易云音乐"
        var pic: String?
        if let rawPic = stringValue(al?["picUrl"]), let base = validatedStream(rawPic) {
            pic = base + (base.contains("?") ? "&" : "?") + "param=800y800"
        }
        return Track(
            id: "ne-live-\(id)",
            title: name,
            artist: artist,
            album: album,
            source: .netease,
            sourceLabel: "网易云",
            qualityLabel: "320kbps HQ",
            category: "netease",
            artworkURL: pic,
            localArtworkPath: nil,
            builtInArtwork: .neteaseRed,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: id,
            bodianId: nil,
            lrcText: "[00:00.00]\(name) — \(artist)\n[00:05.00]正在从网易云音乐加载同步歌词...",
            synthProfile: nil
        )
    }

    private func extractNeteasePlaylistId(from input: String) -> String? {
        PlaybackRules.playlistID(from: input)
    }

    private func normalizeBase(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    private func upgradeHTTPS(_ url: String) -> String {
        if url.hasPrefix("http://") {
            return "https://" + url.dropFirst(7)
        }
        return url
    }
}
