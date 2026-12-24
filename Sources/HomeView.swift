import SwiftUI

/// Apple Music style home: large title + avatar, compact login entries,
/// then shelf sections straight away. No full-screen hero cards blocking
/// the music.
struct HomeView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    HStack(alignment: .center) {
                        Text("首页")
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button {
                            player.openSources(tab: "accounts")
                        } label: {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 30))
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(.blue)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("登录与音源设置")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

                    // Compact same-device login entries for NetEase & QQ.
                    let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        ForEach(OfficialMusic.allCases) { site in
                            PlatformLoginButton(service: site)
                                .padding(11)
                                .frame(maxWidth: .infinity, minHeight: 56)
                                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
                        }
                    }
                    .padding(.horizontal, 16)

                    if !recentTracks.isEmpty {
                        HomeShelfSection(title: "最近播放", actionLabel: "管理音源", tracks: recentTracks) {
                            player.openSources(tab: "accounts")
                        }
                    }

                    HomeShelfSection(
                        title: "网易云热歌榜",
                        actionLabel: player.isSyncingNetease ? "加载中…" : "刷新榜单",
                        tracks: neteaseTracks,
                        emptyText: "暂无网易云歌曲，点「播放榜单」直接听，或刷新榜单",
                        actionDisabled: player.isSyncingNetease,
                        playLabel: "播放榜单",
                        playDisabled: player.isSyncingNetease,
                        onPlay: { Task { await player.loadNeteaseHotChart(autoplay: true) } }
                    ) {
                        Task { await player.loadNeteaseHotChart(autoplay: false) }
                    }

                    HomeShelfSection(
                        title: "QQ 音乐热门",
                        actionLabel: player.isSyncingQQ ? "加载中…" : "刷新热门",
                        tracks: qqTracks,
                        emptyText: "暂无 QQ 音乐歌曲，点「播放热门」直接听，或刷新热门",
                        actionDisabled: player.isSyncingQQ,
                        playLabel: "播放热门",
                        playDisabled: player.isSyncingQQ,
                        onPlay: { Task { await player.loadQQHotTracks(autoplay: true) } }
                    ) {
                        Task { await player.loadQQHotTracks(autoplay: false) }
                    }

                    if !libraryTracks.isEmpty {
                        HomeShelfSection(title: "我的曲库", actionLabel: "导入音乐", tracks: libraryTracks) {
                            player.openSources(tab: "local")
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            // Reserve scroll room for the floating mini-player accessory
            // plus tab bar, so the last shelf can scroll fully clear of
            // them instead of ending underneath the glass.
            .contentMargins(.bottom, 110, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .background(Color(.systemBackground))
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var neteaseTracks: [Track] {
        Array(player.tracks.filter { $0.source == .netease && !$0.isDemo }.prefix(12))
    }

    private var qqTracks: [Track] {
        Array(player.tracks.filter { $0.source == .qq && !$0.isDemo }.prefix(12))
    }

    private var recentTracks: [Track] {
        player.recentIds.compactMap { id in player.tracks.first(where: { $0.id == id }) }
    }

    private var libraryTracks: [Track] {
        Array(player.tracks.lazy.filter { !$0.isDemo }.prefix(20))
    }
}

private struct HomeShelfSection: View {
    @Environment(AudioPlayerManager.self) private var player
    let title: String
    let actionLabel: String
    let tracks: [Track]
    var emptyText: String = "暂无歌曲"
    var actionDisabled: Bool = false
    var playLabel: String? = nil
    var playDisabled: Bool = false
    var onPlay: (() -> Void)? = nil
    let onHeaderAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.title2.bold())
                    .lineLimit(1)
                Spacer()
                if let playLabel, let onPlay {
                    Button(action: onPlay) {
                        Label(playLabel, systemImage: "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .disabled(playDisabled)
                    .opacity(playDisabled ? 0.5 : 1)
                }
                Button(actionLabel, action: onHeaderAction)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .disabled(actionDisabled)
                    .opacity(actionDisabled ? 0.5 : 1)
            }
            .padding(.horizontal, 20)

            if tracks.isEmpty {
                Text(emptyText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(tracks) { track in
                            Button {
                                player.playTrack(id: track.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack(alignment: .topLeading) {
                                        TrackArtworkView(track: track, cornerRadius: 12)
                                            .frame(width: 164, height: 164)
                                            .shadow(color: .black.opacity(0.10), radius: 8, y: 4)

                                        Text(track.mediaLabel)
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(track.source.badgeColor.opacity(0.88))
                                            .clipShape(Capsule())
                                            .padding(8)
                                    }
                                    Text(track.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 164, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }
}
