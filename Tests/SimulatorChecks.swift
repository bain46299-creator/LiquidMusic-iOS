#if LIQUID_SIMULATOR_CHECKS && targetEnvironment(simulator)
import Foundation
import WebKit
import UIKit

/// Runs only in the separate simulator build on a disposable device.
@MainActor
enum SimulatorChecks {
    static func run(_ player: AudioPlayerManager) async {
        let status = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("test-status")
        func mark(_ s: String) {
            try? s.write(to: status, atomically: true, encoding: .utf8)
        }
        mark("Launch")
        try? await Task.sleep(nanoseconds: 800_000_000)
        mark("Open official WebKit profiles without network access")
        for site in OfficialMusic.allCases {
            mark("Verify isolated WebKit store \(site.host)")
            let session = MusicBrowser(site)
            guard session.web.configuration.websiteDataStore.identifier == site.profileID,
                  session.web.configuration.websiteDataStore.isPersistent else { return }
            // Local DOM fixtures exercise the real WKWebView and selectors.
            // No network auth, QR image or account is involved in the test.
            guard let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first?.windows.first(where: { $0.isKeyWindow }) else {
                mark("FAIL Missing foreground window")
                return
            }
            session.web.frame = window.bounds
            window.addSubview(session.web)
            defer { session.web.removeFromSuperview() }
            let container = site == .netease ? "m-tophead" : "mod_top_login"
            let anchor = site == .netease ? "data-action='login'" : "class='top_login__link'"
            let html = """
            <!DOCTYPE html><meta charset="utf-8"><title>ready</title>
            <div class="\(container)"><a \(anchor) onclick="document.title='login'">登录</a></div>
            <a href="\(site.libraryPath)" onclick="document.title='library'; return false">我的音乐</a>
            """
            mark("Load \(site.host) test controls")
            session.web.loadHTMLString(html, baseURL: site.home)
            for _ in 0..<240 {
                if !session.busy { break }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            guard session.message == nil, !session.busy else {
                mark("FAIL \(site.host) page load: \(session.message ?? "timeout")")
                return
            }
            for target in ["login", "library"] {
                mark("Check \(site.host) \(target) action")
                if target == "library" { session.openLibrary() }
                var observed = ""
                for _ in 0..<40 {
                    observed = (try? await session.web.evaluateJavaScript("document.title")) as? String ?? ""
                    if observed == target { break }
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
                if observed != target {
                    let origin = (try? await session.web.evaluateJavaScript("location.origin")) as? String ?? "missing"
                    mark("FAIL \(site.host) \(target) action, origin \(origin), host \(session.web.url?.host ?? "missing")")
                    return
                }
            }
        }
        mark("Rapid switching and cancellation")
        player.playStation("one")
        player.playStation("hits")
        player.togglePlayPause()
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard !player.isPlaying, !player.isLoading else { return }
        mark("Missing local audio must not play a substitute")
        player.repeatMode = .off
        var missing = player.currentTrack
        missing.localAudioPath = "/old/Documents/ImportedAudio/missing.m4a"
        player.addAndPlay(missing)
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard player.playbackError != nil, !player.isPlaying else { return }
        player.repeatMode = .all
        mark("Render playing sheet and synthesize offline track")
        player.playStation("chill")
        player.showNowPlaying = true
        for _ in 0..<300 {
            if player.currentTime > 0.05 { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard player.currentTrack.id == "st-chill", player.isPlaying, player.currentTime > 0 else { return }
        mark("Queue changes, seek and pause")
        player.mergeTracks([missing, missing])
        guard player.currentTrack.id == "st-chill", player.tracks.filter({ $0.id == missing.id }).count == 1 else { return }
        player.seek(to: 3)
        guard player.currentTime == 3 else { return }
        player.pauseForWebsite()
        guard !player.isPlaying else { return }
        player.showNowPlaying = false
        try? await Task.sleep(nanoseconds: 800_000_000)
        mark("Render account sheet")
        player.openSources(tab: "accounts")
        try? await Task.sleep(nanoseconds: 900_000_000)
        player.showSourceCenter = false
        try? await Task.sleep(nanoseconds: 700_000_000)
        mark("PASS")
    }
}
#endif
