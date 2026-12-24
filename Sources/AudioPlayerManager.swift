import Foundation
import SwiftUI
import UIKit
import AVFoundation
import MediaPlayer
import Observation

@Observable
@MainActor
final class AudioPlayerManager {
    var tracks: [Track] = SampleCatalog.defaultTracks
    var currentIndex: Int = 0
    var isPlaying: Bool = false
    var isBuffering: Bool = false
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var isLoading = false
    var playbackError: String?
    private var requestID = UUID()
    private var loadingTask: Task<Void, Never>?
    private var statusObserver: NSKeyValueObservation?
    private var failureObserver: NSObjectProtocol?
    private var resumeAfterInterruption = false
    var volume: Float = 0.85
    var isShuffle: Bool = false
    var repeatMode: RepeatMode = .all
    var favorites: Set<String> = []
    var recentIds: [String] = []
    var config: SourceConfig = SourceConfig()

    var parsedLyrics: [LyricLine] = []
    var activeLyricIndex: Int = 0

    var openPlayerAfterSources = false
    var showNowPlaying: Bool = false
    var showSourceCenter: Bool = false
    var sourceCenterInitialTab: String = "accounts"
    var toastMessage: String?
    private var neteaseSyncCount = 0
    private var qqSyncCount = 0
    var isSyncingOnline: Bool { neteaseSyncCount > 0 || qqSyncCount > 0 }
    var isSyncingNetease: Bool { neteaseSyncCount > 0 }
    var isSyncingQQ: Bool { qqSyncCount > 0 }

    private var hasBootstrappedOnline: Bool = false
    private var isBootstrappingOnline: Bool = false
    private var wantsPlayback: Bool = false
    private var shuffleHistory: [String] = []
    private var consecutiveFailures: Int = 0
    private var retriedTrackID: String?
    private var playbackIntent: Int = 0
    private var neteaseSyncGeneration: Int = 0
    private var qqSyncGeneration: Int = 0
    private var routeObserver: NSObjectProtocol?
    private var timeControlObserver: NSKeyValueObservation?
    private var artworkInFlight: Set<String> = []
    private var artworkFailed: Set<String> = []
    private var saveTask: Task<Void, Never>?
    private var lastPlaybackStateSave: Date = .distantPast
    private var restoredTime: TimeInterval = 0
    private var restoredTrackID: String?
    private var pendingSeekTime: TimeInterval = 0
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var toastTask: Task<Void, Never>?
    private var artworkImageCache = NSCache<NSString, UIImage>()
    private var lastPublishedDuration: TimeInterval = 0

    private let configKey = "liquidmusic_source_config_v1"
    private let favoritesKey = "liquidmusic_favorites_v1"
    private let recentKey = "liquidmusic_recent_v1"
    private let customTracksKey = "liquidmusic_custom_tracks_v1"
    private let playbackStateKey = "liquidmusic_playback_state_v1"

    var currentTrack: Track {
        if tracks.indices.contains(currentIndex) {
            return tracks[currentIndex]
        }
        return SampleCatalog.defaultTracks[0]
    }

    init() {
        artworkImageCache.countLimit = 35
        artworkImageCache.totalCostLimit = 48 * 1024 * 1024
        loadPersistedState()
        saveConfig() // Migration drops the old manually pasted session field.
        configureRemoteCommands()
        observeAudioInterruptions()
        observeRouteChanges()
        parsedLyrics = LRCParser.parse(currentTrack.lrcText)
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: configKey) {
            if let decoded = try? JSONDecoder().decode(SourceConfig.self, from: data) {
                config = decoded
            } else if ud.data(forKey: configKey + "_backup") == nil {
                ud.set(data, forKey: configKey + "_backup")
            }
        }
        if let favs = ud.stringArray(forKey: favoritesKey) {
            favorites = Set(favs)
        }
        if let rec = ud.stringArray(forKey: recentKey) {
            recentIds = rec
        }
        if let data = ud.data(forKey: customTracksKey) {
            let saved = (try? JSONDecoder().decode(LossyTrackArray.self, from: data))?.tracks ?? []
            if saved.isEmpty {
                // Never let an empty library overwrite data we could not read.
                if ud.data(forKey: customTracksKey + "_backup") == nil {
                    ud.set(data, forKey: customTracksKey + "_backup")
                }
            } else {
                let defaults = SampleCatalog.defaultTracks
                tracks = PlaybackRules.unique(saved + defaults, id: { $0.id })
                for index in tracks.indices {
                    // Signed stream URLs expire; anything we can re-resolve
                    // must not reuse a persisted direct link.
                    if tracks[index].neteaseId != nil || tracks[index].bodianId != nil
                        || tracks[index].aggregatorId != nil || tracks[index].source == .qq {
                        tracks[index].audioURL = nil
                    }
                }
            }
        }
        if let state = ud.dictionary(forKey: playbackStateKey) {
            if let savedVolume = state["volume"] as? Double {
                volume = Float(max(0, min(1, savedVolume)))
            }
            isShuffle = state["shuffle"] as? Bool ?? false
            if let raw = state["repeatMode"] as? String, let mode = RepeatMode(rawValue: raw) {
                repeatMode = mode
            }
            restoredTrackID = state["trackID"] as? String
            restoredTime = max(0, state["time"] as? Double ?? 0)
            if let restoredTrackID, let index = tracks.firstIndex(where: { $0.id == restoredTrackID }) {
                currentIndex = index
                currentTime = restoredTime
            }
        }
    }

    func savePlaybackState() {
        lastPlaybackStateSave = Date()
        UserDefaults.standard.set([
            "trackID": currentTrack.id,
            "time": currentTime,
            "volume": Double(volume),
            "shuffle": isShuffle,
            "repeatMode": repeatMode.rawValue
        ] as [String: Any], forKey: playbackStateKey)
    }

    func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: configKey)
        }
    }

    func saveLibraryState(immediate: Bool = false) {
        if immediate {
            saveTask?.cancel()
            saveTask = nil
            writeLibraryState()
            return
        }
        // Coalesce bursts (track changes, merges) into one encode/write.
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.writeLibraryState()
        }
    }

    private func writeLibraryState() {
        UserDefaults.standard.set(Array(favorites), forKey: favoritesKey)
        UserDefaults.standard.set(Array(recentIds.prefix(20)), forKey: recentKey)
        let defaultIds = Set(SampleCatalog.defaultTracks.map(\.id))
        let customOnly = tracks.filter { !defaultIds.contains($0.id) }
        if let data = try? JSONEncoder().encode(customOnly) {
            UserDefaults.standard.set(data, forKey: customTracksKey)
        }
        savePlaybackState()
    }

    func deleteTrack(id: String) {
        let defaultIds = Set(SampleCatalog.defaultTracks.map(\.id))
        guard !defaultIds.contains(id),
              let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        let removed = tracks[index]
        let wasCurrent = index == currentIndex
        tracks.remove(at: index)
        favorites.remove(id)
        recentIds.removeAll { $0 == id }
        shuffleHistory.removeAll { $0 == id }
        if let path = PlaybackRules.importedPath(removed.localAudioPath) {
            try? FileManager.default.removeItem(atPath: path)
        }
        if let path = PlaybackRules.importedPath(removed.localArtworkPath) {
            try? FileManager.default.removeItem(atPath: path)
        }
        if tracks.isEmpty {
            tracks = SampleCatalog.defaultTracks
        }
        if wasCurrent {
            cancelPending()
            cleanupPlayerObservers()
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            wantsPlayback = false
            isPlaying = false
            isBuffering = false
            currentTime = 0
            duration = 0
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            currentIndex = min(index, tracks.count - 1)
            parsedLyrics = LRCParser.parse(currentTrack.lrcText)
            activeLyricIndex = 0
        } else if index < currentIndex {
            currentIndex -= 1
        }
        saveLibraryState(immediate: true)
        showToast("已删除歌曲")
    }

    // MARK: - Audio Session, Dynamic Island Now Playing & Lock Screen Controls

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            // .longFormAudio tells iOS SpringBoard & Dynamic Island that this app is a primary music player
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            try session.setActive(true)
        } catch {
            // Fallback without explicit policy if needed
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        UIApplication.shared.beginReceivingRemoteControlEvents()
    }

    private func observeAudioInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.resumeAfterInterruption = self.isPlaying || self.isLoading || self.wantsPlayback
                    self.player?.pause()
                    self.isPlaying = false
                    self.isBuffering = false
                    self.savePlaybackState()
                    if self.player?.currentItem != nil { self.updateNowPlayingInfo() }
                case .ended:
                    let shouldResume = self.resumeAfterInterruption
                    self.resumeAfterInterruption = false
                    if shouldResume,
                       let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                       AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
                        if self.player?.currentItem != nil {
                            self.configureAudioSession()
                            self.player?.play()
                            self.updateNowPlayingInfo()
                        } else if self.isLoading {
                            // Loading was interrupted before an item existed;
                            // restart resolution for the same track.
                            self.playTrack(at: self.currentIndex)
                        }
                    }
                @unknown default:
                    break
                }
            }
        }
    }

    private func observeRouteChanges() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: reasonRaw) == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                guard let self, self.isPlaying || self.wantsPlayback else { return }
                // Headphones / Bluetooth disconnected: do not blast the speaker.
                self.wantsPlayback = false
                self.resumeAfterInterruption = false
                if self.isLoading { self.cancelPending() }
                self.player?.pause()
                self.isPlaying = false
                self.isBuffering = false
                self.savePlaybackState()
                if self.player?.currentItem != nil { self.updateNowPlayingInfo() }
            }
        }
    }

    private func configureRemoteCommands() {
        let cmd = MPRemoteCommandCenter.shared()
        cmd.playCommand.isEnabled = true
        cmd.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if let self, !self.isPlaying && !self.isLoading { self.togglePlayPause() }
            }
            return .success
        }
        cmd.pauseCommand.isEnabled = true
        cmd.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.pauseForWebsite()
            }
            return .success
        }
        cmd.togglePlayPauseCommand.isEnabled = true
        cmd.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        cmd.nextTrackCommand.isEnabled = true
        cmd.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        cmd.previousTrackCommand.isEnabled = true
        cmd.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
        cmd.changePlaybackPositionCommand.isEnabled = true
        cmd.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let pos = event as? MPChangePlaybackPositionCommandEvent {
                Task { @MainActor in self?.seek(to: pos.positionTime) }
                return .success
            }
            return .commandFailed
        }
    }

    /// Publishes complete metadata + rendered UIImage artwork + explicit playbackState
    /// so iOS Dynamic Island renders the real album cover, color-tinted animated waveform,
    /// and routes taps directly back to LiquidMusic.
    private func updateNowPlayingInfo(artworkOverride: UIImage? = nil) {
        let track = currentTrack
        let center = MPNowPlayingInfoCenter.default()

        let coverImage = artworkOverride ?? resolvedArtworkImage(for: track)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: (isPlaying && !isBuffering) ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false
        ]
        if duration.isFinite, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let coverImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: coverImage.size) { _ in coverImage }
        }
        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused

        // Fetch remote artwork asynchronously if available and not yet cached
        if artworkOverride == nil,
           let urlStr = track.artworkURL,
           artworkImageCache.object(forKey: urlStr as NSString) == nil,
           !artworkInFlight.contains(urlStr),
           !artworkFailed.contains(urlStr),
           let url = PlaybackRules.remoteURL(urlStr) {
            let trackId = track.id
            artworkInFlight.insert(urlStr)
            Task {
                defer { artworkInFlight.remove(urlStr) }
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let img = UIImage(data: data) {
                    artworkImageCache.setObject(img, forKey: urlStr as NSString, cost: Int(img.size.width * img.size.height * 4))
                    if currentTrack.id == trackId, player?.currentItem != nil {
                        updateNowPlayingInfo(artworkOverride: img)
                    }
                } else {
                    artworkFailed.insert(urlStr)
                }
            }
        }
    }

    private func resolvedArtworkImage(for track: Track) -> UIImage? {
        if let localPath = PlaybackRules.importedPath(track.localArtworkPath) {
            if let cached = artworkImageCache.object(forKey: localPath as NSString) {
                return cached
            }
            if let img = UIImage(contentsOfFile: localPath) {
                artworkImageCache.setObject(img, forKey: localPath as NSString,
                                            cost: Int(img.size.width * img.size.height * 4))
                return img
            }
        }
        if let urlStr = track.artworkURL, let cached = artworkImageCache.object(forKey: urlStr as NSString) {
            return cached
        }
        let cacheKey = "builtin_\(track.builtInArtwork.rawValue)"
        if let cached = artworkImageCache.object(forKey: cacheKey as NSString) {
            return cached
        }
        let rendered = renderBuiltInArtworkImage(for: track.builtInArtwork)
        artworkImageCache.setObject(rendered, forKey: cacheKey as NSString)
        return rendered
    }

    /// Renders a crisp 300x300 UIImage for Dynamic Island & Lock Screen Now Playing artwork.
    private func renderBuiltInArtworkImage(for kind: BuiltInArtwork) -> UIImage {
        let size = CGSize(width: 300, height: 300)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let cg = ctx.cgContext

            let (c1, c2, badgeText, fgColor): (UIColor, UIColor, String, UIColor) = {
                switch kind {
                case .hits:
                    return (UIColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 1),
                            UIColor(red: 0.85, green: 0.92, blue: 1.0, alpha: 1),
                            "HITS", UIColor(red: 0.11, green: 0.34, blue: 0.91, alpha: 1))
                case .one:
                    return (UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1),
                            UIColor(red: 0.92, green: 0.92, blue: 0.94, alpha: 1),
                            "1", UIColor(red: 0.92, green: 0.16, blue: 0.22, alpha: 1))
                case .holiday:
                    return (UIColor(red: 0.30, green: 0.65, blue: 0.25, alpha: 1),
                            UIColor(red: 0.18, green: 0.46, blue: 0.15, alpha: 1),
                            "HITS", .white)
                case .country:
                    return (UIColor(red: 0.96, green: 0.73, blue: 0.25, alpha: 1),
                            UIColor(red: 0.82, green: 0.54, blue: 0.12, alpha: 1),
                            "★", UIColor(red: 0.08, green: 0.29, blue: 0.84, alpha: 1))
                case .musica:
                    return (UIColor(red: 0.86, green: 0.24, blue: 0.56, alpha: 1),
                            UIColor(red: 0.55, green: 0.10, blue: 0.36, alpha: 1),
                            "UNO", .white)
                case .club:
                    return (UIColor(red: 0.16, green: 0.17, blue: 0.22, alpha: 1),
                            UIColor(red: 0.06, green: 0.06, blue: 0.09, alpha: 1),
                            "club", .white)
                case .chill:
                    return (UIColor(red: 0.30, green: 0.58, blue: 0.97, alpha: 1),
                            UIColor(red: 0.16, green: 0.36, blue: 0.78, alpha: 1),
                            "Chill", .white)
                case .neteaseRed:
                    return (UIColor(red: 0.95, green: 0.20, blue: 0.25, alpha: 1),
                            UIColor(red: 0.58, green: 0.04, blue: 0.09, alpha: 1),
                            "云", .white)
                case .neteaseNight:
                    return (UIColor(red: 0.26, green: 0.12, blue: 0.42, alpha: 1),
                            UIColor(red: 0.06, green: 0.10, blue: 0.25, alpha: 1),
                            "FM", .white)
                case .qqGreen:
                    return (UIColor(red: 0.19, green: 0.76, blue: 0.49, alpha: 1),
                            UIColor(red: 0.06, green: 0.42, blue: 0.27, alpha: 1),
                            "QQ", .white)
                case .bodianBlue:
                    return (UIColor(red: 0.18, green: 0.64, blue: 1.0, alpha: 1),
                            UIColor(red: 0.10, green: 0.25, blue: 0.68, alpha: 1),
                            "波点", .white)
                case .bodianGold:
                    return (UIColor(red: 0.96, green: 0.72, blue: 0.23, alpha: 1),
                            UIColor(red: 0.71, green: 0.36, blue: 0.10, alpha: 1),
                            "民谣", .white)
                case .violetDream:
                    return (UIColor(red: 0.60, green: 0.48, blue: 0.95, alpha: 1),
                            UIColor(red: 0.28, green: 0.16, blue: 0.60, alpha: 1),
                            "♫", .white)
                }
            }()

            let colors = [c1.cgColor, c2.cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }

            let fontSize: CGFloat = badgeText.count == 1 ? 148 : (badgeText.count <= 2 ? 96 : 74)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .black),
                .foregroundColor: fgColor
            ]
            let str = NSAttributedString(string: badgeText, attributes: attrs)
            let textSize = str.size()
            str.draw(at: CGPoint(x: (rect.width - textSize.width) / 2, y: (rect.height - textSize.height) / 2))
        }
    }

    // MARK: - Playback Actions

    private func cancelPending() {
        requestID = UUID()
        loadingTask?.cancel()
        loadingTask = nil
        isLoading = false
    }

    func pauseForWebsite() {
        playbackIntent += 1
        resumeAfterInterruption = false
        wantsPlayback = false
        if isLoading { cancelPending() }
        player?.pause()
        isPlaying = false
        isBuffering = false
        savePlaybackState()
        if player?.currentItem != nil { updateNowPlayingInfo() }
    }

    func playTrack(at index: Int) {
        guard tracks.indices.contains(index) else { return }
        playbackIntent += 1
        wantsPlayback = true
        cancelPending()
        cleanupPlayerObservers()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        currentIndex = index
        let track = tracks[index]
        if restoredTrackID != track.id {
            restoredTrackID = nil
            restoredTime = 0
        }
        let ticket = requestID
        isPlaying = false
        isBuffering = false
        isLoading = true
        resumeAfterInterruption = false
        playbackError = nil
        parsedLyrics = LRCParser.parse(track.lrcText)
        activeLyricIndex = 0
        currentTime = 0
        duration = 0
        lastPublishedDuration = 0
        loadingTask = Task { [weak self] in
            await self?.loadAndStartPlayback(for: track, ticket: ticket)
        }
    }

    func playTrack(id: String) {
        if let idx = tracks.firstIndex(where: { $0.id == id }) {
            playTrack(at: idx)
        }
    }

    func playStation(_ key: String) {
        let map: [String: String] = [
            "hits": "st-hits",
            "one": "st-one",
            "holiday": "st-holiday",
            "chill": "st-chill",
            "club": "st-club",
            "country": "st-country",
            "musica": "st-musica",
            "netease-fm": "ne-2",
            "bodian-fm": "bd-1"
        ]
        let targetId = map[key] ?? "st-hits"
        playTrack(id: targetId)

    }

    func addAndPlay(_ track: Track) {
        if let existing = tracks.firstIndex(where: { $0.id == track.id }) {
            let current = tracks[existing]
            let sameAudio = current.localAudioPath == track.localAudioPath
                && current.audioURL == track.audioURL
                && current.neteaseId == track.neteaseId
                && current.aggregatorId == track.aggregatorId
            tracks[existing] = track
            saveLibraryState()
            if existing == currentIndex, sameAudio, player?.currentItem != nil {
                replayCurrent()
                return
            }
            playTrack(at: existing)
        } else {
            tracks.insert(track, at: 0)
            saveLibraryState()
            playTrack(at: 0)
        }
    }

    func mergeTracks(_ newTracks: [Track], toast: String? = nil) {
        guard !newTracks.isEmpty else { return }
        let active = currentTrack
        tracks = PlaybackRules.unique(newTracks + tracks, id: { $0.id })
        if let same = tracks.firstIndex(where: { $0.id == active.id }) {
            currentIndex = same
            if player?.currentItem != nil || isLoading { tracks[same] = active }
        }
        saveLibraryState()
        if let toast { showToast(toast) }
    }

    private func failPlayback(_ message: String) {
        let track = currentTrack
        let canResolve = track.neteaseId != nil || track.bodianId != nil
            || track.aggregatorId != nil || track.source == .qq
        // Expired signed URL: drop it and re-resolve once before giving up.
        if canResolve, retriedTrackID != track.id, tracks.indices.contains(currentIndex) {
            retriedTrackID = track.id
            tracks[currentIndex].audioURL = nil
            playTrack(at: currentIndex)
            return
        }
        consecutiveFailures += 1
        if repeatMode != .off, tracks.count > 1,
           consecutiveFailures < min(3, tracks.count) {
            showToast("播放失败，自动跳到下一首")
            nextTrack()
            return
        }
        cancelPending()
        cleanupPlayerObservers()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        resumeAfterInterruption = false
        wantsPlayback = false
        isPlaying = false
        isBuffering = false
        playbackError = message
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        showToast(message)
    }

    private func replayCurrent() {
        guard player?.currentItem != nil else {
            playTrack(at: currentIndex)
            return
        }
        playbackIntent += 1
        wantsPlayback = true
        _ = seek(to: 0)
        configureAudioSession()
        player?.play()
        updateNowPlayingInfo()
    }

    func bootstrapOnlineCatalogIfNeeded() async {
        guard !hasBootstrappedOnline, !isBootstrappingOnline else { return }
        isBootstrappingOnline = true
        defer { isBootstrappingOnline = false }
        var succeeded = false
        let hasLiveNE = tracks.contains { $0.source == .netease && !$0.isDemo }
        if hasLiveNE {
            succeeded = true
        } else {
            succeeded = await loadNeteaseHotChart(autoplay: false, silent: true) || succeeded
        }
        let hasLiveQQ = tracks.contains { $0.source == .qq }
        if hasLiveQQ {
            succeeded = true
        } else {
            succeeded = await loadQQHotTracks(autoplay: false, silent: true) || succeeded
        }
        // Only latch success; a failed bootstrap can be retried next launch
        // or when the home screen asks again.
        hasBootstrappedOnline = succeeded
    }

    @discardableResult
    func loadNeteaseHotChart(autoplay: Bool, silent: Bool = false) async -> Bool {
        neteaseSyncGeneration += 1
        let generation = neteaseSyncGeneration
        let intent = playbackIntent
        neteaseSyncCount += 1
        defer { neteaseSyncCount -= 1 }
        do {
            let list = try await MusicSourceService.shared.importNeteasePlaylist(input: "3778678", config: config)
            guard !list.isEmpty else { return false }
            mergeTracks(list, toast: silent ? nil : "已同步网易云热歌榜 \(list.count) 首")
            if autoplay, generation == neteaseSyncGeneration, intent == playbackIntent,
               let first = list.first, let index = tracks.firstIndex(where: { $0.id == first.id }) {
                playTrack(at: index)
            }
            return true
        } catch {
            if !silent, !(error is CancellationError) {
                showToast("网易云榜单加载失败：\(error.localizedDescription)")
            }
            return false
        }
    }

    @discardableResult
    func loadQQHotTracks(autoplay: Bool, silent: Bool = false) async -> Bool {
        qqSyncGeneration += 1
        let generation = qqSyncGeneration
        let intent = playbackIntent
        qqSyncCount += 1
        defer { qqSyncCount -= 1 }
        do {
            let list = try await MusicSourceService.shared.fetchQQHotChart(config: config)
            guard !list.isEmpty else { return false }
            mergeTracks(list, toast: silent ? nil : "已加载 QQ 音乐热门 \(list.count) 首")
            if autoplay, generation == qqSyncGeneration, intent == playbackIntent,
               let first = list.first, let index = tracks.firstIndex(where: { $0.id == first.id }) {
                playTrack(at: index)
            }
            return true
        } catch {
            if !silent, !(error is CancellationError) {
                showToast("QQ 音乐加载失败：\(error.localizedDescription)")
            }
            return false
        }
    }

    private func loadAndStartPlayback(for track: Track, ticket: UUID) async {
        guard !Task.isCancelled, ticket == requestID else { return }
        var url: URL?
        var lyrics: String?
        var resolvedArt: String?
        if track.localAudioPath != nil {
            if let path = PlaybackRules.importedPath(track.localAudioPath),
               FileManager.default.fileExists(atPath: path) { url = URL(fileURLWithPath: path) }
        } else if track.source == .qq {
            let result = await MusicSourceService.shared.resolveQQPlayback(track: track, config: config)
            url = PlaybackRules.remoteURL(result.url)
            lyrics = result.lrc
            resolvedArt = result.art
        } else if let neID = track.neteaseId {
            // Always re-resolve by id: a stored audioURL is a signed
            // link that expires, and preferring it was a top cause of
            // "播放源有问题" on replay.
            let result = await MusicSourceService.shared.resolveNeteasePlayback(songId: neID, title: track.title, artist: track.artist, config: config)
            url = PlaybackRules.remoteURL(result.url) ?? PlaybackRules.remoteURL(track.audioURL)
            lyrics = result.lrc
        } else if let raw = PlaybackRules.remoteURL(track.audioURL) {
            // Lyrics are fetched after playback starts; they must not delay it.
            url = raw
        } else if let bdID = track.bodianId ?? track.aggregatorId {
            let result = await MusicSourceService.shared.resolveBodianPlayback(bodianId: bdID, source: track.aggregatorSource ?? "netease", config: config)
            url = PlaybackRules.remoteURL(result.url)
            lyrics = result.lrc
        } else if track.synthProfile != nil && track.isDemo {
            url = await StudioAudioSynthesizer.shared.urlForTrack(track)
        }
        guard !Task.isCancelled, ticket == requestID, currentTrack.id == track.id else { return }
        if let lyrics, !lyrics.isEmpty {
            tracks[currentIndex].lrcText = lyrics
            parsedLyrics = LRCParser.parse(lyrics)
        }
        if let resolvedArt, tracks[currentIndex].artworkURL == nil {
            tracks[currentIndex].artworkURL = resolvedArt
        }
        guard let finalURL = url else {
            failPlayback(track.localAudioPath == nil ? "暂无可播放的音频，请重试或打开首页官方网页扫码收听。" : "找不到本地文件，请重新导入。")
            return
        }

        cleanupPlayerObservers()
        let item = AVPlayerItem(url: finalURL)
        if player == nil {
            let p = AVPlayer(playerItem: item)
            p.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
            p.allowsExternalPlayback = true
            player = p
        } else {
            player?.replaceCurrentItem(with: item)
            player?.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        }
        recentIds = [track.id] + recentIds.filter { $0 != track.id }
        recentIds = Array(recentIds.prefix(20))
        saveLibraryState()
        isLoading = false
        player?.volume = volume
        configureAudioSession()
        attachObservers(for: item)
        if restoredTrackID == track.id, restoredTime > 1 {
            pendingSeekTime = restoredTime
            currentTime = restoredTime
        }
        restoredTrackID = nil
        restoredTime = 0
        player?.play()
        isPlaying = true
        updateNowPlayingInfo()
        if lyrics == nil, let lrcURL = track.lyricURL {
            let ticket = requestID
            Task { [weak self] in
                let fetched = await MusicSourceService.shared.fetchRemoteLyrics(urlString: lrcURL)
                guard let self, let fetched, !fetched.isEmpty,
                      ticket == self.requestID, self.currentTrack.id == track.id,
                      self.tracks.indices.contains(self.currentIndex) else { return }
                self.tracks[self.currentIndex].lrcText = fetched
                self.parsedLyrics = LRCParser.parse(fetched)
                self.updateActiveLyric(for: self.currentTime)
                if self.isPlaying, Date().timeIntervalSince(self.lastPlaybackStateSave) > 5 {
                    self.savePlaybackState()
                }
            }
        }
    }

    private func attachObservers(for item: AVPlayerItem) {
        guard let player else { return }
        let ticket = requestID
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observed, _ in
            let status = observed.timeControlStatus
            Task { @MainActor in
                guard let self, ticket == self.requestID else { return }
                self.isPlaying = status == .playing
                self.isBuffering = status == .waitingToPlayAtSpecifiedRate
                if status == .playing {
                    self.consecutiveFailures = 0
                    self.retriedTrackID = nil
                }
                if self.player?.currentItem != nil {
                    self.updateNowPlayingInfo()
                }
            }
        }
        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            guard observed.status == .failed else { return }
            Task { @MainActor in
                guard let self, ticket == self.requestID else { return }
                self.failPlayback("音频加载失败，请重试或切换音源。")
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, ticket == self.requestID else { return }
                self.failPlayback("播放中断，请检查网络后重试。")
            }
        }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, self.requestID == ticket else { return }
                let sec = CMTimeGetSeconds(time)
                if sec.isFinite { self.currentTime = max(0, sec) }
                if let dur = self.player?.currentItem?.duration {
                    let dSec = CMTimeGetSeconds(dur)
                    if dSec.isFinite && dSec > 0 {
                        self.duration = dSec
                        if self.pendingSeekTime > 1, self.pendingSeekTime < dSec - 1 {
                            let target = self.pendingSeekTime
                            self.pendingSeekTime = 0
                            _ = self.seek(to: target)
                        } else if self.pendingSeekTime > 0 {
                            self.pendingSeekTime = 0
                        }
                        // Publish once when real stream duration becomes known (avoid spamming Dynamic Island 4x/sec)
                        if abs(dSec - self.lastPublishedDuration) > 0.5 {
                            self.lastPublishedDuration = dSec
                            self.updateNowPlayingInfo()
                        }
                    }
                }
                self.updateActiveLyric(for: self.currentTime)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.requestID == ticket else { return }
                self.handleTrackEnded()
            }
        }
    }

    private func cleanupPlayerObservers() {
        statusObserver?.invalidate()
        statusObserver = nil
        timeControlObserver?.invalidate()
        timeControlObserver = nil
        if let failureObserver {
            NotificationCenter.default.removeObserver(failureObserver)
            self.failureObserver = nil
        }
        if let obs = timeObserver, let player {
            player.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    private func handleTrackEnded() {
        switch repeatMode {
        case .one:
            replayCurrent()
        case .all:
            nextTrack()
        case .off:
            if isShuffle, tracks.count > 1 {
                nextTrack()
            } else if let next = PlaybackRules.successor(index: currentIndex, count: tracks.count, loop: false) {
                shuffleHistory.append(currentTrack.id)
                playTrack(at: next)
            } else {
                wantsPlayback = false
                player?.pause()
                isPlaying = false
                isBuffering = false
                _ = seek(to: 0)
                savePlaybackState()
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    func togglePlayPause() {
        playbackIntent += 1
        resumeAfterInterruption = false
        if isLoading { cancelPending(); wantsPlayback = false; return }
        guard let player, player.currentItem != nil else {
            playTrack(at: currentIndex)
            return
        }
        if isPlaying || isBuffering || wantsPlayback {
            wantsPlayback = false
            player.pause()
            isPlaying = false
            isBuffering = false
        } else {
            wantsPlayback = true
            configureAudioSession()
            player.play()
        }
        savePlaybackState()
        updateNowPlayingInfo()
    }

    func nextTrack() {
        guard !tracks.isEmpty else { return }
        if tracks.count == 1 {
            replayCurrent()
            return
        }
        shuffleHistory.append(currentTrack.id)
        if shuffleHistory.count > 100 { shuffleHistory.removeFirst(shuffleHistory.count - 100) }
        if isShuffle {
            var pick = Int.random(in: 0..<tracks.count)
            while pick == currentIndex {
                pick = Int.random(in: 0..<tracks.count)
            }
            playTrack(at: pick)
        } else {
            playTrack(at: (currentIndex + 1) % tracks.count)
        }
    }

    func previousTrack() {
        if currentTime > 3, seek(to: 0) {
            if wantsPlayback { player?.play() }
            return
        }
        guard !tracks.isEmpty else { return }
        if isShuffle {
            while let lastID = shuffleHistory.popLast() {
                if lastID != currentTrack.id,
                   let index = tracks.firstIndex(where: { $0.id == lastID }) {
                    playTrack(at: index)
                    return
                }
            }
        }
        let prev = currentIndex - 1 < 0 ? tracks.count - 1 : currentIndex - 1
        if prev == currentIndex {
            replayCurrent()
        } else {
            playTrack(at: prev)
        }
    }

    @discardableResult
    func seek(to seconds: TimeInterval) -> Bool {
        guard seconds.isFinite, player?.currentItem != nil else { return false }
        var effectiveDuration = duration
        if effectiveDuration <= 0, let itemDuration = player?.currentItem?.duration {
            let itemSeconds = CMTimeGetSeconds(itemDuration)
            if itemSeconds.isFinite, itemSeconds > 0 {
                effectiveDuration = itemSeconds
                duration = itemSeconds
            }
        }
        guard let clamped = PlaybackRules.clampedSeek(seconds, duration: effectiveDuration) else {
            return false
        }
        currentTime = clamped
        player?.seek(to: CMTime(seconds: clamped, preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            guard finished else { return }
            Task { @MainActor in
                guard let self, let item = self.player?.currentItem else { return }
                let actual = CMTimeGetSeconds(item.currentTime())
                if actual.isFinite { self.currentTime = max(0, actual) }
                self.updateActiveLyric(for: self.currentTime)
                self.savePlaybackState()
            }
        }
        updateActiveLyric(for: clamped)
        updateNowPlayingInfo()
        return true
    }

    func setVolume(_ value: Float) {
        volume = max(0, min(1, value.isFinite ? value : 0.85))
        player?.volume = volume
        savePlaybackState()
    }

    func toggleFavorite() {
        let id = currentTrack.id
        if favorites.contains(id) {
            favorites.remove(id)
            showToast("已取消收藏")
        } else {
            favorites.insert(id)
            showToast("已添加到我喜欢的音乐")
        }
        saveLibraryState()
    }

    func toggleShuffle() {
        isShuffle.toggle()
        if !isShuffle { shuffleHistory.removeAll() }
        savePlaybackState()
        showToast(isShuffle ? "已开启随机播放" : "已关闭随机播放")
    }

    func cycleRepeat() {
        switch repeatMode {
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        case .off: repeatMode = .all
        }
        savePlaybackState()
        showToast("播放模式：\(repeatMode.title)")
    }

    func openSources(tab: String = "accounts") {
        sourceCenterInitialTab = tab
        showSourceCenter = true
    }

    private func updateActiveLyric(for sec: TimeInterval) {
        guard !parsedLyrics.isEmpty else { return }
        // Highlight slightly early, like Apple Music.
        let idx = PlaybackRules.activeLyricIndex(times: parsedLyrics.map { $0.time }, at: sec + 0.15)
        if idx != activeLyricIndex {
            activeLyricIndex = idx
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }
}
