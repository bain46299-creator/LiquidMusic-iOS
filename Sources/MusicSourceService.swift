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

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 14
        cfg.timeoutIntervalForResource = 25
        return URLSession(configuration: cfg)
    }()

    // MARK: - 1. NetEase Cloud Music (NetEaseCloudMusicApi)

    func testNeteaseConnection(baseURL: String) async throws -> String {
        let clean = normalizeBase(baseURL)
        guard let url = URL(string: "\(clean)/search/hot") else { throw SourceError.invalidURL }
        let (_, resp) = try await session.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SourceError.networkFailure("服务器返回非 2xx 状态码")
        }
        return "网易云 API 连接成功"
    }

    func importNeteasePlaylist(input: String, config: SourceConfig) async throws -> [Track] {
        let clean = normalizeBase(config.neteaseApiBase)
        guard !clean.isEmpty else {
            throw SourceError.missingServerConfig("请先填入 NetEaseCloudMusicApi 服务地址")
        }
        guard let playlistId = extractNeteasePlaylistId(from: input) else {
            throw SourceError.emptyResult("未能识别网易云歌单 ID，请粘贴分享链接或纯数字 ID")
        }

        var urlStr = "\(clean)/playlist/track/all?id=\(playlistId)&limit=40"
        if !config.neteaseCookie.isEmpty,
           let enc = config.neteaseCookie.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr += "&cookie=\(enc)"
        }
        guard let url = URL(string: urlStr) else { throw SourceError.invalidURL }

        let (data, _) = try await session.data(from: url)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let songs = json?["songs"] as? [[String: Any]] ?? []
        guard !songs.isEmpty else {
            throw SourceError.emptyResult("歌单为空或需要填写登录 Cookie")
        }

        return songs.compactMap { parseNeteaseSong($0) }
    }

    func searchNetease(query: String, config: SourceConfig) async throws -> [Track] {
        let clean = normalizeBase(config.neteaseApiBase)
        guard !clean.isEmpty else {
            throw SourceError.missingServerConfig("请先配置网易云 API 地址")
        }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        var urlStr = "\(clean)/cloudsearch?keywords=\(encoded)&limit=20&type=1"
        if !config.neteaseCookie.isEmpty,
           let enc = config.neteaseCookie.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr += "&cookie=\(enc)"
        }
        guard let url = URL(string: urlStr) else { throw SourceError.invalidURL }

        let (data, _) = try await session.data(from: url)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let result = json?["result"] as? [String: Any]
        let songs = result?["songs"] as? [[String: Any]] ?? []
        return songs.compactMap { parseNeteaseSong($0) }
    }

    func resolveNeteasePlayback(songId: Int, config: SourceConfig) async -> (url: String?, lrc: String?) {
        let clean = normalizeBase(config.neteaseApiBase)
        guard !clean.isEmpty else { return (nil, nil) }
        var resolvedURL: String?
        var resolvedLrc: String?

        var songUrlStr = "\(clean)/song/url/v1?id=\(songId)&level=exhigh"
        if !config.neteaseCookie.isEmpty,
           let enc = config.neteaseCookie.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            songUrlStr += "&cookie=\(enc)"
        }
        if let url = URL(string: songUrlStr),
           let (data, _) = try? await session.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let arr = json["data"] as? [[String: Any]],
           let first = arr.first,
           let raw = first["url"] as? String, !raw.isEmpty {
            resolvedURL = upgradeHTTPS(raw)
        }

        if let lrcURL = URL(string: "\(clean)/lyric?id=\(songId)"),
           let (data, _) = try? await session.data(from: lrcURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let lrcObj = json["lrc"] as? [String: Any],
           let lyric = lrcObj["lyric"] as? String, !lyric.isEmpty {
            resolvedLrc = lyric
        }
        return (resolvedURL, resolvedLrc)
    }

    // MARK: - 2. Bodian Music (波点 / 酷我聚合源)

    func searchBodian(query: String, config: SourceConfig) async throws -> [Track] {
        let clean = normalizeBase(config.bodianApiBase)
        guard !clean.isEmpty else {
            throw SourceError.missingServerConfig("请先配置波点 / 酷我 API 接口地址")
        }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlStr: String
        switch config.bodianPreset {
        case .meting:
            urlStr = "\(clean)?server=kuwo&type=search&id=\(encoded)"
        case .gdstudio, .custom:
            if clean.contains("{query}") {
                urlStr = clean.replacingOccurrences(of: "{query}", with: encoded)
            } else {
                urlStr = "\(clean)?types=search&source=kuwo&name=\(encoded)&count=20&pages=1"
            }
        }
        guard let url = URL(string: urlStr) else { throw SourceError.invalidURL }

        let (data, _) = try await session.data(from: url)
        let rawObj = try JSONSerialization.jsonObject(with: data)
        let list: [[String: Any]]
        if let arr = rawObj as? [[String: Any]] {
            list = arr
        } else if let dict = rawObj as? [String: Any] {
            list = (dict["data"] as? [[String: Any]]) ?? (dict["list"] as? [[String: Any]]) ?? []
        } else {
            list = []
        }

        return list.enumerated().map { idx, item in
            let title = (item["name"] as? String) ?? (item["title"] as? String) ?? "波点曲目"
            let artist: String
            if let arr = item["artist"] as? [String] {
                artist = arr.joined(separator: " / ")
            } else {
                artist = (item["artist"] as? String) ?? (item["author"] as? String) ?? "波点音乐"
            }
            let rawId = item["id"] ?? item["url_id"] ?? item["rid"] ?? idx
            let bodianId = "\(rawId)"
            let directURL = (item["url"] as? String).flatMap { $0.isEmpty ? nil : upgradeHTTPS($0) }
            let picURL = (item["pic"] as? String).flatMap { $0.isEmpty ? nil : upgradeHTTPS($0) }

            return Track(
                id: "bd-live-\(bodianId)",
                title: title,
                artist: artist,
                album: (item["album"] as? String) ?? "波点音乐",
                source: .bodian,
                sourceLabel: "波点音乐",
                qualityLabel: config.bodianQuality == "999" ? "FLAC 无损" : "\(config.bodianQuality)kbps",
                category: "bodian",
                artworkURL: picURL,
                localArtworkPath: nil,
                builtInArtwork: .bodianBlue,
                audioURL: directURL,
                localAudioPath: nil,
                neteaseId: nil,
                bodianId: bodianId,
                lrcText: "[00:00.00]\(title) — \(artist)\n[00:05.00]波点音乐在线音源",
                synthProfile: nil
            )
        }
    }

    func resolveBodianPlayback(bodianId: String, config: SourceConfig) async -> (url: String?, lrc: String?) {
        let clean = normalizeBase(config.bodianApiBase)
        guard !clean.isEmpty else { return (nil, nil) }
        let encId = bodianId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? bodianId
        let urlStr = (config.bodianPreset == .meting)
            ? "\(clean)?server=kuwo&type=url&id=\(encId)"
            : "\(clean)?types=url&source=kuwo&id=\(encId)&br=\(config.bodianQuality)"

        var streamURL: String?
        if let url = URL(string: urlStr),
           let (data, _) = try? await session.data(from: url) {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let u = json["url"] as? String, !u.isEmpty {
                streamURL = upgradeHTTPS(u)
            } else if let plain = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      plain.hasPrefix("http") {
                streamURL = upgradeHTTPS(plain)
            }
        }

        var lrc: String?
        let lrcStr = (config.bodianPreset == .meting)
            ? "\(clean)?server=kuwo&type=lrc&id=\(encId)"
            : "\(clean)?types=lyric&source=kuwo&id=\(encId)"
        if let url = URL(string: lrcStr),
           let (data, _) = try? await session.data(from: url) {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let rawLrc = json["lyric"] as? String, !rawLrc.isEmpty {
                lrc = rawLrc
            } else if let plain = String(data: data, encoding: .utf8), plain.contains("[") {
                lrc = plain
            }
        }

        return (streamURL, lrc)
    }

    // MARK: - 3. Apple iTunes Public Live Search (Works Out-of-the-Box!)

    func searchITunes(query: String) async throws -> [Track] {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=music&entity=song&limit=20&country=CN") else {
            throw SourceError.invalidURL
        }
        let (data, _) = try await session.data(from: url)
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
                qualityLabel: "AAC 256k · Live",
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
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let finalStr = trimmed.contains("{query}")
            ? trimmed.replacingOccurrences(of: "{query}", with: encoded)
            : "\(trimmed)\(trimmed.contains("?") ? "&" : "?")q=\(encoded)"
        guard let url = URL(string: finalStr) else { throw SourceError.invalidURL }

        let (data, _) = try await session.data(from: url)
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
            var album = "本地无损导入"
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
            let quality = ["FLAC", "WAV", "ALAC", "AIFF"].contains(extUpper) ? "Lossless \(extUpper)" : extUpper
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
        let pic = (al?["picUrl"] as? String).map { upgradeHTTPS($0) + "?param=500y500" }
        return Track(
            id: "ne-live-\(id)",
            title: name,
            artist: artist,
            album: album,
            source: .netease,
            sourceLabel: "网易云",
            qualityLabel: "SQ 无损",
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
        let pattern = #"id=(\d+)"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let m = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let r = Range(m.range(at: 1), in: trimmed) {
            return String(trimmed[r])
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
