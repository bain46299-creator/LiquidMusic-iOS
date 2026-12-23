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
print("Passed \(passed) checks")
