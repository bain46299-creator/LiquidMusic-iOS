import SwiftUI
import WebKit
import Combine
import UIKit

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
    /// Same-device login feedback. Kept separate from `message`, which
    /// hides the web view behind a full-screen placeholder.
    @Published var guideStatus: String?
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

    /// Same-device login: the desktop QR code cannot be scanned by the
    /// phone showing it, so switch the official page to its account /
    /// phone-number login form by clicking the site's own visible controls.
    /// Only clicks are performed; no credentials, cookies or QR contents
    /// are read. `wechat` selects QQ Music's WeChat tab instead.
    func switchToAccountLogin(wechat: Bool = false) {
        guard !clearingData else { return }
        showingGuide = true
        guideStatus = "正在切换到\(wechat ? "微信" : "账号")登录…"
        let steps: [[String]]
        if wechat {
            steps = [["微信登录"]]
        } else if service == .netease {
            steps = [["选择其他登录模式"], ["手机号登录", "短信登录", "密码登录", "邮箱登录"]]
        } else {
            steps = [["账密登录", "帐密登录", "账号密码登录", "密码登录"]]
        }
        let stepsJSON = (try? JSONSerialization.data(withJSONObject: steps))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let script = """
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const visible = el => el && el.getClientRects().length > 0;
        const find = texts => {
          const els = Array.from(document.querySelectorAll('a, button, [role="button"], li, span, div'));
          for (const t of texts) {
            const exact = els.find(e => visible(e) && (e.textContent || '').trim() === t);
            if (exact) return exact;
          }
          for (const t of texts) {
            const near = els.find(e => {
              const text = (e.textContent || '').trim();
              return visible(e) && text.includes(t) && text.length <= t.length + 6;
            });
            if (near) return near;
          }
          return null;
        };
        if (location.protocol !== 'https:') return 'blocked';
        const steps = \(stepsJSON);
        let clicked = null;
        for (let attempt = 0; attempt < 2 && !clicked; attempt++) {
          for (const texts of steps) {
            const el = find(texts);
            if (el) { el.click(); clicked = texts[0]; await sleep(700); }
          }
          if (!clicked) {
            const login = find(['登录']);
            if (!login) break;
            login.click();
            await sleep(900);
          }
        }
        return clicked ? 'clicked' : 'notfound';
        """
        web.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { [weak self] result in
            guard let self else { return }
            if case .success(let value) = result, value as? String == "clicked" {
                self.guideStatus = wechat
                    ? "已切换到微信登录，请按网页提示完成登录。"
                    : "已切换到账号登录，请在网页中输入手机号和验证码/密码。"
            } else {
                self.guideStatus = "没找到切换入口。可以点网页上的「\(self.service == .netease ? "选择其他登录模式" : "账密登录")」，或先保存二维码到相册再扫码。"
            }
        }
    }

    /// Saves a screenshot of the official page (including its QR code) to
    /// Photos at the user's explicit request, so the provider app's
    /// scan-from-album can read it on the same phone. The QR contents are
    /// never decoded or read by this app.
    func savePageSnapshotToPhotos() {
        guard !clearingData else { return }
        showingGuide = true
        guideStatus = "正在保存二维码截图…"
        web.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self else { return }
            guard let image else {
                self.guideStatus = "截图失败，请等二维码显示出来后再试。"
                return
            }
            UIImageWriteToSavedPhotosAlbum(image, self,
                #selector(MusicBrowser.savedSnapshot(_:didFinishSavingWithError:contextInfo:)), nil)
        }
    }

    @objc private func savedSnapshot(_ image: UIImage, didFinishSavingWithError error: Error?,
                                     contextInfo: UnsafeMutableRawPointer?) {
        if error == nil {
            guideStatus = "已保存到相册。打开\(service.title)或微信的扫一扫，从相册选择这张截图即可登录。"
        } else {
            guideStatus = "保存失败，请在系统设置中允许本应用添加照片后重试。"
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
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Text("只有一台手机也能登录：优先用\(browser.service == .netease ? "手机号" : "账号密码")登录；想扫码的话，先把二维码保存到相册，再去\(browser.service.title)或微信的扫一扫里从相册识别。登录后点「我的音乐」查看官方曲库。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("收起", systemImage: "xmark.circle.fill") { browser.showingGuide = false }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button {
                        browser.switchToAccountLogin()
                    } label: {
                        Label(browser.service == .netease ? "手机号登录" : "账号密码登录",
                              systemImage: "iphone")
                    }
                    .buttonStyle(.borderedProminent)
                    if browser.service == .qq {
                        Button {
                            browser.switchToAccountLogin(wechat: true)
                        } label: {
                            Label("微信登录", systemImage: "message.fill")
                        }
                        .buttonStyle(.bordered)
                    }
                    Button {
                        browser.savePageSnapshotToPhotos()
                    } label: {
                        Label("保存二维码到相册", systemImage: "qrcode")
                    }
                    .buttonStyle(.bordered)
                }
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                if let status = browser.guideStatus {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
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
                    Text("同机登录").font(.caption).foregroundStyle(.secondary)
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
