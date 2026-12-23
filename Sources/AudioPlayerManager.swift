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
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 36
    var volume: Float = 0.85
    var isShuffle: Bool = false
    var repeatMode: RepeatMode = .all
    var favorites: Set<String> = ["st-hits", "ne-1"]
    var recentIds: [String] = ["st-hits", "ne-1", "bd-1", "loc-demo"]
    var config: SourceConfig = SourceConfig()

    var parsedLyrics: [LyricLine] = []
    var activeLyricIndex: Int = 0

    // 5-band EQ UI state (60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz)
    var eqPresetName: String = "标准"
    var eqBands: [Double] = [0, 0, 0, 0, 0]

    var showNowPlaying: Bool = false
    var showSourceCenter: Bool = false
    var sourceCenterInitialTab: String = "netease"
    var toastMessage: String?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var toastTask: Task<Void, Never>?

    private let configKey = "liquidmusic_source_config_v1"
    private let favoritesKey = "liquidmusic_favorites_v1"
    private let recentKey = "liquidmusic_recent_v1"
    private let customTracksKey = "liquidmusic_custom_tracks_v1"

    var currentTrack: Track {
        if tracks.indices.contains(currentIndex) {
            return tracks[currentIndex]
        }
        return SampleCatalog.defaultTracks[0]
    }

    init() {
        loadPersistedState()
        configureAudioSession()
        configureRemoteCommands()
        parsedLyrics = LRCParser.parse(currentTrack.lrcText)
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: configKey),
           let decoded = try? JSONDecoder().decode(SourceConfig.self, from: data) {
            config = decoded
        }
        if let favs = ud.stringArray(forKey: favoritesKey) {
            favorites = Set(favs)
        }
        if let rec = ud.stringArray(forKey: recentKey), !rec.isEmpty {
            recentIds = rec
        }
        if let data = ud.data(forKey: customTracksKey),
           let saved = try? JSONDecoder().decode([Track].self, from: data), !saved.isEmpty {
            let defaults = SampleCatalog.defaultTracks
            let merged = saved + defaults.filter { d in !saved.contains(where: { $0.id == d.id }) }
            tracks = merged
        }
    }

    func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: configKey)
        }
    }

    func saveLibraryState() {
        UserDefaults.standard.set(Array(favorites), forKey: favoritesKey)
        UserDefaults.standard.set(Array(recentIds.prefix(20)), forKey: recentKey)
        let defaultIds = Set(SampleCatalog.defaultTracks.map(\.id))
        let customOnly = tracks.filter { !defaultIds.contains($0.id) }
        if let data = try? JSONEncoder().encode(customOnly) {
            UserDefaults.standard.set(data, forKey: customTracksKey)
        }
    }

    // MARK: - Audio Session & Lock Screen Controls

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // Keep UI functional even on simulator/headless environments
        }
    }

    private func configureRemoteCommands() {
        let cmd = MPRemoteCommandCenter.shared()
        cmd.playCommand.isEnabled = true
        cmd.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == false { self?.togglePlayPause() }
            }
            return .success
        }
        cmd.pauseCommand.isEnabled = true
        cmd.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == true { self?.togglePlayPause() }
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

    private func updateLockScreenInfo() {
        let track = currentTrack
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: max(1, duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let localImg = track.localArtworkPath, let uiImg = UIImage(contentsOfFile: localImg) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: uiImg.size) { _ in uiImg }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Playback Actions

    func playTrack(at index: Int) {
        guard tracks.indices.contains(index) else { return }
        currentIndex = index
        let track = tracks[index]
        recentIds = [track.id] + recentIds.filter { $0 != track.id }
        saveLibraryState()

        parsedLyrics = LRCParser.parse(track.lrcText)
        activeLyricIndex = 0
        currentTime = 0

        Task {
            await loadAndStartPlayback(for: track, index: index)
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
        showToast("正在收听：\(currentTrack.title)")
    }

    func addAndPlay(_ track: Track) {
        if let existing = tracks.firstIndex(where: { $0.id == track.id }) {
            playTrack(at: existing)
        } else {
            tracks.insert(track, at: 0)
            saveLibraryState()
            playTrack(at: 0)
        }
    }

    func mergeTracks(_ newTracks: [Track], toast: String? = nil) {
        guard !newTracks.isEmpty else { return }
        let newIds = Set(newTracks.map(\.id))
        tracks = newTracks + tracks.filter { !newIds.contains($0.id) }
        saveLibraryState()
        if let toast { showToast(toast) }
    }

    private func loadAndStartPlayback(for track: Track, index: Int) async {
        var resolvedURL: URL?

        if let localPath = track.localAudioPath, FileManager.default.fileExists(atPath: localPath) {
            resolvedURL = URL(fileURLWithPath: localPath)
        } else if let raw = track.audioURL, let u = URL(string: raw) {
            resolvedURL = u
        } else if let neId = track.neteaseId {
            let res = await MusicSourceService.shared.resolveNeteasePlayback(songId: neId, config: config)
            if let lrc = res.lrc, tracks.indices.contains(index), tracks[index].id == track.id {
                tracks[index].lrcText = lrc
                parsedLyrics = LRCParser.parse(lrc)
            }
            if let str = res.url, let u = URL(string: str) {
                if tracks.indices.contains(index), tracks[index].id == track.id {
                    tracks[index].audioURL = str
                }
                resolvedURL = u
            }
        } else if let bdId = track.bodianId {
            let res = await MusicSourceService.shared.resolveBodianPlayback(bodianId: bdId, config: config)
            if let lrc = res.lrc, tracks.indices.contains(index), tracks[index].id == track.id {
                tracks[index].lrcText = lrc
                parsedLyrics = LRCParser.parse(lrc)
            }
            if let str = res.url, let u = URL(string: str) {
                if tracks.indices.contains(index), tracks[index].id == track.id {
                    tracks[index].audioURL = str
                }
                resolvedURL = u
            }
        }

        // Offline studio WAV fallback so every station & demo plays real audio cleanly
        let finalURL = resolvedURL ?? StudioAudioSynthesizer.shared.urlForTrack(track)

        cleanupPlayerObservers()
        let item = AVPlayerItem(url: finalURL)
        if player == nil {
            player = AVPlayer(playerItem: item)
        } else {
            player?.replaceCurrentItem(with: item)
        }
        player?.volume = volume
        configureAudioSession()
        attachObservers(for: item)
        player?.play()
        isPlaying = true
        updateLockScreenInfo()
    }

    private func attachObservers(for item: AVPlayerItem) {
        guard let player else { return }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let sec = CMTimeGetSeconds(time)
                if sec.isFinite { self.currentTime = max(0, sec) }
                if let dur = self.player?.currentItem?.duration {
                    let dSec = CMTimeGetSeconds(dur)
                    if dSec.isFinite && dSec > 0 { self.duration = dSec }
                }
                self.updateActiveLyric(for: self.currentTime)
                self.updateLockScreenInfo()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleTrackEnded()
            }
        }
    }

    private func cleanupPlayerObservers() {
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
            seek(to: 0)
            player?.play()
            isPlaying = true
        case .all:
            nextTrack()
        case .off:
            isPlaying = false
            updateLockScreenInfo()
        }
    }

    func togglePlayPause() {
        guard let player, player.currentItem != nil else {
            playTrack(at: currentIndex)
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            configureAudioSession()
            player.play()
            isPlaying = true
        }
        updateLockScreenInfo()
    }

    func nextTrack() {
        guard !tracks.isEmpty else { return }
        if isShuffle && tracks.count > 1 {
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
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        guard !tracks.isEmpty else { return }
        let prev = currentIndex - 1 < 0 ? tracks.count - 1 : currentIndex - 1
        playTrack(at: prev)
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(duration, seconds))
        currentTime = clamped
        player?.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        updateActiveLyric(for: clamped)
        updateLockScreenInfo()
    }

    func setVolume(_ value: Float) {
        volume = max(0, min(1, value))
        player?.volume = volume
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
        showToast(isShuffle ? "已开启随机播放" : "已关闭随机播放")
    }

    func cycleRepeat() {
        switch repeatMode {
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        case .off: repeatMode = .all
        }
        showToast("播放模式：\(repeatMode.title)")
    }

    func applyEQPreset(_ name: String, values: [Double]) {
        eqPresetName = name
        eqBands = values
        showToast("均衡器已切换：\(name)")
    }

    func openSources(tab: String = "netease") {
        sourceCenterInitialTab = tab
        showSourceCenter = true
    }

    private func updateActiveLyric(for sec: TimeInterval) {
        guard !parsedLyrics.isEmpty else { return }
        var idx = 0
        for (i, line) in parsedLyrics.enumerated() {
            if sec >= line.time - 0.15 {
                idx = i
            } else {
                break
            }
        }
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
