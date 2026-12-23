import SwiftUI

struct LibraryView: View {
    @Environment(AudioPlayerManager.self) private var player

    private let gridCols = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Exact iOS Grouped Rows (photo-2.png)
                    VStack(spacing: 0) {
                        NavigationLink {
                            LibraryPlaylistsView()
                        } label: {
                            LibraryCategoryRow(icon: "music.note.list", title: "播放列表", detail: "4")
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            LibraryArtistsView()
                        } label: {
                            LibraryCategoryRow(icon: "music.mic", title: "艺人", detail: "\(uniqueArtists.count)")
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            LibraryAlbumsView()
                        } label: {
                            LibraryCategoryRow(icon: "square.stack", title: "专辑", detail: "\(uniqueAlbums.count)")
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            LibrarySongsView(title: "所有歌曲", tracks: player.tracks)
                        } label: {
                            LibraryCategoryRow(icon: "music.note", title: "歌曲", detail: "\(player.tracks.count)")
                        }
                        .buttonStyle(.plain)

                        Button {
                            player.openSources(tab: "accounts")
                        } label: {
                            LibraryCategoryRow(
                                icon: "globe",
                                title: "音乐账号与音源",
                                detail: activeSourceSummary,
                                detailColor: .blue
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)

                    // Recently Added 2-Column Artwork Grid
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("最近添加")
                                .font(.system(size: 21, weight: .bold))
                            Spacer()
                            Button("+ 导入音频") {
                                player.openSources(tab: "local")
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.blue)
                        }
                        .padding(.horizontal, 20)

                        LazyVGrid(columns: gridCols, spacing: 16) {
                            ForEach(Array(player.tracks.prefix(8))) { track in
                                Button {
                                    player.playTrack(id: track.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ZStack(alignment: .topLeading) {
                                            TrackArtworkView(track: track, cornerRadius: 14)
                                                .aspectRatio(1, contentMode: .fit)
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
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .background(Color(.systemBackground))
            .navigationTitle("资料库")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            // Native iOS 26 ToolbarItemGroup renders automatically as the exact dual-icon Liquid Glass capsule
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        player.openSources(tab: "local")
                    } label: {
                        Image(systemName: "text.badge.plus")
                    }
                    .accessibilityLabel("导入音乐")

                    Button {
                        player.openSources(tab: "accounts")
                    } label: {
                        Image(systemName: "checklist")
                    }
                    .accessibilityLabel("管理音乐源")
                }
            }
        }
    }

    private var uniqueArtists: [String] {
        Array(Set(player.tracks.map(\.artist)))
    }

    private var uniqueAlbums: [String] {
        Array(Set(player.tracks.map { $0.album + "\u{1f}" + $0.artist }))
    }

    private var activeSourceSummary: String {
        "网易云 · QQ 音乐"
    }
}

private struct LibraryCategoryRow: View {
    let icon: String
    let title: String
    let detail: String
    var detailColor: Color = .secondary

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 28, alignment: .center)

            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(detail)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(detailColor)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .frame(minHeight: 54)

                Divider()
            }
        }
    }
}

struct LibrarySongsView: View {
    @Environment(AudioPlayerManager.self) private var player
    let title: String
    let tracks: [Track]

    private var liveTracks: [Track] {
        tracks.compactMap { snapshot in player.tracks.first(where: { $0.id == snapshot.id }) }
    }

    var body: some View {
        Group {
            if liveTracks.isEmpty {
                ContentUnavailableView {
                    Label("暂无歌曲", systemImage: "music.note")
                } description: {
                    Text("导入或搜索歌曲后会显示在这里。")
                }
            } else {
                List {
                    ForEach(liveTracks) { track in
                        Button {
                            player.playTrack(id: track.id)
                        } label: {
                            TrackListRow(track: track, isCurrent: player.currentTrack.id == track.id)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !track.isDemo {
                                Button(role: .destructive) {
                                    player.deleteTrack(id: track.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(title)
    }
}

private struct LibraryPlaylistsView: View {
    @Environment(AudioPlayerManager.self) private var player

    var body: some View {
        List {
            NavigationLink {
                LibrarySongsView(title: "我喜欢的音乐", tracks: player.tracks.filter { player.favorites.contains($0.id) })
            } label: {
                PlaylistRow(title: "我喜欢的音乐", subtitle: "\(player.tracks.filter { player.favorites.contains($0.id) }.count) 首歌曲", kind: .neteaseRed)
            }

            NavigationLink {
                LibrarySongsView(title: "网易云歌单", tracks: player.tracks.filter { $0.source == .netease })
            } label: {
                PlaylistRow(title: "网易云音乐歌单", subtitle: "\(player.tracks.filter { $0.source == .netease }.count) 首歌曲", kind: .neteaseNight)
            }

            NavigationLink {
                LibrarySongsView(title: "波点音乐精选", tracks: player.tracks.filter { $0.source == .bodian })
            } label: {
                PlaylistRow(title: "波点音乐精选", subtitle: "\(player.tracks.filter { $0.source == .bodian }.count) 首歌曲", kind: .bodianBlue)
            }

            NavigationLink {
                LibrarySongsView(title: "本地与自定义曲库", tracks: player.tracks.filter { $0.source == .local || $0.source == .custom || $0.source == .itunes })
            } label: {
                PlaylistRow(title: "本地与自定义曲库", subtitle: "\(player.tracks.filter { $0.source == .local || $0.source == .custom || $0.source == .itunes }.count) 首歌曲", kind: .violetDream)
            }
        }
        .listStyle(.plain)
        .navigationTitle("播放列表")
    }
}

private struct PlaylistRow: View {
    let title: String
    let subtitle: String
    let kind: BuiltInArtwork

    var body: some View {
        HStack(spacing: 12) {
            BuiltInArtworkGraphic(kind: kind)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct LibraryArtistsView: View {
    @Environment(AudioPlayerManager.self) private var player

    var body: some View {
        let grouped = Dictionary(grouping: player.tracks, by: \.artist)
        let keys = grouped.keys.sorted()
        List {
            ForEach(keys, id: \.self) { artist in
                let list = grouped[artist] ?? []
                NavigationLink {
                    LibrarySongsView(title: artist, tracks: list)
                } label: {
                    HStack(spacing: 12) {
                        if let first = list.first {
                            TrackArtworkView(track: first, cornerRadius: 24)
                                .frame(width: 48, height: 48)
                                .clipShape(Circle())
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artist).font(.system(size: 16, weight: .semibold))
                            Text("\(list.count) 首曲目").font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("艺人")
    }
}

private struct LibraryAlbumsView: View {
    @Environment(AudioPlayerManager.self) private var player
    private let cols = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        let grouped = Dictionary(grouping: player.tracks, by: { $0.album + "\u{1f}" + $0.artist })
        let keys = grouped.keys.sorted()
        ScrollView {
            LazyVGrid(columns: cols, spacing: 16) {
                ForEach(keys, id: \.self) { key in
                    let list = grouped[key] ?? []
                    if let first = list.first {
                        NavigationLink {
                            LibrarySongsView(title: first.album, tracks: list)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                TrackArtworkView(track: first, cornerRadius: 14)
                                    .aspectRatio(1, contentMode: .fit)
                                Text(first.album)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(first.artist)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("专辑")
    }
}

struct TrackListRow: View {
    let track: Track
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 12) {
            TrackArtworkView(track: track, cornerRadius: 10)
                .frame(width: 48, height: 48)
                .shadow(color: .black.opacity(0.07), radius: 4, y: 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(isCurrent ? Color.blue : .primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(track.mediaLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(track.source.badgeColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(track.source.badgeColor.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                    Text(track.artist)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Image(systemName: isCurrent ? "waveform" : "play.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isCurrent ? Color.blue : Color.secondary.opacity(0.55))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
