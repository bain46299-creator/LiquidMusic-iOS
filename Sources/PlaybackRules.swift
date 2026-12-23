import Foundation

enum OfficialMusic: String, CaseIterable, Identifiable {
    case netease, qq
    var id: String { rawValue }
    var title: String { self == .netease ? "网易云音乐" : "QQ 音乐" }
    var host: String { self == .netease ? "music.163.com" : "y.qq.com" }
    var home: URL { URL(string: "https://" + host + "/")! }
    var libraryPath: String { self == .netease ? "/my/" : "/n/ryqq_v2/profile" }
    var profileID: UUID {
        UUID(uuidString: self == .netease ? "BB03DC92-AD61-4284-8899-86248B4C9750" :
            "44D386E7-6F09-4820-8F5C-F8C8EEED593C")!
    }
    // Limit top-level documents and windows. Provider-served embedded frames
    // remain subject to WebKit's native cross-origin protections.
    func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let h = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        let allowed = self == .netease
            ? ["music.163.com", "reg.163.com", "dl.reg.163.com", "passport.163.com"]
            : ["y.qq.com", "i.y.qq.com", "graph.qq.com", "xui.ptlogin2.qq.com",
               "ssl.xui.ptlogin2.qq.com", "open.weixin.qq.com", "open.work.weixin.qq.com"]
        return allowed.contains(h)
    }
}

enum PlaybackRules {
    static func successor(index: Int, count: Int, loop: Bool) -> Int? {
        guard index >= 0, index < count else { return nil }
        if index + 1 < count { return index + 1 }
        return loop ? 0 : nil
    }

    static func unique<T>(_ tracks: [T], id: (T) -> String) -> [T] {
        var seen = Set<String>()
        return tracks.filter { seen.insert(id($0)).inserted }
    }

    static func encoded(_ value: String) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: safe) ?? ""
    }

    static func remoteURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), let host = url.host, !host.isEmpty,
              ["http","https"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    // iOS can give Documents a new container UUID on an upgrade.
    static func importedPath(_ original: String?, documents: URL? = nil) -> String? {
        guard let original, !original.isEmpty else { return nil }
        let file = URL(fileURLWithPath: original)
        guard file.deletingLastPathComponent().lastPathComponent == "ImportedAudio",
              let root = documents ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return nil }
        return root.appendingPathComponent("ImportedAudio", isDirectory: true)
            .appendingPathComponent(file.lastPathComponent).path
    }
}
