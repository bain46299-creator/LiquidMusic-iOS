import Foundation
import SwiftUI

enum AppTab: Hashable {
    case home
    case radio
    case library
    case search
}

enum MusicSourceType: String, Codable, CaseIterable, Identifiable {
    case netease
    case qq
    case bodian
    case itunes
    case local
    case custom
    case radio

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .netease: return "网易云"
        case .qq: return "QQ音乐"
        case .bodian: return "波点音乐"
        case .itunes: return "iTunes"
        case .local: return "本地音乐"
        case .custom: return "自定义源"
        case .radio: return "广播电台"
        }
    }

    var badgeColor: Color {
        switch self {
        case .netease: return Color(red: 0.89, green: 0.14, blue: 0.18)
        case .qq: return Color(red: 0.19, green: 0.76, blue: 0.49)
        case .bodian: return Color(red: 0.0, green: 0.48, blue: 1.0)
        case .itunes: return Color(red: 0.98, green: 0.14, blue: 0.23)
        case .local: return Color(red: 0.35, green: 0.34, blue: 0.84)
        case .custom: return Color(red: 0.16, green: 0.68, blue: 0.38)
        case .radio: return Color(red: 0.92, green: 0.22, blue: 0.25)
        }
    }
}

enum BuiltInArtwork: String, Codable, Hashable {
    case hits
    case one
    case holiday
    case country
    case musica
    case club
    case chill
    case neteaseRed
    case neteaseNight
    case qqGreen
    case bodianBlue
    case bodianGold
    case violetDream
}

struct SynthProfile: Codable, Hashable {
    let bpm: Double
    let rootHz: Double
    let scale: [Int]
    let mood: String
    let duration: Double
}

struct Track: Identifiable, Codable, Hashable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var source: MusicSourceType
    var sourceLabel: String
    var qualityLabel: String
    var category: String
    var artworkURL: String?
    var localArtworkPath: String?
    var builtInArtwork: BuiltInArtwork
    var audioURL: String?
    var localAudioPath: String?
    var neteaseId: Int? = nil
    var bodianId: String? = nil
    var aggregatorSource: String? = nil
    var aggregatorId: String? = nil
    var aggregatorPicId: String? = nil
    var lyricURL: String? = nil
    var lrcText: String
    var synthProfile: SynthProfile? = nil

    var isDemo: Bool {
        synthProfile != nil && audioURL == nil && localAudioPath == nil && neteaseId == nil && bodianId == nil && aggregatorId == nil
    }

    var mediaLabel: String { isDemo ? "离线演示" : sourceLabel }
    var playbackQuality: String { isDemo ? "合成音频" : qualityLabel }

    var primaryGradientColors: [Color] {
        switch builtInArtwork {
        case .hits, .bodianBlue:
            return [Color(red: 0.11, green: 0.34, blue: 0.91), Color(red: 0.05, green: 0.14, blue: 0.38)]
        case .one, .neteaseRed:
            return [Color(red: 0.85, green: 0.13, blue: 0.19), Color(red: 0.28, green: 0.03, blue: 0.07)]
        case .holiday:
            return [Color(red: 0.24, green: 0.58, blue: 0.20), Color(red: 0.08, green: 0.24, blue: 0.09)]
        case .qqGreen:
            return [Color(red: 0.12, green: 0.65, blue: 0.42), Color(red: 0.04, green: 0.24, blue: 0.16)]
        case .country, .bodianGold:
            return [Color(red: 0.84, green: 0.56, blue: 0.15), Color(red: 0.24, green: 0.14, blue: 0.05)]
        case .musica:
            return [Color(red: 0.84, green: 0.23, blue: 0.55), Color(red: 0.27, green: 0.05, blue: 0.20)]
        case .club:
            return [Color(red: 0.18, green: 0.19, blue: 0.24), Color(red: 0.05, green: 0.05, blue: 0.08)]
        case .chill:
            return [Color(red: 0.30, green: 0.58, blue: 0.97), Color(red: 0.09, green: 0.21, blue: 0.42)]
        case .neteaseNight:
            return [Color(red: 0.24, green: 0.11, blue: 0.38), Color(red: 0.05, green: 0.09, blue: 0.22)]
        case .violetDream:
            return [Color(red: 0.54, green: 0.41, blue: 0.92), Color(red: 0.16, green: 0.09, blue: 0.36)]
        }
    }
}

struct LyricLine: Identifiable, Hashable {
    let id: Int
    let time: TimeInterval
    let text: String
}

enum RepeatMode: String, Codable {
    case all
    case one
    case off

    var title: String {
        switch self {
        case .all: return "列表循环"
        case .one: return "单曲循环"
        case .off: return "顺序播放"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "repeat"
        case .one: return "repeat.1"
        case .off: return "repeat"
        }
    }
}

enum BodianPreset: String, Codable, CaseIterable, Identifiable {
    case gdstudio
    case meting
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .gdstudio: return "GDStudio 聚合源 (波点/酷我通道)"
        case .meting: return "Meting API 兼容接口"
        case .custom: return "自定义波点 / 洛雪接口"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .gdstudio: return "https://music-api.gdstudio.xyz/api.php"
        case .meting: return "https://api.injahow.cn/meting/"
        case .custom: return ""
        }
    }
}

struct SourceConfig: Codable, Equatable {
    var neteaseApiBase: String = ""
    var bodianPreset: BodianPreset = .gdstudio
    var bodianApiBase: String = "https://music-api.gdstudio.xyz/api.php"
    var bodianQuality: String = "320"
    var customApiTemplate: String = ""
    var preferredColorScheme: Int = 0 // 0 = system, 1 = light, 2 = dark
}

// MARK: - Tolerant decoding
// Older or newer app versions may persist fields/enum cases this build does
// not know. Decoding must degrade to defaults instead of wiping the library.

extension MusicSourceType {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MusicSourceType(rawValue: raw) ?? .custom
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

extension BuiltInArtwork {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = BuiltInArtwork(rawValue: raw) ?? .violetDream
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

extension BodianPreset {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = BodianPreset(rawValue: raw) ?? .gdstudio
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

extension RepeatMode {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RepeatMode(rawValue: raw) ?? .all
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

extension SynthProfile {
    enum CodingKeys: String, CodingKey { case bpm, rootHz, scale, mood, duration }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bpm = (try? c.decodeIfPresent(Double.self, forKey: .bpm)) ?? nil ?? 96
        rootHz = (try? c.decodeIfPresent(Double.self, forKey: .rootHz)) ?? nil ?? 261.63
        scale = (try? c.decodeIfPresent([Int].self, forKey: .scale)) ?? nil ?? [0, 2, 4, 7, 9, 12]
        mood = (try? c.decodeIfPresent(String.self, forKey: .mood)) ?? nil ?? "pop"
        duration = (try? c.decodeIfPresent(Double.self, forKey: .duration)) ?? nil ?? 36
    }
}

extension Track {
    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, source, sourceLabel, qualityLabel, category
        case artworkURL, localArtworkPath, builtInArtwork, audioURL, localAudioPath
        case neteaseId, bodianId, aggregatorSource, aggregatorId, aggregatorPicId
        case lyricURL, lrcText, synthProfile
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedTitle = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil ?? "未知歌曲"
        let decodedArtist = (try? c.decodeIfPresent(String.self, forKey: .artist)) ?? nil ?? "未知艺人"
        let decodedSource = (try? c.decodeIfPresent(MusicSourceType.self, forKey: .source)) ?? nil ?? .custom
        title = decodedTitle
        artist = decodedArtist
        album = (try? c.decodeIfPresent(String.self, forKey: .album)) ?? nil ?? ""
        source = decodedSource
        sourceLabel = (try? c.decodeIfPresent(String.self, forKey: .sourceLabel)) ?? nil ?? decodedSource.displayName
        qualityLabel = (try? c.decodeIfPresent(String.self, forKey: .qualityLabel)) ?? nil ?? ""
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? nil ?? decodedSource.rawValue
        artworkURL = (try? c.decodeIfPresent(String.self, forKey: .artworkURL)) ?? nil
        localArtworkPath = (try? c.decodeIfPresent(String.self, forKey: .localArtworkPath)) ?? nil
        builtInArtwork = (try? c.decodeIfPresent(BuiltInArtwork.self, forKey: .builtInArtwork)) ?? nil ?? .violetDream
        let decodedAudioURL = (try? c.decodeIfPresent(String.self, forKey: .audioURL)) ?? nil
        let decodedLocalPath = (try? c.decodeIfPresent(String.self, forKey: .localAudioPath)) ?? nil
        audioURL = decodedAudioURL
        localAudioPath = decodedLocalPath
        neteaseId = (try? c.decodeIfPresent(Int.self, forKey: .neteaseId)) ?? nil
        bodianId = (try? c.decodeIfPresent(String.self, forKey: .bodianId)) ?? nil
        aggregatorSource = (try? c.decodeIfPresent(String.self, forKey: .aggregatorSource)) ?? nil
        aggregatorId = (try? c.decodeIfPresent(String.self, forKey: .aggregatorId)) ?? nil
        aggregatorPicId = (try? c.decodeIfPresent(String.self, forKey: .aggregatorPicId)) ?? nil
        lyricURL = (try? c.decodeIfPresent(String.self, forKey: .lyricURL)) ?? nil
        lrcText = (try? c.decodeIfPresent(String.self, forKey: .lrcText)) ?? nil ?? ""
        synthProfile = (try? c.decodeIfPresent(SynthProfile.self, forKey: .synthProfile)) ?? nil
        let savedID = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil
        if let savedID, !savedID.isEmpty {
            id = savedID
        } else {
            id = PlaybackRules.stableID(prefix: "restored", parts: [decodedTitle, decodedArtist, decodedAudioURL ?? decodedLocalPath ?? ""])
        }
    }
}

extension SourceConfig {
    enum CodingKeys: String, CodingKey {
        case neteaseApiBase, bodianPreset, bodianApiBase, bodianQuality, customApiTemplate, preferredColorScheme
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = SourceConfig()
        neteaseApiBase = (try? c.decodeIfPresent(String.self, forKey: .neteaseApiBase)) ?? nil ?? fallback.neteaseApiBase
        bodianPreset = (try? c.decodeIfPresent(BodianPreset.self, forKey: .bodianPreset)) ?? nil ?? fallback.bodianPreset
        bodianApiBase = (try? c.decodeIfPresent(String.self, forKey: .bodianApiBase)) ?? nil ?? fallback.bodianApiBase
        bodianQuality = (try? c.decodeIfPresent(String.self, forKey: .bodianQuality)) ?? nil ?? fallback.bodianQuality
        customApiTemplate = (try? c.decodeIfPresent(String.self, forKey: .customApiTemplate)) ?? nil ?? fallback.customApiTemplate
        preferredColorScheme = (try? c.decodeIfPresent(Int.self, forKey: .preferredColorScheme)) ?? nil ?? fallback.preferredColorScheme
    }
}

/// Lossy array decoding: one corrupt element must not discard the rest.
struct LossyTrackArray: Decodable {
    let tracks: [Track]
    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var decoded: [Track] = []
        while !container.isAtEnd {
            if let track = try? container.decode(Track.self) {
                decoded.append(track)
            } else {
                _ = try? container.decode(DecodableSkip.self)
            }
        }
        tracks = decoded
    }
    private struct DecodableSkip: Decodable {}
}

struct SearchCategoryItem: Identifiable {
    let id: String
    let title: String
    let badge: String
    let categoryKey: String
    let colorTop: Color
    let colorBottom: Color
}

enum SampleCatalog {
    static let defaultTracks: [Track] = [
        Track(
            id: "st-hits",
            title: "Liquid Hits",
            artist: "Liquid Radio · 流行旋律",
            album: "Liquid Radio",
            source: .bodian,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "bodian",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .hits,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]Liquid Hits · 原生液态玻璃电台
            [00:04.20]iOS 26 实时光学折射与原生动态材质
            [00:08.80]光影穿过悬浮玻璃胶囊轻盈流动
            [00:13.50]已支持连接网易云音乐与波点音乐源
            [00:18.60]支持后台持续播放与锁屏控制中心
            [00:24.00]点击右上角或底部控制栏自由探索曲库
            [00:29.50]让音乐留在此刻
            """,
            synthProfile: SynthProfile(bpm: 108, rootHz: 261.63, scale: [0, 2, 4, 7, 9, 12], mood: "pop", duration: 36)
        ),
        Track(
            id: "ne-1",
            title: "月光折射 (Glass Refraction)",
            artist: "Liquid Studio · 独立原声",
            album: "云村深夜馆",
            source: .netease,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "netease",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .neteaseRed,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]月光折射 · 网易云精选示例
            [00:04.50]晚风拂过玻璃窗外的微光街灯
            [00:09.20]红胶唱片慢慢旋转出温柔声浪
            [00:14.80]在音源中心填入你的 NetEaseCloudMusicApi
            [00:20.00]即可一键导入歌单、在线搜歌并同步歌词
            [00:26.50]夜色很长 旋律刚好温暖人心
            """,
            synthProfile: SynthProfile(bpm: 92, rootHz: 220.0, scale: [0, 3, 5, 7, 10, 12], mood: "dream", duration: 38)
        ),
        Track(
            id: "ne-2",
            title: "云端漫游 (Midnight Cloud)",
            artist: "Liquid Studio · Lo-Fi",
            album: "城市微光",
            source: .netease,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "chill",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .neteaseNight,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]云端漫游 · Midnight Cloud
            [00:05.00]耳机隔绝了窗外喧嚣
            [00:10.40]温暖电钢和弦在空间声场缓缓铺开
            [00:16.20]在原生液态玻璃界面里沉浸呼吸
            [00:22.80]下一首依然懂你此刻的心情
            """,
            synthProfile: SynthProfile(bpm: 84, rootHz: 196.0, scale: [0, 2, 3, 7, 9, 12], mood: "lofi", duration: 38)
        ),
        Track(
            id: "bd-1",
            title: "蔚蓝波点 (Bodian Horizon)",
            artist: "Liquid Studio · Synth Pop",
            album: "波点流行精选",
            source: .bodian,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "bodian",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .bodianBlue,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]蔚蓝波点 · Bodian Horizon
            [00:04.00]清透鼓点唤醒整座海岸线
            [00:08.80]波点聚合通道支持 320K 与 FLAC 音质
            [00:14.20]在搜索页切换波点音乐即可发现热歌
            [00:20.40]让好听的节奏一直不停歇
            """,
            synthProfile: SynthProfile(bpm: 116, rootHz: 293.66, scale: [0, 2, 4, 7, 9, 12], mood: "pop", duration: 34)
        ),
        Track(
            id: "bd-2",
            title: "琥珀山海 (Golden Folk)",
            artist: "Liquid Studio · Acoustic",
            album: "山河人间",
            source: .bodian,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "folk",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .bodianGold,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]琥珀山海 · 国风民谣
            [00:05.20]清风掠过山谷与檐角风铃
            [00:11.00]五声音阶轻轻拨动记忆的弦
            [00:17.50]把最爱的歌单留在掌心资料库
            """,
            synthProfile: SynthProfile(bpm: 88, rootHz: 246.94, scale: [0, 2, 4, 7, 9, 12], mood: "folk", duration: 36)
        ),
        Track(
            id: "st-one",
            title: "Liquid 1 · 都市节拍",
            artist: "Liquid Radio · 都市节拍",
            album: "Liquid 1",
            source: .netease,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "netease",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .one,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]Liquid 1 · 都市节拍电台
            [00:05.00]离线合成的电子节拍
            [00:11.20]滚动页面体验系统原生液态玻璃折叠
            """,
            synthProfile: SynthProfile(bpm: 120, rootHz: 277.18, scale: [0, 3, 5, 7, 10, 12], mood: "club", duration: 36)
        ),
        Track(
            id: "st-holiday",
            title: "Holiday Hits · 佳节晶球",
            artist: "Liquid Radio · Winter Mix",
            album: "冬日精选",
            source: .radio,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "winter",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .holiday,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]Holiday Hits · 佳节晶球电台
            [00:04.80]雪花在红宝石玻璃球中缓缓飘落
            [00:10.50]温暖钟声与和弦点亮整个冬夜
            """,
            synthProfile: SynthProfile(bpm: 104, rootHz: 329.63, scale: [0, 2, 4, 7, 9, 12], mood: "winter", duration: 34)
        ),
        Track(
            id: "st-chill",
            title: "Chill · 液态轻音",
            artist: "Liquid Chill · Ambient",
            album: "午后冥想",
            source: .radio,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "chill",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .chill,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]Liquid Chill · 轻音助眠
            [00:06.00]柔和的海浪频段与玻璃质感音色
            [00:13.00]放下疲惫 享受纯粹专注的片刻
            """,
            synthProfile: SynthProfile(bpm: 76, rootHz: 261.63, scale: [0, 2, 4, 7, 9, 12], mood: "lofi", duration: 40)
        ),
        Track(
            id: "st-club",
            title: "Club · 极光夜场",
            artist: "Liquid Club · Electronic",
            album: "电音派对",
            source: .bodian,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "bodian",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .club,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]Liquid Club · 极光电子脉冲
            [00:04.20]126 BPM 精准低频律动
            [00:09.80]打开全屏播放器感受原生液态玻璃动效
            """,
            synthProfile: SynthProfile(bpm: 126, rootHz: 220.0, scale: [0, 3, 5, 7, 10, 12], mood: "club", duration: 32)
        ),
        Track(
            id: "st-country",
            title: "Country · 旷野星光",
            artist: "Liquid Country · Acoustic",
            album: "黄金公路",
            source: .radio,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "folk",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .country,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]Liquid Country · 旷野星光
            [00:05.50]温暖原声吉他划过金色地平线
            """,
            synthProfile: SynthProfile(bpm: 96, rootHz: 293.66, scale: [0, 2, 4, 7, 9, 12], mood: "folk", duration: 36)
        ),
        Track(
            id: "st-musica",
            title: "Música Uno · 独立热浪",
            artist: "Liquid Música Uno",
            album: "拉丁与独立",
            source: .netease,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "netease",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .musica,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]Música Uno · 独立节奏电台
            [00:05.00]热烈鲜明的律动与明快和声
            """,
            synthProfile: SynthProfile(bpm: 112, rootHz: 246.94, scale: [0, 2, 3, 7, 8, 12], mood: "pop", duration: 34)
        ),
        Track(
            id: "loc-demo",
            title: "液态微光 (Studio Master)",
            artist: "Liquid Studio · 轻音乐",
            album: "Liquid Glass OST",
            source: .local,
            sourceLabel: "离线演示",
            qualityLabel: "合成音频",
            category: "winter",
            artworkURL: nil,
            localArtworkPath: nil,
            builtInArtwork: .violetDream,
            audioURL: nil,
            localAudioPath: nil,
            neteaseId: nil,
            bodianId: nil,
            lrcText: """
            [00:00.00]液态微光 · Studio Master
            [00:04.50]透明、轻盈、折射世界的光
            [00:09.80]支持从 iPhone 文件 App 导入 FLAC / MP3 / LRC
            """,
            synthProfile: SynthProfile(bpm: 98, rootHz: 261.63, scale: [0, 2, 4, 7, 9, 12], mood: "dream", duration: 36)
        )
    ]

    static let searchCategories: [SearchCategoryItem] = [
        SearchCategoryItem(id: "winter", title: "冬日与圣诞", badge: "精选", categoryKey: "winter",
                           colorTop: Color(red: 0.60, green: 0.23, blue: 0.27), colorBottom: Color(red: 0.48, green: 0.16, blue: 0.20)),
        SearchCategoryItem(id: "radio", title: "广播", badge: "试听", categoryKey: "radio",
                           colorTop: Color(red: 0.94, green: 0.29, blue: 0.32), colorBottom: Color(red: 0.85, green: 0.21, blue: 0.25)),
        SearchCategoryItem(id: "netease", title: "网易云飙升", badge: "网易云", categoryKey: "netease",
                           colorTop: Color(red: 0.88, green: 0.75, blue: 0.26), colorBottom: Color(red: 0.78, green: 0.63, blue: 0.17)),
        SearchCategoryItem(id: "bodian", title: "波点热门", badge: "波点音乐", categoryKey: "bodian",
                           colorTop: Color(red: 0.47, green: 0.57, blue: 0.91), colorBottom: Color(red: 0.37, green: 0.48, blue: 0.84)),
        SearchCategoryItem(id: "folk", title: "国风与民谣", badge: "华语", categoryKey: "folk",
                           colorTop: Color(red: 0.77, green: 0.51, blue: 0.27), colorBottom: Color(red: 0.65, green: 0.40, blue: 0.18)),
        SearchCategoryItem(id: "chill", title: "轻音与助眠", badge: "解压", categoryKey: "chill",
                           colorTop: Color(red: 0.59, green: 0.48, blue: 0.83), colorBottom: Color(red: 0.48, green: 0.36, blue: 0.75))
    ]
}

enum LRCParser {
    static func parse(_ raw: String) -> [LyricLine] {
        let parsed = PlaybackRules.parseLyrics(raw)
        if parsed.isEmpty {
            return [LyricLine(id: 0, time: 0, text: "纯音乐 · 沉浸享受液态声场")]
        }
        return parsed.enumerated().map { LyricLine(id: $0.offset, time: $0.element.time, text: $0.element.text) }
    }
}
