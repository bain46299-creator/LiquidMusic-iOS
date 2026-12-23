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
    private var offerLogin = true
    private var initialLoad = true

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
        message = nil
        busy = true
        offerLogin = true
        web.load(URLRequest(url: service.home, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25))
    }

    func clear() {
        web.stopLoading()
        web.pauseAllMediaPlayback(completionHandler: nil)
        busy = true
        web.loadHTMLString("", baseURL: nil)
        web.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
        ) { [weak self] in self?.home() }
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

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, let url = action.request.url, service.allows(url) {
            webView.load(action.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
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
    func makeUIView(context: Context) -> WKWebView { browser.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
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
                }
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal).padding(.vertical, 8)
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
                Divider()
                Text("用另一台设备扫描官网二维码。若未弹出，请点网页上的「登录」。账号仅用于此网页，曲库与会员权益不会同步到本地播放器。")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(.horizontal).padding(.vertical, 10)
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
            .onAppear { browser.start() }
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
            HStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36,height: 36)
                    .background(service == .netease ? Color.red : Color(red: 0.02,green: 0.68,blue: 0.43),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading,spacing: 3) {
                    Text(service.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text("扫码登录").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "qrcode").font(.body).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $presented) {
            OfficialMusicView(service: service).presentationDetents([.large])
        }
    }
}
