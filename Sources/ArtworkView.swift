import SwiftUI
import UIKit

/// Renders local artwork, remote artwork (AsyncImage), or crisp 1:1 Apple Music native vector station graphics.
struct TrackArtworkView: View {
    let track: Track
    var cornerRadius: CGFloat = 12
    @State private var localImage: UIImage?

    private static let localCache = NSCache<NSString, UIImage>()

    var body: some View {
        Group {
            if let localPath = PlaybackRules.importedPath(track.localArtworkPath) {
                if let localImage {
                    Image(uiImage: localImage)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .scaledToFill()
                } else {
                    BuiltInArtworkGraphic(kind: track.builtInArtwork)
                        .task(id: localPath) {
                            await loadLocalArtwork(path: localPath)
                        }
                }
            } else if let url = remoteArtworkURL {
                AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .interpolation(.high)
                            .antialiased(true)
                            .scaledToFill()
                    case .failure:
                        ZStack {
                            BuiltInArtworkGraphic(kind: track.builtInArtwork)
                            Image(systemName: "photo.badge.exclamationmark")
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    default:
                        ZStack {
                            BuiltInArtworkGraphic(kind: track.builtInArtwork)
                            ProgressView()
                        }
                    }
                }
            } else {
                BuiltInArtworkGraphic(kind: track.builtInArtwork)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var remoteArtworkURL: URL? {
        guard var urlString = track.artworkURL else { return nil }
        if urlString.hasPrefix("http://") {
            urlString = "https://" + urlString.dropFirst(7)
        }
        return PlaybackRules.remoteURL(urlString)
    }

    private func loadLocalArtwork(path: String) async {
        if let cached = Self.localCache.object(forKey: path as NSString) {
            localImage = cached
            return
        }
        // Decode + downsample off the main thread; never decode a full-size
        // cover synchronously inside body.
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let full = UIImage(contentsOfFile: path) else { return nil }
            return full.preparingThumbnail(of: CGSize(width: 600, height: 600)) ?? full
        }.value
        guard !Task.isCancelled, let image else { return }
        Self.localCache.setObject(image, forKey: path as NSString,
                                  cost: Int(image.size.width * image.size.height * 4))
        localImage = image
    }
}

struct BuiltInArtworkGraphic: View {
    let kind: BuiltInArtwork

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                switch kind {
                case .hits:
                    Color(red: 0.96, green: 0.97, blue: 0.99)
                    VStack(spacing: -s * 0.06) {
                        Text("HITS").foregroundStyle(Color(red: 0.11, green: 0.34, blue: 0.91))
                        Text("HITS").foregroundStyle(Color(red: 0.18, green: 0.57, blue: 0.96))
                        Text("HITS").foregroundStyle(Color(red: 0.36, green: 0.80, blue: 0.97))
                    }
                    .font(.system(size: s * 0.27, weight: .black, design: .default))
                    .italic()
                    .offset(y: -s * 0.05)

                case .one:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    Text("1")
                        .font(.system(size: s * 0.66, weight: .black, design: .default))
                        .foregroundStyle(Color(red: 0.92, green: 0.16, blue: 0.22))
                        .offset(y: -s * 0.05)

                case .holiday:
                    LinearGradient(
                        colors: [Color(red: 0.31, green: 0.66, blue: 0.25), Color(red: 0.20, green: 0.50, blue: 0.16)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    VStack(spacing: -s * 0.04) {
                        Text("HOLIDAY").font(.system(size: s * 0.15, weight: .black)).italic()
                        Text("HITS").font(.system(size: s * 0.24, weight: .black)).italic()
                    }
                    .foregroundStyle(.white)

                case .country:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    Image(systemName: "star.fill")
                        .font(.system(size: s * 0.58))
                        .foregroundStyle(Color(red: 0.96, green: 0.73, blue: 0.25))
                    Text("COUNTRY")
                        .font(.system(size: s * 0.16, weight: .black))
                        .foregroundStyle(Color(red: 0.08, green: 0.29, blue: 0.84))
                        .scaleEffect(y: 1.25)

                case .musica:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    VStack(spacing: -s * 0.04) {
                        Text("MÚSICA")
                        Text("UNO")
                    }
                    .font(.system(size: s * 0.20, weight: .black))
                    .italic()
                    .foregroundStyle(Color(red: 0.84, green: 0.23, blue: 0.55))

                case .club:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    ZStack {
                        Text("club")
                            .font(.system(size: s * 0.32, weight: .black))
                            .italic()
                            .foregroundStyle(.black)
                            .scaleEffect(1.06)
                        Text("club")
                            .font(.system(size: s * 0.32, weight: .black))
                            .italic()
                            .foregroundStyle(.white)
                    }

                case .chill:
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                    Text("Chill")
                        .font(.system(size: s * 0.31, weight: .black, design: .rounded))
                        .foregroundStyle(Color(red: 0.30, green: 0.58, blue: 0.97))

                case .neteaseRed:
                    LinearGradient(
                        colors: [Color(red: 0.98, green: 0.22, blue: 0.27), Color(red: 0.58, green: 0.03, blue: 0.09)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .stroke(.white.opacity(0.32), lineWidth: max(1.5, s * 0.015))
                        .frame(width: s * 0.62, height: s * 0.62)
                    Text("云")
                        .font(.system(size: s * 0.28, weight: .bold))
                        .foregroundStyle(.white)

                case .neteaseNight:
                    LinearGradient(
                        colors: [Color(red: 0.25, green: 0.12, blue: 0.40), Color(red: 0.05, green: 0.10, blue: 0.24)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .fill(Color.pink.opacity(0.45))
                        .frame(width: s * 0.45, height: s * 0.45)
                        .offset(x: s * 0.18, y: -s * 0.16)
                        .blur(radius: s * 0.08)
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: s * 0.30))
                        .foregroundStyle(.white.opacity(0.92))

                case .qqGreen:
                    LinearGradient(
                        colors: [Color(red: 0.20, green: 0.80, blue: 0.52), Color(red: 0.06, green: 0.44, blue: 0.28)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .stroke(.white.opacity(0.30), lineWidth: max(1.5, s * 0.015))
                        .frame(width: s * 0.62, height: s * 0.62)
                    Text("QQ")
                        .font(.system(size: s * 0.27, weight: .black, design: .rounded))
                        .foregroundStyle(.white)

                case .bodianBlue:
                    LinearGradient(
                        colors: [Color(red: 0.18, green: 0.64, blue: 1.0), Color(red: 0.10, green: 0.25, blue: 0.68)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Circle()
                        .fill(.white.opacity(0.2))
                        .frame(width: s * 0.54, height: s * 0.54)
                    Circle()
                        .fill(.white.opacity(0.94))
                        .frame(width: s * 0.24, height: s * 0.24)

                case .bodianGold:
                    LinearGradient(
                        colors: [Color(red: 0.96, green: 0.72, blue: 0.23), Color(red: 0.71, green: 0.36, blue: 0.10)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "guitars.fill")
                        .font(.system(size: s * 0.34))
                        .foregroundStyle(.white.opacity(0.92))

                case .violetDream:
                    LinearGradient(
                        colors: [Color(red: 0.60, green: 0.48, blue: 0.95), Color(red: 0.28, green: 0.16, blue: 0.60)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: s * 0.38))
                        .foregroundStyle(.white.opacity(0.92))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Hero Card 1 visual matching photo-5.jpg: Deep Crimson 3D Glass Acoustic Snow-Globe.
struct CrimsonGlobeVisual: View {
    var body: some View {
        ZStack {
            // Pedestal stand
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.44, green: 0.22, blue: 0.27), Color(red: 0.16, green: 0.04, blue: 0.07)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(width: 158, height: 34)
                .offset(y: 96)
                .shadow(color: .black.opacity(0.55), radius: 14, y: 8)

            // Interior Acoustic Towers inside Glass Globe
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(red: 0.72, green: 0.05, blue: 0.13), Color(red: 0.20, green: 0.01, blue: 0.03)],
                            center: .center, startRadius: 10, endRadius: 105
                        )
                    )

                // Left speaker tower
                VStack(spacing: 8) {
                    Circle().stroke(Color(red: 1.0, green: 0.50, blue: 0.55), lineWidth: 2).frame(width: 18, height: 18)
                    Circle().stroke(Color(red: 1.0, green: 0.50, blue: 0.55), lineWidth: 2).frame(width: 22, height: 22)
                }
                .padding(.top, 14)
                .frame(width: 34, height: 126, alignment: .top)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(LinearGradient(colors: [Color(red: 1.0, green: 0.32, blue: 0.38), Color(red: 0.45, green: 0.01, blue: 0.07)], startPoint: .top, endPoint: .bottom))
                )
                .offset(x: -44, y: 12)

                // Center spire
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(colors: [Color(red: 1.0, green: 0.42, blue: 0.46), Color(red: 0.62, green: 0.02, blue: 0.10)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 32, height: 148)
                    .offset(y: -2)

                // Right speaker tower
                VStack(spacing: 9) {
                    Circle().stroke(Color(red: 1.0, green: 0.54, blue: 0.58), lineWidth: 2.2).frame(width: 20, height: 20)
                    Circle().stroke(Color(red: 1.0, green: 0.54, blue: 0.58), lineWidth: 2.2).frame(width: 24, height: 24)
                }
                .padding(.top, 16)
                .frame(width: 38, height: 134, alignment: .top)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(LinearGradient(colors: [Color(red: 1.0, green: 0.35, blue: 0.40), Color(red: 0.46, green: 0.01, blue: 0.07)], startPoint: .top, endPoint: .bottom))
                )
                .offset(x: 46, y: 8)

                // Crimson velvet snow floor
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [Color(red: 0.90, green: 0.11, blue: 0.20), Color(red: 0.42, green: 0.02, blue: 0.06)],
                            center: .top, startRadius: 5, endRadius: 90
                        )
                    )
                    .frame(width: 196, height: 64)
                    .offset(y: 78)

                // Translucent Apple-style music wordmark
                HStack(spacing: 4) {
                    Image(systemName: "music.note")
                        .font(.system(size: 30, weight: .bold))
                    Text("music")
                        .font(.system(size: 36, weight: .bold, design: .default))
                        .tracking(-1.4)
                }
                .foregroundStyle(.white.opacity(0.92))
                .shadow(color: .black.opacity(0.32), radius: 8, y: 3)
            }
            .frame(width: 206, height: 206)
            .clipShape(Circle())

            // Outer Glass Sphere specular reflection
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.75), Color(red: 1.0, green: 0.5, blue: 0.55).opacity(0.28), .white.opacity(0.45)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
                .frame(width: 206, height: 206)

            Canvas { context, size in
                for i in 0..<92 {
                    let x = CGFloat((i * 71) % 197) + 4
                    let y = CGFloat((i * i * 19) % 191) + 7
                    let r = CGFloat(i % 4 + 1) / 2
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)),
                                 with: .color(.white.opacity(0.24 + Double(i % 4) * 0.12)))
                }
            }
            .frame(width: 204, height: 204)
            .clipShape(Circle())
            .allowsHitTesting(false)

            // Specular highlight arc top-left
            Circle()
                .trim(from: 0.56, to: 0.78)
                .stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                .frame(width: 184, height: 184)
        }
        .frame(height: 236)
    }
}

/// Hero Card 2 visual matching photo-4.jpg & photo-5.jpg: Luminous Chromatic Glass Equalizer.
struct MidnightEqualizerVisual: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isPlaying: Bool
    private let baseHeights: [CGFloat] = [20, 34, 48, 74, 98, 84, 54, 78, 66, 44, 30, 20]
    private let hasDot: [Bool] = [false, false, false, true, true, true, true, true, true, false, false, false]

    var body: some View {
        VStack(spacing: 14) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(0..<baseHeights.count, id: \.self) { i in
                        let wave = isPlaying && !reduceMotion
                            ? (0.72 + 0.34 * abs(sin(t * 4.2 + Double(i) * 0.65)))
                            : 1.0
                        let h = max(16, baseHeights[i] * wave)
                        let isBright = hasDot[i]
                        VStack(spacing: 5) {
                            if isBright {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [.white, Color(red: 0.65, green: 0.85, blue: 1.0), Color(red: 0.17, green: 0.50, blue: 1.0)],
                                            center: .topLeading, startRadius: 1, endRadius: 8
                                        )
                                    )
                                    .frame(width: 10, height: 10)
                                    .shadow(color: Color.cyan.opacity(0.85), radius: 5, x: 1.5)
                                    .shadow(color: Color.pink.opacity(0.45), radius: 4, x: -1.5)
                            }
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: isBright
                                            ? [.white, Color(red: 0.82, green: 0.92, blue: 1.0), Color(red: 0.48, green: 0.72, blue: 1.0)]
                                            : [Color(red: 0.42, green: 0.68, blue: 1.0).opacity(0.62), Color(red: 0.14, green: 0.36, blue: 0.82).opacity(0.32)],
                                        startPoint: .top, endPoint: .bottom
                                    )
                                )
                                .frame(width: 11, height: h)
                                .shadow(color: Color.blue.opacity(isBright ? 0.8 : 0.45), radius: 8)
                                .shadow(color: Color.cyan.opacity(0.45), radius: 4, x: 2)
                                .shadow(color: Color.orange.opacity(0.28), radius: 4, x: -2)
                        }
                    }
                }
                .frame(height: 122, alignment: .bottom)
            }

            HStack(spacing: 4) {
                Image(systemName: "music.note")
                    .font(.system(size: 20, weight: .bold))
                Text("music")
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.6)
            }
            .foregroundStyle(.white)
            .shadow(color: Color.blue.opacity(0.85), radius: 10)
        }
        .padding(.vertical, 8)
    }
}
