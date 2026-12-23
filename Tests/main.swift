import Foundation

var passed = 0
func check(_ condition: @autoclosure () -> Bool, _ description: String) {
    guard condition() else { fatalError(description) }
    passed += 1
}
for site in OfficialMusic.allCases {
    check(site.allows(URL(string: site.libraryPath, relativeTo: site.home)!.absoluteURL), "Official library")
    check(site.allows(site.home), "Official homepage")
    for blocked in ["http://\(site.host)", "https://\(site.host).example.org", "https://\(site.host):8443/",
                    "https://user@\(site.host)", "https://\(site.host)@example.org", "file:///etc/hosts", "about:blank"] {
        check(!site.allows(URL(string: blocked)!), "Should block \(blocked)")
    }
}
check(OfficialMusic.netease.profileID != OfficialMusic.qq.profileID, "Separate stores")
check(!OfficialMusic.netease.allows(OfficialMusic.qq.home), "Separate navigation")
check(OfficialMusic.qq.allows(URL(string: "https://graph.qq.com/")!), "QQ auth origin")
for host in ["ssl.ptlogin2.qq.com", "ptlogin2.qq.com", "accounts.qq.com"] {
    check(OfficialMusic.qq.allows(URL(string: "https://\(host)/")!), "QQ login host \(host)")
    check(!OfficialMusic.qq.allows(URL(string: "http://\(host)/")!), "QQ login host needs https \(host)")
    check(!OfficialMusic.qq.allows(URL(string: "https://\(host).example.org/")!), "QQ login host suffix blocked \(host)")
}
check(OfficialMusic.netease.allows(URL(string: "https://s.music.163.com/")!), "NetEase mobile host")
check(!OfficialMusic.netease.allows(URL(string: "https://s.music.163.com.example.org/")!), "NetEase host suffix blocked")
check(!OfficialMusic.netease.allows(URL(string: "https://ssl.ptlogin2.qq.com/")!), "QQ login host not for NetEase")
check(PlaybackRules.successor(index: 1, count: 3, loop: false) == 2, "Continue with repeat off")
check(PlaybackRules.successor(index: 2, count: 3, loop: false) == nil, "Stop at end")
check(PlaybackRules.successor(index: 2, count: 3, loop: true) == 0, "Wrap queue")
check(PlaybackRules.successor(index: 0, count: 0, loop: true) == nil, "Empty queue")
check(PlaybackRules.unique(["a", "a", "b", "a"], id: { $0 }) == ["a","b"], "Deduplicate")
check(PlaybackRules.remoteURL("file:///tmp/test.mp3") == nil, "Reject local URL from server")
check(PlaybackRules.remoteURL("https://example.org/test.m4a") != nil, "Valid audio")
check(PlaybackRules.encoded("A&B +#?") == "A%26B%20%2B%23%3F", "Query encoding")
let root = URL(fileURLWithPath: "/new/Documents")
check(PlaybackRules.importedPath("/old/Documents/ImportedAudio/歌.mp3", documents: root) == "/new/Documents/ImportedAudio/歌.mp3", "Restore imported audio")
check(PlaybackRules.importedPath("/old/Documents/cover.jpg", documents: root) == nil, "No arbitrary files")
// Imported-path traversal must never escape ImportedAudio.
check(PlaybackRules.importedPath("/old/Documents/ImportedAudio/../secret.mp3", documents: root) == nil, "Reject .. traversal")
check(PlaybackRules.importedPath("/old/Documents/ImportedAudio/sub/歌.mp3", documents: root) == nil, "Reject nested import path")
check(PlaybackRules.importedPath("/old/Documents/ImportedAudio/", documents: root) == nil, "Reject empty file name")
check(PlaybackRules.importedPath(nil, documents: root) == nil, "Reject nil import")

// Stable identifiers are deterministic and input-sensitive.
check(PlaybackRules.stableID(prefix: "cust", parts: ["晴天", "周杰伦", "https://a/b.mp3"])
      == PlaybackRules.stableID(prefix: "cust", parts: ["晴天", "周杰伦", "https://a/b.mp3"]), "Stable ID deterministic")
check(PlaybackRules.stableID(prefix: "cust", parts: ["晴天", "周杰伦", "https://a/b.mp3"])
      != PlaybackRules.stableID(prefix: "cust", parts: ["晴天", "周杰伦", "https://a/c.mp3"]), "Stable ID differs by URL")

// Cross-source matching: same song passes, different song is rejected.
check(PlaybackRules.isAcceptableMatch(title: "晴天", artist: "周杰伦", candidateTitle: "晴天 (Live)", candidateArtist: "周杰伦"), "Accept same song")
check(!PlaybackRules.isAcceptableMatch(title: "晴天", artist: "周杰伦", candidateTitle: "阴天", candidateArtist: "莫文蔚"), "Reject different song")
check(!PlaybackRules.isAcceptableMatch(title: "晴天", artist: "周杰伦", candidateTitle: "晴天娃娃", candidateArtist: "江语晨"), "Reject same-prefix different song")

// Playlist id extraction prefers playlist context over stray numbers.
check(PlaybackRules.playlistID(from: "3778678") == "3778678", "Bare playlist id")
check(PlaybackRules.playlistID(from: "https://music.163.com/playlist?id=3778678&userid=123456789") == "3778678", "Playlist id before userid")
check(PlaybackRules.playlistID(from: "https://y.qq.com/n/ryqq_v2/playlist/7812286666") == "7812286666", "QQ playlist path id")
check(PlaybackRules.playlistID(from: "https://y.qq.com/n/ryqq/playlist?disstid=7812286666") == "7812286666", "QQ disstid")
check(PlaybackRules.playlistID(from: "没有链接") == nil, "No playlist id")

// LRC metadata, offset and word-level tags.
let lrc = PlaybackRules.parseLyrics("""
[ti:晴天]
[ar:周杰伦]
[al:叶惠美]
[by:someone]
[offset:500]
[00:10.00]<00:10.00>故事<00:10.50>的小黄花
[00:15.50]从出生那年就飘着
""")
check(lrc.count == 2, "LRC metadata skipped")
check(abs(lrc[0].time - 9.5) < 0.001, "LRC offset applied")
check(lrc[0].text == "故事的小黄花", "LRC word tags stripped")
check(abs(lrc[1].time - 15.0) < 0.001, "LRC second line offset")
check(PlaybackRules.parseLyrics("[ti:只有标题]").isEmpty, "LRC metadata only is empty")
check(PlaybackRules.parseLyrics("").isEmpty, "LRC empty")

// Seek clamping.
check(PlaybackRules.clampedSeek(100, duration: 60) == 59.5, "Seek clamped before end")
check(PlaybackRules.clampedSeek(-5, duration: 60) == 0, "Seek clamped at zero")
check(PlaybackRules.clampedSeek(10, duration: 0) == nil, "Seek unknown duration")
check(PlaybackRules.clampedSeek(.nan, duration: 60) == nil, "Seek NaN rejected")

// Hi-res artwork upgrade.
check(PlaybackRules.hiResArtworkURL("https://p1.music.126.net/abc/123.jpg")?.absoluteString
      == "https://p1.music.126.net/abc/123.jpg?param=800y800", "NetEase artwork gets 800 param")
check(PlaybackRules.hiResArtworkURL("https://p2.music.126.net/abc/123.jpg?param=140y140")?.absoluteString
      == "https://p2.music.126.net/abc/123.jpg?param=800y800", "NetEase param replaced, not duplicated")
let keptQuery = PlaybackRules.hiResArtworkURL("https://p1.music.126.net/a.jpg?foo=1&param=50y50")?.absoluteString ?? ""
check(keptQuery.contains("foo=1") && keptQuery.contains("param=800y800") && !keptQuery.contains("50y50"),
      "NetEase other query items kept")
check(PlaybackRules.hiResArtworkURL("http://p1.music.126.net/a.jpg")?.absoluteString
      == "https://p1.music.126.net/a.jpg?param=800y800", "NetEase http upgraded to https")
check(PlaybackRules.hiResArtworkURL("https://y.gtimg.cn/music/photo_new/T002R300x300M000abc.jpg")?.absoluteString
      == "https://y.gtimg.cn/music/photo_new/T002R800x800M000abc.jpg", "QQ artwork upgraded to 800")
check(PlaybackRules.hiResArtworkURL("https://y.gtimg.cn/music/photo_new/T002R500x500M000abc.jpg?max_age=2592000")?.absoluteString
      == "https://y.gtimg.cn/music/photo_new/T002R800x800M000abc.jpg?max_age=2592000", "QQ artwork keeps query")
check(PlaybackRules.hiResArtworkURL("https://example.org/cover.jpg?param=140y140")?.absoluteString
      == "https://example.org/cover.jpg?param=140y140", "Other hosts unchanged")
check(PlaybackRules.hiResArtworkURL("http://example.org/cover.jpg")?.absoluteString
      == "https://example.org/cover.jpg", "Other hosts still https-upgraded")
check(PlaybackRules.hiResArtworkURL(nil) == nil, "Nil artwork stays nil")
check(PlaybackRules.hiResArtworkURL("file:///tmp/cover.jpg") == nil, "Local artwork URL rejected")

print("Passed \(passed) checks")
