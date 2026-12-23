import SwiftUI
import WebKit
import Combine

/// A first-party website session. The native player never reads the site's
/// storage, intercepts login requests, or forwards account data to a music API.
@MainActor
final class MusicBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let service: OfficialMusic
    let web: WKWebView
    @Published var busy = true
    @Published var message: String?
    @Published var domain: String
    @Published var canGoBack = false
    @Published var playing = false
    @Published var suspended = false
    @Published var showingGuide = true
    private var offerLogin = true
    private var initialLoad = true
    private var clearingData = false

    init(_ site: OfficialMusic) {
        service = site
        domain = site.host
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: site.profileID)
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.allowsInlineMediaPlayback = true
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.scrollView.minimumZoomScale = 0.25
        web.scrollView.maximumZoomScale = 5
    }

    func start() {
        guard initialLoad else { return }
        initialLoad = false
        home()
    }

    func home() {
        guard !clearingData else { return }
        releaseSuspension()
        message = nil
        showingGuide = true
        busy = true
        offerLogin = true
        web.load(URLRequest(url: service.home, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25))
    }

    func openLibrary() {
        guard !busy, !clearingData else { return }
        releaseSuspension()
        showingGuide = false
        offerLogin = false
        // Let the provider's own navigation handle client-side routing.
        // Do not enumerate songs, scrape account data or load private APIs.
        let script = """
        (() => {
          if (location.origin !== 'https://\(service.host)') return false;
          const link = document.querySelector('a[href="\(service.libraryPath)"]');
          if (!link) return false;
          link.click();
          return true;
        })()
        """
        web.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self] result in
            guard let self else { return }
            if case .success(let clicked) = result, clicked as? Bool == true { return }
            if let url = URL(string: self.service.libraryPath, relativeTo: self.service.home) {
                self.web.load(URLRequest(url: url.absoluteURL))
            }
        }
    }

    func updateMediaState() {
        web.requestMediaPlaybackState(completionHandler: { [weak self] state in
            self?.playing = state == .playing
        })
    }

    func togglePlayback() {
        guard playing || suspended else { return }
        suspended.toggle()
        web.setAllMediaPlaybackSuspended(suspended, completionHandler: nil)
    }

    func releaseSuspension() {
        if suspended {
            suspended = false
            web.setAllMediaPlaybackSuspended(false, completionHandler: nil)
        }
    }

    func clear() {
        guard !clearingData else { return }
        clearingData = true
        offerLogin = false
        releaseSuspension()
        web.stopLoading()
        web.pauseAllMediaPlayback(completionHandler: nil)
        busy = true
        message = nil
        web.loadHTMLString("", baseURL: nil)
        web.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
        ) { [weak self] in
            guard let self else { return }
            self.clearingData = false
            self.home()
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        guard let url = action.request.url,
              url.absoluteString == "about:blank" || service.allows(url) else {
            decisionHandler(.cancel)
            busy = false
            message = "此链接需要在官方应用或 Safari 中打开。"
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let url = response.response.url,
           url.absoluteString != "about:blank", !service.allows(url) {
            busy = false
            message = "网页跳转到了其他站点，已停止加载。"
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, let url = action.request.url, service.allows(url) {
            webView.load(action.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        releaseSuspension()
        message = nil
        busy = true
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        domain = webView.url?.host ?? service.host
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        busy = false
        canGoBack = webView.canGoBack
        guard offerLogin, webView.url?.host == service.host else { return }
        offerLogin = false
        // Invoke only the official, visible desktop sign-in control. Never
        // read the QR image, credentials, or the result of authentication.
        let selector = service == .netease ? ".m-tophead a[data-action=login]" : ".mod_top_login .top_login__link"
        let script = """
        (() => {
          if (location.origin !== 'https://\(service.host)') return;
          let count = 0;
          const show = () => {
            const link = document.querySelector('\(selector)');
            if (link && link.getClientRects().length && link.textContent.trim() === '登录') {
              link.click();
            } else if (++count < 16) {
              setTimeout(show, 300);
            }
          };
          show();
        })()
        """
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient, completionHandler: nil)
    }

    private func failed(_ error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        busy = false
        message = "网页暂时无法加载，请检查网络后重试。"
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        busy = false
        message = "网页已暂停，请重新加载。"
    }
}

private struct ProviderPage: UIViewRepresentable {
    let browser: MusicBrowser
    func makeUIView(context: Context) -> WKWebView {
        // dismantleUIView nils the delegates; a reused browser must get
        // them back or navigation policy / login automation silently dies.
        browser.web.navigationDelegate = browser
        browser.web.uiDelegate = browser
        return browser.web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.navigationDelegate == nil { uiView.navigationDelegate = browser }
        if uiView.uiDelegate == nil { uiView.uiDelegate = browser }
    }
    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.stopLoading()
        uiView.pauseAllMediaPlayback(completionHandler: nil)
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
    }
}

struct OfficialMusicView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser: MusicBrowser
    @State private var confirmClear = false

    init(service: OfficialMusic) {
        _browser = StateObject(wrappedValue: MusicBrowser(service))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: "lock.fill")
                    Text(browser.domain).fontWeight(.semibold)
                    Spacer()
                    if browser.busy { ProgressView().controlSize(.small) }
                    Button("我的音乐", systemImage: "music.note.list", action: browser.openLibrary)
                        .disabled(browser.busy || browser.message != nil)
                        .frame(minHeight: 36)
                }
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal).padding(.vertical, 3)
                ZStack {
                    ProviderPage(browser: browser)
                        .opacity(browser.message == nil ? 1 : 0)
                        .allowsHitTesting(browser.message == nil)
                    if let message = browser.message {
                        ContentUnavailableView {
                            Label("无法显示网页", systemImage: "network.slash")
                        } description: {
                            Text(message)
                        } actions: {
                            Button("重试", action: browser.home).buttonStyle(.borderedProminent)
                            Link("在 Safari 中打开", destination: browser.service.home)
                        }
                    }
                }
                webPlayer
            }
            .navigationTitle(browser.service.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("返回上一页", systemImage: "chevron.left") { browser.web.goBack() }
                            .disabled(!browser.canGoBack)
                        Button("重新打开登录页", systemImage: "arrow.clockwise", action: browser.home)
                        Link(destination: browser.service.home) { Label("在 Safari 中打开", systemImage: "safari") }
                        Button("清除此平台登录数据", systemImage: "trash", role: .destructive) { confirmClear = true }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
            .confirmationDialog("清除本机上的\(browser.service.title)网页登录数据？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清除", role: .destructive, action: browser.clear)
            }
            .task {
                browser.start()
                while !Task.isCancelled {
                    browser.updateMediaState()
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
    }

    @ViewBuilder
    private var webPlayer: some View {
        if browser.playing || browser.suspended {
            HStack(spacing: 12) {
                Image(systemName: "waveform").font(.title2)
                    .foregroundStyle(browser.service == .netease ? Color.red : Color.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(browser.service.title).font(.subheadline.bold())
                    Text(browser.suspended ? "网页播放已暂停" : "正在网页中播放").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: browser.togglePlayback) {
                    Image(systemName: browser.suspended ? "play.fill" : "pause.fill")
                        .font(.title3.bold())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(browser.suspended ? "继续网页播放" : "暂停网页播放")
            }
            .padding(.horizontal, 18).padding(.vertical, 4)
            .glassEffect(.regular, in: Capsule())
            .padding(.horizontal).padding(.vertical, 8)
        } else if browser.showingGuide {
            Divider()
            HStack(alignment: .top, spacing: 10) {
                Text("用另一台设备扫描官网二维码，可双指放大。若未弹出，请点网页上的「登录」。登录后点「我的音乐」查看官方曲库。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("收起", systemImage: "xmark.circle.fill") { browser.showingGuide = false }
                    .labelStyle(.iconOnly).foregroundStyle(.secondary)
            }
            .padding(.horizontal).padding(.vertical, 10)
        }
    }
}

struct PlatformLoginButton: View {
    let service: OfficialMusic
    @Environment(AudioPlayerManager.self) private var player
    @State private var presented = false

    var body: some View {
        Button {
            player.pauseForWebsite()
            presented = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: service == .netease ? "waveform.circle.fill" : "music.note")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36,height: 36)
                    .background(service == .netease ? Color.red : Color(red: 0.02,green: 0.68,blue: 0.43),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading,spacing: 3) {
                    Text(service.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.83)
                    Text("扫码登录").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "qrcode").font(.subheadline).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $presented) {
            OfficialMusicView(service: service).presentationDetents([.large])
        }
    }
}
