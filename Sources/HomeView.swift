import SwiftUI

struct HomeView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    // Authentic Apple Music top header inside ScrollView so scrolling down produces
                    // pure progressive soft blur under the status bar with ZERO hard navigation bar slab (1:1 photo-2.jpg)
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
                        .accessibilityLabel("扫码登录与音源设置")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

                    // Official isolated WebKit QR-login sessions for NetEase & QQ Music (from v1.1.0)
                    let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        ForEach(OfficialMusic.allCases) { site in
                            PlatformLoginButton(service: site)
                                .padding(11)
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 19))
                        }
                    }
                    .padding(.horizontal, 16)

                    // Hero Card 1: Tall Crimson 3D Acoustic Snow-Globe (1:1 Apple Music photo-2.jpg proportions)
                    FeatureCard(
                        title: "佳节快乐加倍\n网易云热歌直连",
                        detail: "立即聆听网易云热歌榜",
                        subtitle: "免配置直连 320k 在线播放 · 支持官方扫码听歌",
                        crimson: true,
                        disabled: player.isSyncingNetease
                    ) {
                        Task { await player.loadNeteaseHotChart(autoplay: true) }
                    }

                    // Hero Card 2: Tall Midnight Chromatic Equalizer (1:1 Apple Music photo-2.jpg proportions)
                    FeatureCard(
                        title: "全平台自由畅听\nQQ 音乐 · 网易云",
                        detail: "立即聆听 QQ 音乐热门",
                        subtitle: "支持在线搜歌、歌单导入、同步歌词与本地 FLAC",
                        crimson: false,
                        disabled: player.isSyncingQQ
                    ) {
                        Task { await player.loadQQHotTracks(autoplay: true) }
                    }

                    HomeShelfSection(
                        title: "网易云热歌榜",
                        actionLabel: player.isSyncingNetease ? "加载中…" : "刷新榜单",
                        tracks: neteaseTracks,
                        emptyText: "暂无网易云歌曲，点右上角刷新榜单",
                        actionDisabled: player.isSyncingNetease
                    ) {
                        Task { await player.loadNeteaseHotChart(autoplay: false) }
                    }

                    HomeShelfSection(
                        title: "QQ 音乐热门",
                        actionLabel: player.isSyncingQQ ? "加载中…" : "刷新热门",
                        tracks: qqTracks,
                        emptyText: "暂无 QQ 音乐歌曲，点右上角刷新热门",
                        actionDisabled: player.isSyncingQQ
                    ) {
                        Task { await player.loadQQHotTracks(autoplay: false) }
                    }

                    if !recentTracks.isEmpty {
                        HomeShelfSection(title: "最近播放", actionLabel: "管理音源", tracks: recentTracks) {
                            player.openSources(tab: "accounts")
                        }
                    }

                    if !libraryTracks.isEmpty {
                        HomeShelfSection(title: "我的曲库", actionLabel: "导入音乐", tracks: libraryTracks) {
                            player.openSources(tab: "local")
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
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

private struct FeatureCard: View {
    @Environment(AudioPlayerManager.self) private var player
    let title: String
    let detail: String
    let subtitle: String
    let crimson: Bool
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 16) {
                Text(title)
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.5)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                Group {
                    if crimson {
                        CrimsonGlobeVisual()
                    } else {
                        MidnightEqualizerVisual(isPlaying: player.isPlaying)
                    }
                }
                .accessibilityHidden(true)
                VStack(spacing: 6) {
                    Label(detail, systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 11)
                        .padding(.horizontal, 20)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .environment(\.colorScheme, .dark)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 30)
            .frame(maxWidth: .infinity, minHeight: 458)
            .background(
                RadialGradient(colors: crimson ?
                    [Color(red: 0.62, green: 0.04, blue: 0.10), Color(red: 0.28, green: 0.01, blue: 0.04), Color(red: 0.11, green: 0.005, blue: 0.015)] :
                    [Color(red: 0.10, green: 0.22, blue: 0.54), Color(red: 0.04, green: 0.08, blue: 0.21), Color(red: 0.015, green: 0.025, blue: 0.055)],
                    center: .center, startRadius: 16, endRadius: 310)
            )
            .clipShape(.rect(cornerRadius: 26))
            .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.75 : 1)
        .padding(.horizontal, 16)
    }
}

private struct HomeShelfSection: View {
    @Environment(AudioPlayerManager.self) private var player
    let title: String
    let actionLabel: String
    let tracks: [Track]
    var emptyText: String = "暂无歌曲"
    var actionDisabled: Bool = false
    let onHeaderAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.title2.bold())
                Spacer()
                Button(actionLabel, action: onHeaderAction)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .disabled(actionDisabled)
            }
            .padding(.horizontal, 20)

            if tracks.isEmpty {
                Text(emptyText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
            } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(tracks) { track in
                        Button {
                            player.playTrack(id: track.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    TrackArtworkView(track: track, cornerRadius: 14)
                                        .frame(width: 148, height: 148)
                                        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)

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
                            .frame(width: 148, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
            }
        }
        .padding(.top, 8)
    }
}
