import SwiftUI
import AVKit

struct NowPlayingSheetView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(\.dismiss) private var dismiss

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSize
    enum SubMode { case artwork, lyrics, queue }
    @State private var subMode: SubMode = .artwork
    @State private var isScrubbing: Bool = false
    @State private var followLyrics: Bool = true
    @State private var scrubValue: Double = 0

    var body: some View {
        ZStack {
            // Apple Music authentic Living Blurred Artwork Backdrop
            ZStack {
                LinearGradient(
                    colors: player.currentTrack.primaryGradientColors + [Color.black],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                TrackArtworkView(track: player.currentTrack, cornerRadius: 0)
                    .scaleEffect(1.65)
                    .blur(radius: 72)
                    .saturation(1.65)
                    .brightness(-0.14)
                    .opacity(0.92)
                    .animation(.easeInOut(duration: 0.65), value: player.currentTrack.id)
                LinearGradient(
                    colors: [Color.black.opacity(0.18), Color.black.opacity(0.32), Color.black.opacity(0.62)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea()

            VStack(spacing: verticalSize == .compact ? 5 : 14) {
                // Top Grabber Bar
                Button {
                    dismiss()
                } label: {
                    Capsule()
                        .fill(.white.opacity(0.42))
                        .frame(width: 40, height: 5)
                        .frame(width: 80, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭播放器")

                // Cover, synchronized lyrics or the queue
                Group {
                    switch subMode {
                    case .artwork:
                        artworkStage
                    case .lyrics:
                        lyricsStage
                    case .queue:
                        queueStage
                    }
                }
                // The stage takes only the leftover height; header and
                // timeline must never be squeezed off screen by lyrics.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(0)

                trackHeader
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                if let error = player.playbackError {
                    Text(error).font(.footnote).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }

                timeline
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                transportControls
                if verticalSize != .compact && subMode == .artwork { volumeControls }
                modeSelector
            }
            .padding(.horizontal, 24)
            .onChange(of: player.currentTrack.id) { _, _ in
                isScrubbing = false
                scrubValue = 0
            }
        }
        .preferredColorScheme(.dark)
    }

    private var trackHeader: some View {
        // Track Metadata + Favorite
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(player.currentTrack.title)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(player.currentTrack.artist)
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(player.currentTrack.mediaLabel)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.18))
                        .clipShape(Capsule())
                    Text(player.currentTrack.playbackQuality)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.14))
                        .clipShape(Capsule())
                }
                .padding(.top, 2)
            }

            Spacer()

            Button {
                player.toggleFavorite()
            } label: {
                let isFav = player.favorites.contains(player.currentTrack.id)
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isFav ? Color(red: 1.0, green: 0.22, blue: 0.37) : .white)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.favorites.contains(player.currentTrack.id) ? "取消收藏" : "收藏歌曲")
        }
    }

    private var timeline: some View {
        // Scrubber Timeline
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { min(max(1, player.duration), isScrubbing ? scrubValue : player.currentTime) },
                    set: { val in scrubValue = val }
                ),
                in: 0...max(1, player.duration),
                onEditingChanged: { editing in
                    if editing { scrubValue = player.currentTime }
                    else if isScrubbing { player.seek(to: scrubValue) }
                    isScrubbing = editing
                }
            )
            .tint(.white)
            .disabled(player.duration <= 0)
            .accessibilityLabel("播放进度")
            .accessibilityValue("\(formatTime(isScrubbing ? scrubValue : player.currentTime))，共 \(formatTime(player.duration))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    player.seek(to: player.currentTime + 10)
                case .decrement:
                    player.seek(to: max(0, player.currentTime - 10))
                @unknown default:
                    break
                }
            }

            HStack {
                Text(formatTime(isScrubbing ? scrubValue : player.currentTime))
                Spacer()
                Text("-\(formatTime(max(0, player.duration - (isScrubbing ? scrubValue : player.currentTime))))")
            }
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var transportControls: some View {
        // Native iOS 26 Liquid Glass Transport Controls inside GlassEffectContainer
        GlassEffectContainer(spacing: 5) {
            HStack(spacing: 8) {
                Button {
                    player.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(player.isShuffle ? Color.cyan : .white.opacity(0.85))
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("随机播放")
                .accessibilityValue(player.isShuffle ? "已开启" : "已关闭")

                Button {
                    player.previousTrack()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上一首")

                Button {
                    player.togglePlayPause()
                } label: {
                    Group {
                        if player.isLoading { ProgressView().tint(.white) }
                        else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                    }
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 60, height: 60)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isLoading ? "取消加载" : (player.isPlaying ? "暂停" : "播放"))

                Button {
                    player.nextTrack()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下一首")

                Button {
                    player.cycleRepeat()
                } label: {
                    Image(systemName: player.repeatMode.systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.6) : Color.cyan)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("循环模式")
                .accessibilityValue(player.repeatMode.title)
            }
        }
        .padding(.vertical, 4)
    }

    private var volumeControls: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
            Slider(
                value: Binding(
                    get: { Double(player.volume) },
                    set: { player.setVolume(Float($0)) }
                ),
                in: 0...1
            )
            .tint(.white)
            .accessibilityLabel("音量")
            .accessibilityValue("\(Int(player.volume * 100))%")
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    private var modeSelector: some View {
        // Lyrics, system audio routing and queue
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 14) {
                modeButton(title: "歌词", icon: "quote.bubble", mode: .lyrics)
                AudioRouteButton()
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: Circle())
                modeButton(title: "队列", icon: "list.bullet", mode: .queue)
            }
        }
        .padding(.bottom, 10)
    }

    // MARK: - Sub-Modes

    private var artworkStage: some View {
        GeometryReader { bounds in
            let side = max(0, min(340, bounds.size.width, bounds.size.height))
            TrackArtworkView(track: player.currentTrack, cornerRadius: 20)
                .frame(width: side, height: side)
                .scaleEffect(reduceMotion || player.isPlaying ? 1 : 0.88)
                .shadow(color: .black.opacity(0.36), radius: player.isPlaying ? 25 : 14, y: 12)
                .animation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.8), value: player.isPlaying)
                .position(x: bounds.size.width / 2, y: bounds.size.height / 2)
        }
    }

    private var lyricsStage: some View {
        // Apple Music style: lyrics are constrained to the screen width
        // (the outer VStack already pads 24pt), long lines wrap, the
        // current line is pure white and the rest are dimmed and lightly
        // blurred. No scaleEffect, which clipped line starts off screen.
        GeometryReader { bounds in
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    if player.parsedLyrics.isEmpty {
                        Text("暂无歌词")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(width: bounds.size.width, height: bounds.size.height)
                    } else {
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 24) {
                                ForEach(player.parsedLyrics) { line in
                                    let isActive = line.id == player.activeLyricIndex
                                    Text(line.text)
                                        .font(.system(size: isActive ? 30 : 28, weight: .bold))
                                        .lineSpacing(6)
                                        .foregroundStyle(isActive ? .white : .white.opacity(0.38))
                                        .blur(radius: isActive || reduceMotion ? 0 : 0.7)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                        .id(line.id)
                                        .onTapGesture {
                                            followLyrics = true
                                            player.seek(to: line.time)
                                        }
                                        .accessibilityAddTraits(isActive ? .isSelected : [])
                                }
                            }
                            .frame(width: bounds.size.width, alignment: .leading)
                            .padding(.vertical, 40)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.25),
                                       value: player.activeLyricIndex)
                        }
                        .frame(width: bounds.size.width, height: bounds.size.height)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12).onChanged { _ in
                                followLyrics = false
                            }
                        )
                    }
                    if !followLyrics && !player.parsedLyrics.isEmpty {
                        Button("回到当前歌词") {
                            followLyrics = true
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                                proxy.scrollTo(player.activeLyricIndex, anchor: .center)
                            }
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .padding(8)
                    }
                }
                .onChange(of: player.activeLyricIndex) { _, newIdx in
                    guard followLyrics else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                        proxy.scrollTo(newIdx, anchor: .center)
                    }
                }
                .onChange(of: player.currentTrack.id) { _, _ in
                    followLyrics = true
                }
            }
        }
    }

    private var queueStage: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text("待播清单 (\(player.tracks.count) 首)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))

                ForEach(Array(player.tracks.enumerated()), id: \.element.id) { idx, track in
                    let isCur = idx == player.currentIndex
                    Button {
                        player.playTrack(at: idx)
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkView(track: track, cornerRadius: 9)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("\(track.artist) · \(track.mediaLabel)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isCur {
                                Image(systemName: "waveform")
                                    .foregroundStyle(Color.cyan)
                            }
                        }
                        .padding(10)
                        .background(isCur ? .white.opacity(0.20) : .white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func modeButton(title: String, icon: String, mode: SubMode) -> some View {
        let active = subMode == mode
        return Button {
            withAnimation(.snappy) {
                subMode = active ? .artwork : mode
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? Color.cyan : .white.opacity(0.88))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .glassEffect(active ? .regular.tint(.white.opacity(0.22)).interactive() : .regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        guard sec.isFinite, sec >= 0, sec < Double(Int.max) else { return "—:—" }
        let total = Int(sec)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}


private struct AudioRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .systemCyan
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
