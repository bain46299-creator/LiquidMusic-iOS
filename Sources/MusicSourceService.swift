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
        guard PlaybackRules.remoteURL(url.absoluteString) != nil else { throw SourceError.invalidURL }
        var req = URLRequest(url: url)
        if let referer { req.setValue(referer, forHTTPHeaderField: "Referer") }
        let (data, reply) = try await session.data(for: req)
        guard let http = reply as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError.networkFailure("音源暂时无法访问，请检查地址和服务状态。")
        }
        return (data, reply)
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
            return songs.compactMap { parseNeteaseSong($0) }
        }

        // 2) Built-in zero-config Meting playlist (returns tracks + direct playable audio/pic/lrc)
        if let meting = try? await fetchMetingPlaylist(server: "netease", playlistId: playlistId), !meting.isEmpty {
            return meting
        }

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
        return Array(songs.prefix(40)).compactMap { parseNeteaseSong($0) }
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
            return songs.compactMap { parseNeteaseSong($0) }
        }

        // 2) Built-in direct NetEase search (no rate limit + high-res cover!)
        if let direct = try? await searchNeteaseDirect(query: query, limit: 20), !direct.isEmpty {
            return direct
        }

        // 3) GDStudio NetEase aggregator fallback
        return try await searchGDStudio(query: query, source: "netease", targetType: .netease, quality: config.bodianQuality)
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

        // 1) Self-hosted NetEaseCloudMusicApi if configured
        if !clean.isEmpty, let url = URL(string: "\(clean)/song/url/v1?id=\(songId)&level=exhigh"),
           let (data, _) = try? await response(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let arr = json["data"] as? [[String: Any]],
           let first = arr.first,
           let raw = first["url"] as? String, !raw.isEmpty {
            resolvedURL = upgradeHTTPS(raw)
        }

        // 2) Built-in GDStudio NetEase 320k/FLAC stream resolver
        if resolvedURL == nil {
            let br = config.bodianQuality.isEmpty ? "320" : config.bodianQuality
            resolvedURL = await fetchGDStudioStreamURL(source: "netease", id: "\(songId)", br: br)
        }

        // 3) Built-in Meting NetEase resolver fallback
        if resolvedURL == nil {
            resolvedURL = await probeRedirectAudioURL("\(metingBase)?server=netease&type=url&id=\(songId)")
        }

        // 4) Cross-source fallback (Tencent/JOOX) when unavailable on NetEase
        if resolvedURL == nil, !title.isEmpty {
            let cross = await crossResolveViaTencent(title: title, artist: artist, br: config.bodianQuality)
            resolvedURL = cross.url
            if resolvedLrc == nil { resolvedLrc = cross.lrc }
        }

        // 5) Direct official NetEase synced lyrics
        if let lrcURL = URL(string: "https://music.163.com/api/song/lyric?id=\(songId)&lv=1&tv=-1"),
           let (data, _) = try? await response(from: lrcURL, referer: "https://music.163.com/"),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let lrcObj = json["lrc"] as? [String: Any],
           let lyric = lrcObj["lyric"] as? String, !lyric.isEmpty {
            resolvedLrc = lyric
        }
        return (resolvedURL, resolvedLrc)
    }

    // MARK: - 1B. QQ Music (Zero-Config Built-in Tencent/JOOX 320k + Meting Playlist)

    func searchQQMusic(query: String, config: SourceConfig) async throws -> [Track] {
        if let joox = try? await searchGDStudio(query: query, source: "joox", targetType: .qq, quality: config.bodianQuality), !joox.isEmpty {
            return joox
        }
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
            streamURL = await fetchGDStudioStreamURL(source: aggSrc, id: aggId, br: br)
            lrcText = await fetchGDStudioLyric(source: aggSrc, id: aggId)
            if track.artworkURL == nil, let picId = track.aggregatorPicId, !picId.isEmpty {
                artURL = await fetchGDStudioPic(source: aggSrc, picId: picId)
            }
        }

        if streamURL == nil, let raw = track.audioURL, raw.contains("meting") {
            streamURL = await probeRedirectAudioURL(raw)
        }

        if streamURL == nil {
            let cross = await crossResolveViaTencent(title: track.title, artist: track.artist, br: br)
            streamURL = cross.url
            if lrcText == nil { lrcText = cross.lrc }
            if artURL == nil { artURL = cross.art }
        }

        if lrcText == nil, let lrcStr = track.lyricURL, let url = URL(string: lrcStr),
           let (data, _) = try? await response(from: url),
           let text = String(data: data, encoding: .utf8), text.contains("[") {
            lrcText = text
        }

        return (streamURL, lrcText, artURL)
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
        if !clean.isEmpty, clean.contains("{query}"), let url = URL(string: clean.replacingOccurrences(of: "{query}", with: encoded)) {
            let (data, _) = try await response(from: url)
            return parseAggregatorList(data, source: .bodian, label: "波点音乐", aggSource: "kuwo")
        }
        if let kuwo = try? await searchGDStudio(query: query, source: "kuwo", targetType: .bodian, quality: config.bodianQuality), !kuwo.isEmpty {
            return kuwo
        }
        return try await searchGDStudio(query: query, source: "netease", targetType: .bodian, quality: config.bodianQuality)
    }

    func resolveBodianPlayback(bodianId: String, source: String = "netease", config: SourceConfig) async -> (url: String?, lrc: String?) {
        let br = config.bodianQuality.isEmpty ? "320" : config.bodianQuality
        let u = await fetchGDStudioStreamURL(source: source, id: bodianId, br: br)
        let l = await fetchGDStudioLyric(source: source, id: bodianId)
        return (u, l)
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
        return list.enumerated().compactMap { idx, item in
            guard let title = (item["name"] as? String) ?? (item["title"] as? String), !title.isEmpty else { return nil }
            let artist: String
            if let arr = item["artist"] as? [String] {
                artist = arr.joined(separator: " / ")
            } else {
                artist = (item["artist"] as? String) ?? (item["author"] as? String) ?? label
            }
            let rawId = item["id"] ?? item["url_id"] ?? item["rid"] ?? idx
            let trackIdStr = "\(rawId)"
            let picId = (item["pic_id"] as? String) ?? item["pic_id"].map { "\($0)" }
            let directURL = (item["url"] as? String).flatMap { $0.isEmpty ? nil : upgradeHTTPS($0) }
            var artURL = (item["pic"] as? String).flatMap { $0.isEmpty ? nil : upgradeHTTPS($0) }
            if artURL == nil, let picId, !picId.isEmpty {
                if aggSource == "joox" {
                    artURL = "https://image.joox.com/JOOXcover/0/\(picId)/500"
                } else if aggSource == "tencent" {
                    artURL = "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(picId).jpg"
                }
            }

            return Track(
                id: "\(source.rawValue)-\(aggSource)-\(trackIdStr)",
                title: title,
                artist: artist,
                album: (item["album"] as? String) ?? label,
                source: source,
                sourceLabel: label,
                qualityLabel: "320kbps HQ",
                category: source.rawValue,
                artworkURL: artURL,
                localArtworkPath: nil,
                builtInArtwork: builtIn,
                audioURL: directURL,
                localAudioPath: nil,
                neteaseId: source == .netease ? Int(trackIdStr) : nil,
                bodianId: source == .bodian ? trackIdStr : nil,
                aggregatorSource: aggSource,
                aggregatorId: trackIdStr,
                aggregatorPicId: picId,
                lyricURL: nil,
                lrcText: "[00:00.00]\(title) — \(artist)\n[00:05.00]正在加载同步歌词…",
                synthProfile: nil
            )
        }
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

        return Array(arr.prefix(40)).enumerated().compactMap { idx, item in
            guard let name = (item["name"] as? String) ?? (item["title"] as? String), !name.isEmpty else { return nil }
            let artist = (item["artist"] as? String) ?? (item["author"] as? String) ?? label
            let rawAudio = (item["url"] as? String).flatMap { $0.isEmpty ? nil : upgradeHTTPS($0) }
            let rawPic = (item["pic"] as? String).flatMap { $0.isEmpty ? nil : upgradeHTTPS($0) }
            let rawLrc = (item["lrc"] as? String).flatMap { $0.isEmpty ? nil : upgradeHTTPS($0) }
            let extractedId = rawAudio.flatMap { URLComponents(string: $0)?.queryItems?.first(where: { $0.name == "id" })?.value }
            let neId = (!isQQ) ? extractedId.flatMap { Int($0) } : nil

            return Track(
                id: "mt-\(server)-\(extractedId ?? "\(idx)")",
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
    }

    private func fetchGDStudioStreamURL(source: String, id: String, br: String) async -> String? {
        let encId = PlaybackRules.encoded(id)
        guard let url = URL(string: "\(gdStudioBase)?types=url&source=\(source)&id=\(encId)&br=\(br)"),
              let (data, _) = try? await response(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["url"] as? String, !raw.isEmpty, raw.hasPrefix("http") else { return nil }
        return upgradeHTTPS(raw)
    }

    private func fetchGDStudioLyric(source: String, id: String) async -> String? {
        let encId = PlaybackRules.encoded(id)
        guard let url = URL(string: "\(gdStudioBase)?types=lyric&source=\(source)&id=\(encId)"),
              let (data, _) = try? await response(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lyric = json["lyric"] as? String, !lyric.isEmpty else { return nil }
        return lyric
    }

    private func fetchGDStudioPic(source: String, picId: String) async -> String? {
        if source == "joox" { return "https://image.joox.com/JOOXcover/0/\(picId)/500" }
        let encId = PlaybackRules.encoded(picId)
        guard let url = URL(string: "\(gdStudioBase)?types=pic&source=\(source)&id=\(encId)&size=500"),
              let (data, _) = try? await response(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["url"] as? String, !raw.isEmpty else { return nil }
        return upgradeHTTPS(raw)
    }

    private func crossResolveViaTencent(title: String, artist: String, br: String) async -> (url: String?, lrc: String?, art: String?) {
        let firstArtist = artist.components(separatedBy: CharacterSet(charactersIn: "/&、,")).first?.trimmingCharacters(in: .whitespaces) ?? ""
        let query = firstArtist.isEmpty ? title : "\(title) \(firstArtist)"
        guard let candidates = try? await searchGDStudio(query: query, source: "joox", targetType: .qq, quality: br),
              let match = candidates.first,
              let aggId = match.aggregatorId else { return (nil, nil, nil) }
        let stream = await fetchGDStudioStreamURL(source: "joox", id: aggId, br: br)
        let lrc = await fetchGDStudioLyric(source: "joox", id: aggId)
        return (stream, lrc, match.artworkURL)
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
        return items.compactMap { item -> Track? in
            guard let preview = item["previewUrl"] as? String, !preview.isEmpty else { return nil }
            let trackId = item["trackId"] as? Int ?? Int.random(in: 10000...999999)
            let name = item["trackName"] as? String ?? "未知曲目"
            let artist = item["artistName"] as? String ?? "Apple Music"
            let album = item["collectionName"] as? String ?? "单曲"
            let art = (item["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100bb", with: "512x512bb")
            return Track(
                id: "it-\(trackId)",
                title: name,
                artist: artist,
                album: album,
                source: .itunes,
                sourceLabel: "iTunes 试听",
                qualityLabel: "试听片段",
                category: "bodian",
                artworkURL: art,
                localArtworkPath: nil,
                builtInArtwork: .hits,
                audioURL: upgradeHTTPS(preview),
                localAudioPath: nil,
                neteaseId: nil,
                bodianId: nil,
                lrcText: "[00:00.00]\(name) — \(artist)\n[00:05.00]专辑：\(album)\n[00:10.00]Apple iTunes 实时试听流",
                synthProfile: nil
            )
        }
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

        return arr.enumerated().map { idx, item in
            let title = (item["title"] as? String) ?? (item["name"] as? String) ?? "自定义曲目 \(idx + 1)"
            let artist = (item["artist"] as? String) ?? (item["author"] as? String) ?? (item["singer"] as? String) ?? "自定义 API"
            let rawURL = (item["url"] as? String) ?? (item["audioUrl"] as? String) ?? (item["src"] as? String)
            let cover = (item["cover"] as? String) ?? (item["pic"] as? String)
            return Track(
                id: "cust-\(idx)-\(Int(Date().timeIntervalSince1970))",
                title: title,
                artist: artist,
                album: (item["album"] as? String) ?? "自定义源",
                source: .custom,
                sourceLabel: "自定义 API",
                qualityLabel: "Stream",
                category: "custom",
                artworkURL: cover.map { upgradeHTTPS($0) },
                localArtworkPath: nil,
                builtInArtwork: .violetDream,
                audioURL: rawURL.map { upgradeHTTPS($0) },
                localAudioPath: nil,
                neteaseId: nil,
                bodianId: nil,
                lrcText: (item["lrc"] as? String) ?? "[00:00.00]\(title) — \(artist)",
                synthProfile: nil
            )
        }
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
            return arr.enumerated().compactMap { idx, item -> Track? in
                guard let u = (item["url"] as? String) ?? (item["audioUrl"] as? String), !u.isEmpty else { return nil }
                return Track(
                    id: "json-\(Int(Date().timeIntervalSince1970))-\(idx)",
                    title: (item["title"] as? String) ?? (item["name"] as? String) ?? "JSON 曲目 \(idx + 1)",
                    artist: (item["artist"] as? String) ?? (item["author"] as? String) ?? "自定义歌单",
                    album: (item["album"] as? String) ?? "JSON 导入",
                    source: .custom,
                    sourceLabel: "JSON 源",
                    qualityLabel: "Stream",
                    category: "custom",
                    artworkURL: (item["cover"] as? String) ?? (item["pic"] as? String),
                    localArtworkPath: nil,
                    builtInArtwork: .violetDream,
                    audioURL: upgradeHTTPS(u),
                    localAudioPath: nil,
                    neteaseId: nil,
                    bodianId: nil,
                    lrcText: (item["lrc"] as? String) ?? "",
                    synthProfile: nil
                )
            }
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
            } else if !line.hasPrefix("#"), (line.hasPrefix("http://") || line.hasPrefix("https://")) {
                let title = pendingTitle ?? "M3U8 曲目 \(tracks.count + 1)"
                tracks.append(Track(
                    id: "m3u-\(Int(Date().timeIntervalSince1970))-\(tracks.count)",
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
                    audioURL: line,
                    localAudioPath: nil,
                    neteaseId: nil,
                    bodianId: nil,
                    lrcText: "[00:00.00]\(title)\n[00:05.00]M3U8 网络流媒体播放",
                    synthProfile: nil
                ))
                pendingTitle = nil
            }
        }
        return tracks
    }

    func parseBodianTextList(_ text: String) -> [Track] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.enumerated().map { idx, line in
            let parts = line.components(separatedBy: " - ")
            let title = parts.first?.trimmingCharacters(in: .whitespaces) ?? line
            let artist = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : "波点导入歌单"
            return Track(
                id: "bd-txt-\(Int(Date().timeIntervalSince1970))-\(idx)",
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
    }

    // MARK: - 6. Local Audio Import with AVAsset Metadata & Cover Extraction

    func importLocalFiles(urls: [URL]) async -> [Track] {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let importDir = docs.appendingPathComponent("ImportedAudio", isDirectory: true)
        try? fm.createDirectory(at: importDir, withIntermediateDirectories: true)

        var lrcByStem: [String: String] = [:]
        var audioURLs: [URL] = []

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let ext = url.pathExtension.lowercased()
            if ext == "lrc" {
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    lrcByStem[url.deletingPathExtension().lastPathComponent.lowercased()] = text
                }
            } else if ["mp3", "flac", "wav", "m4a", "aac", "ogg", "alac", "aiff"].contains(ext) {
                let dest = importDir.appendingPathComponent("\(UUID().uuidString.prefix(8))_\(url.lastPathComponent)")
                if (try? fm.copyItem(at: url, to: dest)) != nil {
                    audioURLs.append(dest)
                }
            }
        }

        var imported: [Track] = []
        for fileURL in audioURLs {
            let asset = AVURLAsset(url: fileURL)
            let originalName = fileURL.deletingPathExtension().lastPathComponent
            let cleanStem = originalName.contains("_") ? String(originalName.dropFirst(9)) : originalName
            var title = cleanStem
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
                        let imgURL = importDir.appendingPathComponent("cover_\(UUID().uuidString.prefix(8)).jpg")
                        if (try? data.write(to: imgURL)) != nil {
                            coverPath = imgURL.path
                        }
                    }
                }
            }

            let extUpper = fileURL.pathExtension.uppercased()
            let quality = extUpper
            let matchedLrc = lrcByStem[cleanStem.lowercased()] ?? ""

            imported.append(Track(
                id: "loc-\(UUID().uuidString.prefix(10))",
                title: title,
                artist: artist,
                album: album,
                source: .local,
                sourceLabel: "本地 \(extUpper)",
                qualityLabel: quality,
                category: "local",
                artworkURL: nil,
                localArtworkPath: coverPath,
                builtInArtwork: .violetDream,
                audioURL: nil,
                localAudioPath: fileURL.path,
                neteaseId: nil,
                bodianId: nil,
                lrcText: matchedLrc,
                synthProfile: nil
            ))
        }
        return imported
    }

    // MARK: - Helpers

    private func parseNeteaseSong(_ s: [String: Any]) -> Track? {
        guard let id = s["id"] as? Int else { return nil }
        let name = s["name"] as? String ?? "未知歌曲"
        let artists = (s["ar"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let artist = artists.isEmpty ? "网易云歌手" : artists.joined(separator: " / ")
        let al = s["al"] as? [String: Any]
        let album = al?["name"] as? String ?? "网易云音乐"
        let pic = (al?["picUrl"] as? String).map { upgradeHTTPS($0) + "?param=800y800" }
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
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.allSatisfy({ $0.isNumber }), trimmed.count >= 5 {
            return trimmed
        }
        let patterns = [#"id=(\d+)"#, #"playlist/(\d+)"#, #"(\d{6,})"#]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let r = Range(m.range(at: 1), in: trimmed) {
                return String(trimmed[r])
            }
        }
        return nil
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
