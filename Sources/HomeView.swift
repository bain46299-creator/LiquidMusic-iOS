import SwiftUI

struct HomeView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        ForEach(OfficialMusic.allCases) { site in
                            PlatformLoginButton(service: site)
                                .padding(11)
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 19))
                        }
                    }
                    .padding(.horizontal, 18)

                    FeatureCard(title: "冬日留声", detail: "佳节晶球 · 离线试听", crimson: true) {
                        player.playStation("holiday")
                        player.showNowPlaying = true
                    }

                    if !recentTracks.isEmpty {
                        HomeShelfSection(title: "最近播放", actionLabel: "管理音源", tracks: recentTracks) {
                            player.openSources(tab: "accounts")
                        }
                    } else {
                        HomeShelfSection(title: "离线精选", actionLabel: "导入音乐",
                                         tracks: player.tracks.filter { $0.isDemo && $0.id != "st-holiday" }) {
                            player.openSources(tab: "local")
                        }
                    }

                    FeatureCard(title: "听你的收藏", detail: "从「文件」导入歌曲和歌词", crimson: false) {
                        player.openSources(tab: "local")
                    }
                    if !libraryTracks.isEmpty {
                        HomeShelfSection(title: "我的曲库", actionLabel: "添加歌曲", tracks: libraryTracks) {
                            player.openSources(tab: "local")
                        }
                    }
                }
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .background(Color(.systemBackground))
            .navigationTitle("首页")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        player.openSources(tab: "accounts")
                    } label: {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                    }
                    .accessibilityLabel("扫码登录与音源设置")
                }
            }
        }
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
    let crimson: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Text(title)
                    .font(.largeTitle.bold())
                    .tracking(-0.7)
                    .multilineTextAlignment(.center)
                Group {
                    if crimson {
                        CrimsonGlobeVisual()
                    } else {
                        MidnightEqualizerVisual(isPlaying: player.isPlaying)
                    }
                }
                .accessibilityHidden(true)
                Label(detail, systemImage: crimson ? "play.fill" : "plus")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 20)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .environment(\.colorScheme, .dark)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .background(
                RadialGradient(colors: crimson ?
                    [Color(red: 0.72, green: 0.06, blue: 0.14), Color(red: 0.32, green: 0, blue: 0.04), Color(red: 0.10, green: 0.01, blue: 0.02)] :
                    [Color(red: 0.12, green: 0.25, blue: 0.57), Color(red: 0.04, green: 0.09, blue: 0.22), Color(red: 0.01, green: 0.02, blue: 0.05)],
                    center: .center, startRadius: 10, endRadius: 260)
            )
            .clipShape(.rect(cornerRadius: 24))
            .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
    }
}

private struct HomeShelfSection: View {
    @Environment(AudioPlayerManager.self) private var player
    let title: String
    let actionLabel: String
    let tracks: [Track]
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
            }
            .padding(.horizontal, 20)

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
        .padding(.top, 8)
    }
}
