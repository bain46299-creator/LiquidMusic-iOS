import SwiftUI

@main
struct LiquidMusicApp: App {
    @State private var player = AudioPlayerManager()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(player)
                .preferredColorScheme(resolvedColorScheme)
        }
    }

    private var resolvedColorScheme: ColorScheme? {
        switch player.config.preferredColorScheme {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }
}

struct RootTabView: View {
    @Environment(AudioPlayerManager.self) private var player
    @State private var selectedTab: AppTab = .home

    var body: some View {
        ZStack(alignment: .top) {
            // Native iOS 26 Liquid Glass TabView + Scroll Minimize + Floating Mini-Player Accessory!
            TabView(selection: $selectedTab) {
                Tab("首页", systemImage: "house.fill", value: AppTab.home) {
                    HomeView()
                }

                Tab("广播", systemImage: "dot.radiowaves.left.and.right", value: AppTab.radio) {
                    RadioView()
                }

                Tab("资料库", systemImage: "music.note.square.stack.fill", value: AppTab.library) {
                    LibraryView()
                }

                Tab("搜索", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                    SearchView(selectedTab: $selectedTab)
                }
            }
            .tint(.blue)
            .tabBarMinimizeBehavior(.onScrollDown)
            .tabViewBottomAccessory {
                MiniPlayerAccessoryView()
            }
            .sheet(isPresented: Bindable(player).showNowPlaying) {
                NowPlayingSheetView()
                    .environment(player)
                    .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: Bindable(player).showSourceCenter) {
                SourceCenterSheet()
                    .environment(player)
                    .presentationDetents([.large])
            }

            // Floating Liquid Glass Toast Notification
            if let toast = player.toastMessage {
                Text(toast)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: player.toastMessage)
    }
}

/// Native iOS 26 TabView Bottom Accessory that automatically adapts between
/// stacked floating pill (.expanded, photo-1/2/3/5) and inline compact pill (.inline, photo-4).
struct MiniPlayerAccessoryView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        let isInline = (placement == .inline)
        HStack(spacing: 11) {
            TrackArtworkView(track: player.currentTrack, cornerRadius: 8)
                .frame(width: isInline ? 30 : 34, height: isInline ? 30 : 34)
                .shadow(color: .black.opacity(0.14), radius: 4, y: 2)

            Text(player.currentTrack.title)
                .font(.system(size: isInline ? 14 : 15, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

            if !isInline {
                Button {
                    player.nextTrack()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下一首")
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            player.showNowPlaying = true
        }
    }
}
