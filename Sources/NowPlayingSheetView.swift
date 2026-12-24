import SwiftUI
import AVKit

/// Apple Music style Now Playing: artwork/lyrics/queue stage on top,
/// then title/artist, thin scrub bar with time labels, large plain
/// transport icons, volume, and a plain icon row at the bottom.
/// Header, timeline and controls live in fixed-height rows; the stage
/// only takes the leftover space, so nothing is ever squeezed off
/// screen or stretched edge to edge.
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
            // Blurred artwork backdrop, like Apple Music.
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .ignoresSafeArea()

            VStack(spacing: verticalSize == .compact ? 6 : 16) {
                Button {
                    dismiss()
                } label: {
                    Capsule()
                        .fill(.white.opacity(0.42))
                        .frame(width: 40, height: 5)
                        .frame(width: 80, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭播放器")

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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(0)

                trackHeader
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                if let error = player.playbackError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                timeline
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                transportControls
                    .fixedSize(horizontal: false, vertical: true)
                if verticalSize != .compact { volumeControls }
                modeSelector
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: player.currentTrack.id) { _, _ in
                isScrubbing = false
                scrubValue = 0
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Header

    private var trackHeader: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack.title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(player.currentTrack.artist)
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            Button {
                player.toggleFavorite()
            } label: {
                let isFav = player.favorites.contains(player.currentTrack.id)
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isFav ? Color(red: 1.0, green: 0.22, blue: 0.37) : .white.opacity(0.9))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.favorites.contains(player.currentTrack.id) ? "取消收藏" : "收藏歌曲")
        }
    }

    // MARK: - Timeline & volume (custom thin bars, never full-bleed)

    private var displayedTime: Double {
        isScrubbing ? scrubValue : player.currentTime
    }

    private var timeline: some View {
        VStack(spacing: 2) {
            AppleScrubBar(
                fraction: player.duration > 0 ? min(1, max(0, displayedTime / player.duration)) : 0,
                enabled: player.duration > 0
            ) { fraction, ended in
                guard player.duration > 0 else { return }
                if ended {
                    if isScrubbing { player.seek(to: fraction * player.duration) }
                    isScrubbing = false
                } else {
                    isScrubbing = true
                    scrubValue = fraction * player.duration
                }
            }
            .accessibilityHidden(true)

            HStack {
                Text(formatTime(displayedTime))
                Spacer()
                Text("-\(formatTime(max(0, player.duration - displayedTime)))")
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.65))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(formatTime(displayedTime))，共 \(formatTime(player.duration))")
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
    }

    private var volumeControls: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.65))
            AppleScrubBar(fraction: Double(player.volume), enabled: true) { fraction, _ in
                player.setVolume(Float(fraction))
            }
            .accessibilityHidden(true)
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.65))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("音量")
        .accessibilityValue("\(Int(player.volume * 100))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                player.setVolume(player.volume + 0.1)
            case .decrement:
                player.setVolume(player.volume - 0.1)
            @unknown default:
                break
            }
        }
    }

    // MARK: - Transport (plain large icons, no glass discs)

    private var transportControls: some View {
        HStack(spacing: 44) {
            Button {
                player.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上一首")

            Button {
                player.togglePlayPause()
            } label: {
                Group {
                    if player.isLoading {
                        ProgressView().tint(.white).controlSize(.large)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 46, weight: .bold))
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 80, height: 72)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isLoading ? "取消加载" : (player.isPlaying ? "暂停" : "播放"))

            Button {
                player.nextTrack()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("下一首")
        }
    }

    // MARK: - Bottom icon row (lyrics / AirPlay / queue)

    private var modeSelector: some View {
        HStack(spacing: 52) {
            modeButton(icon: "quote.bubble", label: "歌词", mode: .lyrics)
            AudioRouteButton()
                .frame(width: 44, height: 44)
            modeButton(icon: "list.bullet", label: "队列", mode: .queue)
        }
        .padding(.top, 2)
    }

    private func modeButton(icon: String, label: String, mode: SubMode) -> some View {
        let active = subMode == mode
        return Button {
            withAnimation(.snappy) {
                subMode = active ? .artwork : mode
            }
        } label: {
            Image(systemName: active ? icon + ".fill" : icon)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white.opacity(active ? 1 : 0.75))
                .frame(width: 52, height: 40)
                .background(active ? Color.white.opacity(0.22) : Color.clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: - Stages

    private var artworkStage: some View {
        GeometryReader { bounds in
            // Side is bounded by both the padded width (screen - 56) and
            // the leftover height, so the cover never pushes the fixed
            // rows below off screen.
            let side = max(0, min(bounds.size.width, bounds.size.height))
            TrackArtworkView(track: player.currentTrack, cornerRadius: 12)
                .frame(width: side, height: side)
                .scaleEffect(reduceMotion || player.isPlaying ? 1 : 0.92)
                .shadow(color: .black.opacity(0.36), radius: player.isPlaying ? 25 : 14, y: 12)
                .animation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.8), value: player.isPlaying)
                .position(x: bounds.size.width / 2, y: bounds.size.height / 2)
        }
    }

    private var lyricsStage: some View {
        // Apple Music style lyrics. Width rules that keep every line
        // fully on screen at any device width:
        // - No GeometryReader/containerRelativeFrame fixed width: the
        //   stack simply takes maxWidth .infinity inside the parent's
        //   28pt horizontal padding, so lines wrap within the padded
        //   width and can never touch either screen edge.
        // - Every line is leading-aligned, wraps freely
        //   (fixedSize vertical only) and may grow to any height.
        // - Active/inactive lines share ONE font size; only weight,
        //   opacity and blur change, so highlighting never re-wraps a
        //   line or makes the scroll position jump.
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                if player.parsedLyrics.isEmpty {
                    Text("暂无歌词")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 22) {
                            ForEach(player.parsedLyrics) { line in
                                let isActive = line.id == player.activeLyricIndex
                                Text(line.text)
                                    .font(.system(size: 28, weight: .bold))
                                    .lineSpacing(5)
                                    .multilineTextAlignment(.leading)
                                    .foregroundStyle(isActive ? .white : .white.opacity(0.38))
                                    .blur(radius: isActive || reduceMotion ? 0 : 0.6)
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
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 72)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.25),
                                   value: player.activeLyricIndex)
                    }
                    .scrollContentBackground(.hidden)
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
            .onAppear {
                // Opening lyrics mid-song lands on the current line,
                // not back at the top.
                if followLyrics {
                    proxy.scrollTo(player.activeLyricIndex, anchor: .center)
                }
            }
        }
    }

    private var queueStage: some View {
        VStack(spacing: 14) {
            // Apple Music puts shuffle/repeat at the top of the queue.
            HStack(spacing: 12) {
                queueToggle(icon: "shuffle", label: "随机播放", active: player.isShuffle) {
                    player.toggleShuffle()
                }
                queueToggle(icon: player.repeatMode.systemImage,
                            label: player.repeatMode.title,
                            active: player.repeatMode != .off) {
                    player.cycleRepeat()
                }
            }
            .fixedSize(horizontal: false, vertical: true)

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
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
        }
    }

    private func queueToggle(icon: String, label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(active ? Color.black.opacity(0.85) : .white.opacity(0.9))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(active ? Color.white : Color.white.opacity(0.16), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(active ? "已开启" : "已关闭")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        guard sec.isFinite, sec >= 0, sec < Double(Int.max) else { return "—:—" }
        let total = Int(sec)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Apple Music style thin scrub bar: 6pt capsule track (white played,
/// white 30% remaining) that thickens while dragging. Replaces the
/// system Slider, which rendered as an edge-to-edge white line here.
private struct AppleScrubBar: View {
    let fraction: Double
    var enabled: Bool = true
    /// (fraction, ended) — ended=true on release, for seek-on-release.
    let onChange: (Double, Bool) -> Void
    @State private var dragging = false
    @State private var dragFraction: Double = 0

    var body: some View {
        GeometryReader { bounds in
            let width = max(1, bounds.size.width)
            let shown = min(1, max(0, dragging ? dragFraction : fraction))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.30))
                Capsule()
                    .fill(Color.white.opacity(enabled ? 1 : 0.5))
                    .frame(width: width * shown)
            }
            .frame(height: dragging ? 10 : 6)
            .frame(width: width, height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled else { return }
                        dragging = true
                        dragFraction = min(1, max(0, value.location.x / width))
                        onChange(dragFraction, false)
                    }
                    .onEnded { value in
                        guard enabled else { return }
                        let final = min(1, max(0, value.location.x / width))
                        dragging = false
                        onChange(final, true)
                    }
            )
            .animation(.easeOut(duration: 0.15), value: dragging)
        }
        .frame(height: 28)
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
