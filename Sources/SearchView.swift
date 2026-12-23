import SwiftUI

struct SearchView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Binding var selectedTab: AppTab

    @State private var searchText: String = ""
    @State private var searchScope: String = "all" // all | itunes | netease | bodian | custom
    @State private var showPromoCard: Bool = true
    @State private var searchTask: Task<Void, Never>?
    @State private var onlineResults: [Track] = []
    @State private var isSearchingOnline: Bool = false
    @State private var onlineError: String?
    @State private var activeCategoryFilter: SearchCategoryItem?

    private let gridCols = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Source Scope Selector Pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            scopeChip("全部曲库", key: "all")
                            scopeChip("iTunes 实时试听", key: "itunes")
                            scopeChip("网易云音乐", key: "netease")
                            scopeChip("波点音乐", key: "bodian")
                            scopeChip("自定义 API", key: "custom")
                        }
                        .padding(.horizontal, 20)
                    }

                    if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                        searchResultsSection
                    } else if let cat = activeCategoryFilter {
                        categoryFilterSection(cat)
                    } else {
                        defaultExploreSection
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .background(Color(.systemBackground))
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "艺人、歌曲、歌词与其他内容")
            .onSubmit(of: .search) {
                startSearch()
            }
            .onChange(of: searchText) { _, _ in clearSearch() }
            .onChange(of: searchScope) { _, _ in
                if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                    startSearch()
                }
            }
        }
    }

    private func scopeChip(_ title: String, key: String) -> some View {
        let active = searchScope == key
        return Button {
            searchScope = key
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? .white : .secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(active ? Color.blue : Color(.secondarySystemBackground))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Default Search Explore (Exact photo-1.png)

    private var defaultExploreSection: some View {
        VStack(spacing: 16) {
            if showPromoCard {
                ZStack(alignment: .topTrailing) {
                    VStack(spacing: 16) {
                        // Floating Colorful Source Orbs
                        HStack(spacing: 12) {
                            sourceOrb("网易云", colors: [Color(red: 1.0, green: 0.23, blue: 0.19), Color(red: 0.76, green: 0.05, blue: 0.12)]) {
                                player.openSources(tab: "netease")
                            }
                            sourceOrb("波点", colors: [Color(red: 0.22, green: 0.61, blue: 1.0), Color(red: 0.0, green: 0.40, blue: 0.90)]) {
                                player.openSources(tab: "bodian")
                            }
                            .offset(y: -8)
                            sourceOrb("iTunes", colors: [Color(red: 1.0, green: 0.33, blue: 0.44), Color(red: 0.85, green: 0.09, blue: 0.26)]) {
                                player.openSources(tab: "itunes")
                            }
                            sourceOrb("无损", colors: [Color(red: 0.48, green: 0.47, blue: 0.96), Color(red: 0.29, green: 0.28, blue: 0.79)]) {
                                player.openSources(tab: "local")
                            }
                        }
                        .padding(.top, 38)
                        .padding(.bottom, 16)

                        Text("全网音源 · 自由聚合\n一键直连网易云与波点")
                            .font(.system(size: 24, weight: .bold))
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)

                        Text("无损音质畅听，支持自定义 API 与歌单导入。\n内置 iTunes 实时试听与本地 FLAC / MP3 解析。")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)

                        Button {
                            player.openSources(tab: "netease")
                        } label: {
                            Text("连接音乐源")
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 36)
                                .frame(height: 44)
                                .background(Color(red: 0.18, green: 0.49, blue: 0.96))
                                .clipShape(Capsule())
                                .shadow(color: Color.blue.opacity(0.28), radius: 10, y: 5)
                        }
                        .buttonStyle(.plain)

                        Button("查看所有音源方案") {
                            player.openSources(tab: "custom")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 0.18, green: 0.49, blue: 0.96))
                        .padding(.bottom, 6)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: .black.opacity(0.07), radius: 18, y: 6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .stroke(Color.black.opacity(0.04), lineWidth: 0.6)
                    )

                    Button {
                        withAnimation(.snappy) { showPromoCard = false }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color(.tertiarySystemFill))
                            .clipShape(Circle())
                    }
                    .padding(14)
                    .accessibilityLabel("关闭提示卡片")
                }
                .padding(.horizontal, 20)
            }

            // 2-Column Editorial Color Category Grid (Exact photo-1.png colors)
            LazyVGrid(columns: gridCols, spacing: 12) {
                ForEach(SampleCatalog.searchCategories) { item in
                    Button {
                        if item.categoryKey == "radio" {
                            selectedTab = .radio
                        } else {
                            activeCategoryFilter = item
                        }
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(
                                colors: [item.colorTop, item.colorBottom],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            VStack(alignment: .leading) {
                                Text(item.badge)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.white.opacity(0.22))
                                    .clipShape(Capsule())
                                Spacer()
                                Text(item.title)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .padding(14)
                        }
                        .frame(height: 108)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func sourceOrb(_ title: String, colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: colors[0].opacity(0.32), radius: 10, y: 5)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Category Filter View

    private func categoryFilterSection(_ cat: SearchCategoryItem) -> some View {
        let matched = player.tracks.filter { $0.category == cat.categoryKey || $0.source.rawValue == cat.categoryKey }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(cat.title) (\(matched.count))")
                    .font(.system(size: 19, weight: .bold))
                Spacer()
                Button("返回探索") { activeCategoryFilter = nil }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.blue)
            }
            .padding(.horizontal, 20)

            ForEach(matched) { track in
                Button {
                    player.playTrack(id: track.id)
                } label: {
                    TrackListRow(track: track, isCurrent: player.currentTrack.id == track.id)
                        .padding(.horizontal, 20)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Live Multi-Source Search Results

    private var searchResultsSection: some View {
        let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let localMatches = player.tracks.filter { t in
            if searchScope != "all" && t.source.rawValue != searchScope {
                return false
            }
            return t.title.lowercased().contains(q)
                || t.artist.lowercased().contains(q)
                || t.album.lowercased().contains(q)
                || t.lrcText.lowercased().contains(q)
        }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("曲库匹配 (\(localMatches.count))")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Button {
                    startSearch()
                } label: {
                    Label("联网搜索", systemImage: "magnifyingglass.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.blue)
                }
            }
            .padding(.horizontal, 20)

            ForEach(localMatches) { track in
                Button {
                    player.playTrack(id: track.id)
                } label: {
                    TrackListRow(track: track, isCurrent: player.currentTrack.id == track.id)
                        .padding(.horizontal, 20)
                }
                .buttonStyle(.plain)
            }

            if isSearchingOnline {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在查询在线音乐源…")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }

            if let err = onlineError {
                Text(err)
                    .font(.system(size: 13))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 20)
            }

            if !onlineResults.isEmpty {
                Text("在线音源结果 (\(onlineResults.count))")
                    .font(.system(size: 17, weight: .bold))
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

                ForEach(onlineResults) { track in
                    Button {
                        player.addAndPlay(track)
                        player.showToast("已加入曲库并开始播放")
                    } label: {
                        TrackListRow(track: track, isCurrent: player.currentTrack.id == track.id)
                            .padding(.horizontal, 20)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func clearSearch() {
        searchTask?.cancel()
        searchTask = nil
        onlineResults = []
        onlineError = nil
        isSearchingOnline = false
    }

    private func startSearch() {
        clearSearch()
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let scope = searchScope
        let config = player.config
        isSearchingOnline = true
        searchTask = Task { @MainActor in
            do {
                let results: [Track]
                switch scope {
                case "netease":
                    results = try await MusicSourceService.shared.searchNetease(query: q, config: config)
                case "bodian":
                    results = try await MusicSourceService.shared.searchBodian(query: q, config: config)
                case "custom":
                    results = try await MusicSourceService.shared.searchCustomAPI(query: q, template: config.customApiTemplate)
                default:
                    results = try await MusicSourceService.shared.searchITunes(query: q)
                }
                guard !Task.isCancelled else { return }
                onlineResults = PlaybackRules.unique(results, id: { $0.id })
                if onlineResults.isEmpty { onlineError = "未找到结果，可以换个音源再试。" }
            } catch {
                guard !Task.isCancelled else { return }
                onlineError = error.localizedDescription
            }
            isSearchingOnline = false
        }
    }
}
