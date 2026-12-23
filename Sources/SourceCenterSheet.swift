import SwiftUI
import UniformTypeIdentifiers

struct SourceCenterSheet: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: String = "netease"

    // NetEase state
    @State private var neApiBase: String = ""
    @State private var nePlaylistInput: String = ""
    @State private var neQuery: String = ""
    @State private var neResults: [Track] = []
    @State private var neStatus: String = ""

    // QQ Music state
    @State private var qqPlaylistInput: String = ""
    @State private var qqQuery: String = ""
    @State private var qqResults: [Track] = []
    @State private var qqStatus: String = ""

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
    @State private var workTask: Task<Void, Never>?
    @State private var workGeneration: Int = 0

    private let tabs: [(String, String)] = [
        ("accounts", "扫码登录"),
        ("netease", "网易云直连"),
        ("qq", "QQ 音乐"),
        ("bodian", "波点音乐"),
        ("itunes", "iTunes 实时"),
        ("local", "本地音乐"),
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
                    case "accounts":
                        Section {
                            PlatformLoginButton(service: .netease)
                            PlatformLoginButton(service: .qq)
                        } header: {
                            Text("官方网页扫码登录")
                        } footer: {
                            Text("在官方网页扫码登录可听个人歌单与会员曲库。两个平台状态独立保存；也可以直接切到「网易云直连」或「QQ 音乐」免登录搜歌播放。")
                        }
                    case "netease": neteaseSection
                    case "qq": qqSection
                    case "bodian": bodianSection
                    case "itunes": itunesSection
                    case "local": localSection
                    case "custom": customSection
                    default: settingsSection
                    }
                }
            }
            .navigationTitle("账号与音源")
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
                bdPreset = player.config.bodianPreset
                bdApiBase = player.config.bodianApiBase
                bdQuality = player.config.bodianQuality
                customTemplate = player.config.customApiTemplate
            }
            .onDisappear {
                workGeneration += 1
                workTask?.cancel()
                workTask = nil
                isLoading = false
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .plainText, .data],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    startWork { generation in
                        let report = await MusicSourceService.shared.importLocalFilesWithReport(urls: urls)
                        guard isCurrent(generation) else { return }
                        let imported = report.tracks
                        let failureNote = report.failures.isEmpty ? "" : "\n" + report.failures.joined(separator: "\n")
                        if imported.isEmpty {
                            localStatus = "未导入任何音频（支持 MP3 / FLAC / WAV / M4A / AAC / AIFF；OGG 等格式 AVPlayer 不支持）" + failureNote
                        } else {
                            player.mergeTracks(imported, toast: "成功导入 \(imported.count) 首本地音乐")
                            if let first = imported.first {
                                player.playTrack(id: first.id)
                            }
                            localStatus = "已导入 \(imported.count) 首本地音频并自动提取封面与同名 LRC 歌词！" + failureNote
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
        case "qq": return Color(red: 0.19, green: 0.76, blue: 0.49)
        case "bodian": return Color.blue
        case "itunes": return Color(red: 0.98, green: 0.14, blue: 0.23)
        default: return Color.blue
        }
    }

    private func startWork(_ work: @escaping (Int) async -> Void) {
        workTask?.cancel()
        workGeneration += 1
        let generation = workGeneration
        isLoading = true
        workTask = Task {
            await work(generation)
            if generation == workGeneration {
                isLoading = false
            }
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        generation == workGeneration && !Task.isCancelled
    }

    // MARK: - 1. 网易云音乐

    @ViewBuilder
    private var neteaseSection: some View {
        Section { PlatformLoginButton(service: .netease) }

        Section("免配置在线搜歌（320k 直连）") {
            HStack {
                TextField("输入歌名或歌手，如 晴天 / 陈奕迅", text: $neQuery)
                Button("搜索") {
                    startWork { generation in
                        do {
                            neResults = try await MusicSourceService.shared.searchNetease(query: neQuery, config: player.config)
                            guard isCurrent(generation) else { return }
                            neStatus = neResults.isEmpty ? "未找到结果，可以换个关键词再试。" : "找到 \(neResults.count) 首网易云歌曲，点击即可播放！"
                        } catch {
                            guard isCurrent(generation) else { return }
                            neStatus = error.localizedDescription
                        }
                    }
                }
                .disabled(isLoading || neQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(neResults) { track in
                Button {
                    player.addAndPlay(track)
                    player.openPlayerAfterSources = true
                    dismiss()
                } label: {
                    TrackListRow(track: track, isCurrent: false)
                }
                .buttonStyle(.plain)
            }
        }

        Section("一键载入网易云官方榜单") {
            Button("载入网易云热歌榜 (3778678)") { loadNeteaseChart("3778678", name: "网易云热歌榜") }
                .foregroundStyle(Color(red: 0.90, green: 0.0, blue: 0.15))
            Button("载入网易云飙升榜 (19723756)") { loadNeteaseChart("19723756", name: "网易云飙升榜") }
            Button("载入网易云新歌榜 (3779629)") { loadNeteaseChart("3779629", name: "网易云新歌榜") }
        }

        Section("一键导入任意公开歌单（免配置）") {
            TextField("粘贴分享链接或歌单 ID (如 3778678)", text: $nePlaylistInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("解析并导入歌单") {
                loadNeteaseChart(nePlaylistInput, name: "网易云歌单")
            }
            .disabled(isLoading || nePlaylistInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }

        Section("可选 · 自有网易云公开曲库 API") {
            TextField("例如 https://your-netease-api.vercel.app", text: $neApiBase)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button("保存并测试连接") {
                player.config.neteaseApiBase = neApiBase.trimmingCharacters(in: .whitespacesAndNewlines)
                player.saveConfig()
                startWork { generation in
                    do {
                        neStatus = try await MusicSourceService.shared.testNeteaseConnection(baseURL: player.config.neteaseApiBase)
                        guard isCurrent(generation) else { return }
                        player.showToast(neStatus)
                    } catch {
                            guard isCurrent(generation) else { return }
                        neStatus = "连接测试未通过：\(error.localizedDescription)"
                    }
                }
            }
        }

        if !neStatus.isEmpty {
            Section("状态") {
                Text(neStatus).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func loadNeteaseChart(_ input: String, name: String) {
        player.config.neteaseApiBase = neApiBase.trimmingCharacters(in: .whitespacesAndNewlines)
        player.saveConfig()
        startWork { generation in
            do {
                let list = try await MusicSourceService.shared.importNeteasePlaylist(input: input, config: player.config)
                guard isCurrent(generation) else { return }
                guard !list.isEmpty else {
                    neStatus = "未导入任何歌曲，歌单可能为空或未公开。"
                    return
                }
                player.mergeTracks(list, toast: "已导入\(name) \(list.count) 首歌曲")
                neStatus = "成功导入 \(list.count) 首\(name)曲目！" + (list.count >= 40 ? "歌单较长时仅导入前 40–50 首。" : "")
                if let first = list.first {
                    player.playTrack(id: first.id)
                }
            } catch {
                            guard isCurrent(generation) else { return }
                neStatus = error.localizedDescription
            }
        }
    }

    // MARK: - 1B. QQ 音乐

    @ViewBuilder
    private var qqSection: some View {
        Section { PlatformLoginButton(service: .qq) }

        Section("QQ 音乐免配置搜歌（腾讯/JOOX 320k）") {
            HStack {
                TextField("输入歌名或歌手，如 周杰伦 / 晴天", text: $qqQuery)
                Button("搜索") {
                    startWork { generation in
                        do {
                            qqResults = try await MusicSourceService.shared.searchQQMusic(query: qqQuery, config: player.config)
                            guard isCurrent(generation) else { return }
                            qqStatus = qqResults.isEmpty ? "未找到结果，可以换个关键词再试。" : "找到 \(qqResults.count) 首 QQ 音乐歌曲，点击即可播放！"
                        } catch {
                            guard isCurrent(generation) else { return }
                            qqStatus = error.localizedDescription
                        }
                    }
                }
                .disabled(isLoading || qqQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Button("一键载入 QQ 音乐精选热歌") {
                startWork { generation in
                    let loaded = await player.loadQQHotTracks(autoplay: true)
                    guard isCurrent(generation) else { return }
                    qqStatus = loaded ? "已载入 QQ 音乐热门曲目并开始播放！" : "QQ 音乐热门载入失败，请稍后重试。"
                }
            }
            .foregroundStyle(Color(red: 0.19, green: 0.76, blue: 0.49))

            ForEach(qqResults) { track in
                Button {
                    player.addAndPlay(track)
                    player.openPlayerAfterSources = true
                    dismiss()
                } label: {
                    TrackListRow(track: track, isCurrent: false)
                }
                .buttonStyle(.plain)
            }
        }

        Section("导入 QQ 音乐公开歌单") {
            TextField("粘贴 QQ 音乐歌单链接或 ID (如 7812286666)", text: $qqPlaylistInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("解析并导入 QQ 歌单") {
                startWork { generation in
                    do {
                        let list = try await MusicSourceService.shared.importQQPlaylist(input: qqPlaylistInput)
                        guard isCurrent(generation) else { return }
                        guard !list.isEmpty else {
                            qqStatus = "未导入任何歌曲，歌单可能为空或未公开。"
                            return
                        }
                        player.mergeTracks(list, toast: "已导入 QQ 音乐 \(list.count) 首")
                        qqStatus = "成功导入 \(list.count) 首 QQ 音乐歌单曲目！" + (list.count >= 40 ? "歌单较长时仅导入前 40 首。" : "")
                        if let first = list.first {
                            player.playTrack(id: first.id)
                        }
                    } catch {
                            guard isCurrent(generation) else { return }
                        qqStatus = error.localizedDescription
                    }
                }
            }
            .disabled(isLoading || qqPlaylistInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }

        if !qqStatus.isEmpty {
            Section("状态") {
                Text(qqStatus).font(.footnote).foregroundStyle(.secondary)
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

            Picker("请求音质（以音源返回为准）", selection: $bdQuality) {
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
                    startWork { generation in
                        do {
                            bdResults = try await MusicSourceService.shared.searchBodian(query: bdQuery, config: player.config)
                            guard isCurrent(generation) else { return }
                            bdStatus = bdResults.isEmpty ? "未找到结果，可尝试更换接口或使用 iTunes 实时源" : "找到 \(bdResults.count) 首波点曲目"
                        } catch {
                            guard isCurrent(generation) else { return }
                            bdStatus = error.localizedDescription
                        }
                    }
                }
                .disabled(isLoading || bdQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(bdResults) { track in
                Button {
                    player.addAndPlay(track)
                    player.openPlayerAfterSources = true
                    dismiss()
                } label: {
                    TrackListRow(track: track, isCurrent: false)
                }
                .buttonStyle(.plain)
            }
        }

        Section("从歌名单生成合成演示曲目（不下载原曲）") {
            TextEditor(text: $bdBatchText)
                .frame(minHeight: 84)
            Button("批量导入到资料库") {
                startWork { generation in
                    let parsed = await MusicSourceService.shared.parseBodianTextList(bdBatchText)
                    guard isCurrent(generation) else { return }
                    if parsed.isEmpty {
                        bdStatus = "没有可导入的内容，请按「歌名 - 歌手」每行一首填写。"
                    } else {
                        player.mergeTracks(parsed, toast: "已导入演示曲目 \(parsed.count) 首")
                        bdStatus = "成功导入 \(parsed.count) 首演示曲目！"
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
                    startWork { generation in
                        do {
                            itResults = try await MusicSourceService.shared.searchITunes(query: itQuery)
                            guard isCurrent(generation) else { return }
                            itStatus = itResults.isEmpty ? "未找到试听曲目，可以换个关键词再试。" : "获取 \(itResults.count) 首实时试听曲目，点击即可播放！"
                        } catch {
                            guard isCurrent(generation) else { return }
                            itStatus = error.localizedDescription
                        }
                    }
                }
                .disabled(isLoading || itQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !itStatus.isEmpty {
                Text(itStatus).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(itResults) { track in
                Button {
                    player.addAndPlay(track)
                    player.openPlayerAfterSources = true
                    dismiss()
                } label: {
                    TrackListRow(track: track, isCurrent: false)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 4. 本地音乐文件导入

    @ViewBuilder
    private var localSection: some View {
        Section("从 iPhone「文件」App 导入音乐") {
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
                guard PlaybackRules.remoteURL(u) != nil else {
                    customStatus = "请输入以 http:// 或 https:// 开头的有效直链"
                    return
                }
                let track = Track(
                    id: PlaybackRules.stableID(prefix: "url", parts: [directTitle, directArtist, u]),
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
                startWork { generation in
                    let parsed = await MusicSourceService.shared.parseM3UOrJSON(m3uText)
                    guard isCurrent(generation) else { return }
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
        Section("外观") {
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

        Section("关于") {
            LabeledContent("液态音乐", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            Text("官方网页登录与资料库分开使用。内置电台是离线合成试听。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
