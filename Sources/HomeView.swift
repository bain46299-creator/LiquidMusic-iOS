import SwiftUI

struct HomeView: View {
    @Environment(AudioPlayerManager.self) private var player

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Hero Card 1: Crimson Glass Snow-Globe (1:1 photo-5.jpg)
                    Button {
                        player.playTrack(id: "st-holiday")
                        player.showNowPlaying = true
                    } label: {
                        VStack(spacing: 14) {
                            Text("声临其境 · 液态玻璃\n畅听全网无损音乐")
                                .font(.system(size: 27, weight: .bold))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.white)
                                .lineSpacing(3)

                            CrimsonGlobeVisual()

                            VStack(spacing: 5) {
                                Text("立即聆听精选无损歌单")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                Text("内置网易云 · 波点示例曲库，点击即刻播放")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                        }
                        .padding(.vertical, 26)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity)
                        .background(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.49, green: 0.03, blue: 0.09),
                                    Color(red: 0.28, green: 0.01, blue: 0.04),
                                    Color(red: 0.13, green: 0.004, blue: 0.016)
                                ],
                                center: .center,
                                startRadius: 20,
                                endRadius: 280
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .shadow(color: .black.opacity(0.16), radius: 18, y: 10)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18)

                    // Hero Card 2: Midnight Chromatic Equalizer (1:1 photo-4.jpg & photo-5.jpg)
                    Button {
                        player.openSources(tab: "netease")
                    } label: {
                        VStack(spacing: 16) {
                            Text("全平台自由连接\n网易云 · 波点 · 自定义源")
                                .font(.system(size: 27, weight: .bold))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.white)
                                .lineSpacing(3)

                            MidnightEqualizerVisual(isPlaying: player.isPlaying)

                            VStack(spacing: 5) {
                                Text("一键配置网易云 & 波点音乐源")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                Text("支持歌单导入、在线搜歌、同步歌词与本地 FLAC")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.78))
                            }
                        }
                        .padding(.vertical, 26)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity)
                        .background(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.08, green: 0.20, blue: 0.50),
                                    Color(red: 0.04, green: 0.08, blue: 0.21),
                                    Color(red: 0.02, green: 0.03, blue: 0.06)
                                ],
                                center: .center,
                                startRadius: 15,
                                endRadius: 270
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 18, y: 10)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18)

                    // Horizontal Shelves below Hero Cards (scrolling demonstrates native Liquid Glass minimize)
                    HomeShelfSection(
                        title: "网易云精选",
                        actionLabel: "连接网易云",
                        tracks: player.tracks.filter { $0.source == .netease },
                        onHeaderAction: { player.openSources(tab: "netease") }
                    )

                    HomeShelfSection(
                        title: "波点音乐热门",
                        actionLabel: "连接波点",
                        tracks: player.tracks.filter { $0.source == .bodian },
                        onHeaderAction: { player.openSources(tab: "bodian") }
                    )

                    HomeShelfSection(
                        title: "最近播放",
                        actionLabel: "管理音源",
                        tracks: recentTracks,
                        onHeaderAction: { player.openSources(tab: "local") }
                    )
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .background(Color(.systemBackground))
            .navigationTitle("首页")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        player.openSources(tab: "settings")
                    } label: {
                        Text("XH")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.62, green: 0.66, blue: 0.89), Color(red: 0.43, green: 0.49, blue: 0.78)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("账户与音乐源设置")
                }
            }
        }
    }

    private var recentTracks: [Track] {
        let matched = player.recentIds.compactMap { id in
            player.tracks.first(where: { $0.id == id })
        }
        return matched.isEmpty ? Array(player.tracks.prefix(6)) : matched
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
                    .font(.system(size: 21, weight: .bold))
                Spacer()
                Button(actionLabel, action: onHeaderAction)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.blue)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(tracks) { track in
                        Button {
                            player.playTrack(id: track.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    TrackArtworkView(track: track, cornerRadius: 14)
                                        .frame(width: 148, height: 148)
                                        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)

                                    Text(track.sourceLabel)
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
