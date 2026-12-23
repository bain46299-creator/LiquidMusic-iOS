import SwiftUI
import UniformTypeIdentifiers

struct SourceCenterSheet: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: String = "netease"

    // NetEase state
    @State private var neApiBase: String = ""
    @State private var neCookie: String = ""
    @State private var nePlaylistInput: String = ""
    @State private var neQuery: String = ""
    @State private var neResults: [Track] = []
    @State private var neStatus: String = ""

    // Bodian state
    @State private var bdPreset: BodianPreset = .gdstudio
    @State private var bdApiBase: String = ""
    @State private var bdQuality: String = "320"
    @State private var bdQuery: String = ""
    @State private var bdBatchText: String = ""
    @State private var bdResults: [Track] = []
    @State private var bdStatus: String = ""

    // iTunes live state
    @State private var itQuery: String = ""
    @State private var itResults: [Track] = []
    @State private var itStatus: String = ""

    // Local import state
    @State private var showFileImporter: Bool = false
    @State private var localStatus: String = ""

    // Custom / M3U state
    @State private var directTitle: String = ""
    @State private var directArtist: String = ""
    @State private var directURL: String = ""
    @State private var m3uText: String = ""
    @State private var customTemplate: String = ""
    @State private var customStatus: String = ""

    @State private var isLoading: Bool = false

    private let tabs: [(String, String)] = [
        ("netease", "网易云"),
        ("bodian", "波点音乐"),
        ("itunes", "iTunes 实时"),
        ("local", "本地无损"),
        ("custom", "M3U / 自定义"),
        ("settings", "外观设置")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Horizontal Source Switcher Pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(tabs, id: \.0) { tab in
                            let active = selectedTab == tab.0
                            Button(tab.1) {
                                selectedTab = tab.0
                            }
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(active ? .white : .secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(active ? tabAccent(tab.0) : Color(.secondarySystemBackground))
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }

                Divider()

                Form {
                    switch selectedTab {
                    case "netease": neteaseSection
                    case "bodian": bodianSection
                    case "itunes": itunesSection
                    case "local": localSection
                    case "custom": customSection
                    default: settingsSection
                    }
                }
            }
            .navigationTitle("音乐源连接中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                selectedTab = player.sourceCenterInitialTab
                neApiBase = player.config.neteaseApiBase
                neCookie = player.config.neteaseCookie
                bdPreset = player.config.bodianPreset
                bdApiBase = player.config.bodianApiBase
                bdQuality = player.config.bodianQuality
                customTemplate = player.config.customApiTemplate
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .plainText, .data],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    Task {
                        let imported = await MusicSourceService.shared.importLocalFiles(urls: urls)
                        if imported.isEmpty {
                            localStatus = "未检测到支持的音频格式（支持 MP3 / FLAC / WAV / M4A / ALAC）"
                        } else {
                            player.mergeTracks(imported, toast: "成功导入 \(imported.count) 首本地音乐")
                            player.playTrack(at: 0)
                            localStatus = "已导入 \(imported.count) 首本地音频并自动提取封面与同名 LRC 歌词！"
                        }
                    }
                case .failure(let err):
                    localStatus = "导入取消或失败：\(err.localizedDescription)"
                }
            }
        }
    }

    private func tabAccent(_ key: String) -> Color {
        switch key {
        case "netease": return Color(red: 0.90, green: 0.0, blue: 0.15)
        case "bodian": return Color.blue
        case "itunes": return Color(red: 0.98, green: 0.14, blue: 0.23)
        default: return Color.blue
        }
    }

    // MARK: - 1. 网易云音乐

    @ViewBuilder
    private var neteaseSection: some View {
        Section("网易云 API 配置 (NetEaseCloudMusicApi)") {
            TextField("例如 https://your-netease-api.vercel.app", text: $neApiBase)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("可选 Cookie (MUSIC_U=...，仅存本机)", text: $neCookie)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button("保存并测试连接") {
                player.config.neteaseApiBase = neApiBase.trimmingCharacters(in: .whitespacesAndNewlines)
                player.config.neteaseCookie = neCookie.trimmingCharacters(in: .whitespacesAndNewlines)
                player.saveConfig()
                Task {
                    isLoading = true
                    do {
                        neStatus = try await MusicSourceService.shared.testNeteaseConnection(baseURL: player.config.neteaseApiBase)
                        player.showToast("网易云音乐源已连接")
                    } catch {
                        neStatus = "配置已保存，连接测试未通过：\(error.localizedDescription)"
                    }
                    isLoading = false
                }
            }
            .foregroundStyle(Color(red: 0.90, green: 0.0, blue: 0.15))

            Button("载入网易云精选演示歌单") {
                let demo = [
                    Track(
                        id: "ne-demo-star",
                        title: "星河入梦 (NetEase Cloud Mix)",
                        artist: "云村原创计划 · 独立流行",
                        album: "网易云飙升榜",
                        source: .netease,
                        sourceLabel: "网易云",
                        qualityLabel: "Hi-Res 96kHz",
                        category: "netease",
                        artworkURL: nil,
                        localArtworkPath: nil,
                        builtInArtwork: .neteaseRed,
                        audioURL: nil,
                        localAudioPath: nil,
                        neteaseId: nil,
                        bodianId: nil,
                        lrcText: "[00:00.00]星河入梦 · 网易云演示歌单\n[00:05.00]已载入资料库与首页精选\n[00:11.00]填入自有 NetEaseCloudMusicApi 即可同步真实歌单",
                        synthProfile: SynthProfile(bpm: 95, rootHz: 261.63, scale: [0, 2, 4, 7, 9, 12], mood: "dream", duration: 36)
                    )
                ]
                player.mergeTracks(demo, toast: "已载入网易云演示歌单")
                neStatus = "已添加网易云演示曲目到资料库！"
            }
        }

        Section("一键导入网易云歌单") {
            TextField("粘贴分享链接或歌单 ID (如 3778678)", text: $nePlaylistInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("解析并导入歌单") {
                player.config.neteaseApiBase = neApiBase.trimmingCharacters(in: .whitespacesAndNewlines)
                player.config.neteaseCookie = neCookie.trimmingCharacters(in: .whitespacesAndNewlines)
                player.saveConfig()
                Task {
                    isLoading = true
                    do {
                        let list = try await MusicSourceService.shared.importNeteasePlaylist(input: nePlaylistInput, config: player.config)
                        player.mergeTracks(list, toast: "已导入网易云 \(list.count) 首歌曲")
                        neStatus = "成功导入 \(list.count) 首网易云歌单曲目！"
                    } catch {
                        neStatus = error.localizedDescription
                    }
                    isLoading = false
                }
            }
        }

        Section("在线搜索网易云歌曲") {
            HStack {
                TextField("输入歌名或歌手", text: $neQuery)
                Button("搜索") {
                    Task {
                        isLoading = true
                        do {
                            neResults = try await MusicSourceService.shared.searchNetease(query: neQuery, config: player.config)
                            neStatus = "找到 \(neResults.count) 首结果"
                        } catch {
                            neStatus = error.localizedDescription
                        }
                        isLoading = false
                    }
                }
                .disabled(neQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(neResults) { track in
                Button {
                    player.addAndPlay(track)
                    dismiss()
                    player.showNowPlaying = true
                } label: {
                    TrackListRow(track: track, isCurrent: false)
                }
                .buttonStyle(.plain)
            }
        }

        if !neStatus.isEmpty {
            Section("状态") {
                Text(neStatus).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 2. 波点音乐

    @ViewBuilder
    private var bodianSection: some View {
        Section("波点 / 酷我聚合源配置") {
            Picker("接口预设", selection: $bdPreset) {
                ForEach(BodianPreset.allCases) { p in
                    Text(p.label).tag(p)
                }
            }
            .onChange(of: bdPreset) { _, newVal in
                if !newVal.defaultBaseURL.isEmpty {
                    bdApiBase = newVal.defaultBaseURL
                }
            }

            TextField("API 地址", text: $bdApiBase)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Picker("默认音质", selection: $bdQuality) {
                Text("FLAC 无损 (999)").tag("999")
                Text("HQ 高品质 (320kbps)").tag("320")
                Text("标准 (128kbps)").tag("128")
            }

            Button("保存波点配置") {
                player.config.bodianPreset = bdPreset
                player.config.bodianApiBase = bdApiBase.trimmingCharacters(in: .whitespacesAndNewlines)
                player.config.bodianQuality = bdQuality
                player.saveConfig()
                bdStatus = "波点音乐源配置已保存！"
                player.showToast("波点配置已保存")
            }
        }

        Section("波点在线搜歌") {
            HStack {
                TextField("搜索波点 / 酷我曲库", text: $bdQuery)
                Button("搜索") {
                    player.config.bodianPreset = bdPreset
                    player.config.bodianApiBase = bdApiBase.trimmingCharacters(in: .whitespacesAndNewlines)
                    player.config.bodianQuality = bdQuality
                    player.saveConfig()
                    Task {
                        isLoading = true
                        do {
                            bdResults = try await MusicSourceService.shared.searchBodian(query: bdQuery, config: player.config)
                            bdStatus = bdResults.isEmpty ? "未找到结果，可尝试更换接口或使用 iTunes 实时源" : "找到 \(bdResults.count) 首波点曲目"
                        } catch {
                            bdStatus = error.localizedDescription
                        }
                        isLoading = false
                    }
                }
                .disabled(bdQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(bdResults) { track in
                Button {
                    player.addAndPlay(track)
                    dismiss()
                    player.showNowPlaying = true
                } label: {
                    TrackListRow(track: track, isCurrent: false)
                }
                .buttonStyle(.plain)
            }
        }

        Section("批量导入波点歌单文本 (每行: 歌名 - 歌手)") {
            TextEditor(text: $bdBatchText)
                .frame(minHeight: 84)
            Button("批量导入到资料库") {
                Task {
                    let parsed = await MusicSourceService.shared.parseBodianTextList(bdBatchText)
                    if !parsed.isEmpty {
                        player.mergeTracks(parsed, toast: "已导入波点歌单 \(parsed.count) 首")
                        bdStatus = "成功导入 \(parsed.count) 首波点歌单曲目！"
                    }
                }
            }
        }

        if !bdStatus.isEmpty {
            Section("状态") {
                Text(bdStatus).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 3. iTunes 实时试听

    @ViewBuilder
    private var itunesSection: some View {
        Section("Apple iTunes 公开源 (免配置 · 实时可播)") {
            HStack {
                TextField("输入任意歌手或歌名，如 周杰伦 / Taylor Swift", text: $itQuery)
                Button("实时搜") {
                    Task {
                        isLoading = true
                        do {
                            itResults = try await MusicSourceService.shared.searchITunes(query: itQuery)
                            itStatus = "获取 \(itResults.count) 首实时试听曲目，点击即可播放！"
                        } catch {
                            itStatus = error.localizedDescription
                        }
                        isLoading = false
                    }
                }
                .disabled(itQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !itStatus.isEmpty {
                Text(itStatus).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(itResults) { track in
                Button {
                    player.addAndPlay(track)
                    dismiss()
                    player.showNowPlaying = true
                } label: {
                    TrackListRow(track: track, isCurrent: false)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 4. 本地无损文件导入

    @ViewBuilder
    private var localSection: some View {
        Section("从 iPhone「文件」App 导入无损音乐") {
            Button {
                showFileImporter = true
            } label: {
                Label("选择本地音频与 .lrc 歌词文件", systemImage: "folder.badge.plus")
                    .font(.system(size: 16, weight: .semibold))
            }

            Text("支持 MP3 / FLAC / WAV / M4A / ALAC / AAC 格式。系统会自动读取音频内嵌的专辑封面、歌名、艺人，并自动配对同名 .lrc 歌词文件。")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if !localStatus.isEmpty {
                Text(localStatus).font(.footnote).foregroundStyle(.blue)
            }
        }
    }

    // MARK: - 5. M3U8 / 直链 / 自定义 JSON API

    @ViewBuilder
    private var customSection: some View {
        Section("添加单曲直链或网络电台") {
            TextField("歌曲名称", text: $directTitle)
            TextField("艺人 / 电台名称", text: $directArtist)
            TextField("音频直链 URL (https://...)", text: $directURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("添加到资料库并播放") {
                let u = directURL.trimmingCharacters(in: .whitespacesAndNewlines)
                guard u.hasPrefix("http://") || u.hasPrefix("https://") else {
                    customStatus = "请输入以 http:// 或 https:// 开头的有效直链"
                    return
                }
                let track = Track(
                    id: "url-\(Int(Date().timeIntervalSince1970))",
                    title: directTitle.isEmpty ? "自定义网络曲目" : directTitle,
                    artist: directArtist.isEmpty ? "网络直链" : directArtist,
                    album: "自定义音源",
                    source: .custom,
                    sourceLabel: "直链",
                    qualityLabel: "Stream",
                    category: "custom",
                    artworkURL: nil,
                    localArtworkPath: nil,
                    builtInArtwork: .violetDream,
                    audioURL: u,
                    localAudioPath: nil,
                    neteaseId: nil,
                    bodianId: nil,
                    lrcText: "",
                    synthProfile: nil
                )
                player.addAndPlay(track)
                customStatus = "已添加直链并开始播放！"
            }
        }

        Section("解析 M3U / M3U8 歌单或 JSON 数组") {
            TextEditor(text: $m3uText)
                .frame(minHeight: 84)
            Button("解析并导入") {
                Task {
                    let parsed = await MusicSourceService.shared.parseM3UOrJSON(m3uText)
                    if parsed.isEmpty {
                        customStatus = "未识别到有效的 M3U8 或 JSON 曲目"
                    } else {
                        player.mergeTracks(parsed, toast: "成功导入 \(parsed.count) 首曲目")
                        customStatus = "已导入 \(parsed.count) 首自定义曲目！"
                    }
                }
            }
        }

        Section("自定义通用搜索 API 模板") {
            TextField("如 https://api.example.com/search?q={query}", text: $customTemplate)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("保存自定义 API 模板") {
                player.config.customApiTemplate = customTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                player.saveConfig()
                customStatus = "自定义 API 模板已保存，可在「搜索」页直接使用！"
            }
        }

        if !customStatus.isEmpty {
            Section("状态") {
                Text(customStatus).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 6. 外观与系统设置

    @ViewBuilder
    private var settingsSection: some View {
        Section("外观风格 (Apple Design Skill · iOS 26)") {
            Picker("外观主题", selection: Binding(
                get: { player.config.preferredColorScheme },
                set: { val in
                    player.config.preferredColorScheme = val
                    player.saveConfig()
                }
            )) {
                Text("浅色原生 (默认还原)").tag(1)
                Text("深色液态玻璃").tag(2)
                Text("跟随系统").tag(0)
            }
        }

        Section("关于 LiquidMusic iOS 26") {
            VStack(alignment: .leading, spacing: 8) {
                Text("严格遵循 Apple Human Interface Guidelines 与 iOS 26 原生 Liquid Glass 架构：")
                    .font(.subheadline.weight(.semibold))
                Text("• 底部标签栏采用系统原生 TabView + tabBarMinimizeBehavior(.onScrollDown) + tabViewBottomAccessory 实现真实的液态折射与滚动自动折叠。\n• 全屏播放控制按钮采用 GlassEffectContainer + .glassEffect(.regular.interactive())。\n• 支持后台音频播放与锁屏控制中心。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }
}
