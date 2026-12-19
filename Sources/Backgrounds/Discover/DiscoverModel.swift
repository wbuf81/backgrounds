import AppKit
import BackgroundsCore
import Combine
import WebKit

/// Drives the Discover screen: a WKWebView on themes.omarchy.org plus the "Add to Backgrounds" state.
@MainActor final class DiscoverModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    enum AddState: Equatable {
        case idle                                     // not on a theme
        case checking(ThemeListing)
        case ready(RemoteTheme)
        case installing(ThemeListing, done: Int, total: Int)
        case installed(ThemeListing)
        case failed(ThemeListing?, String)
    }

    @Published private(set) var url: URL?
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published private(set) var state: AddState = .idle

    let webView: WKWebView
    private weak var app: AppModel?
    private var observers: [NSKeyValueObservation] = []
    private var checkTask: Task<Void, Never>?
    private var installTask: Task<Void, Never>?
    private let http = URLSessionHTTPClient()

    init(app: AppModel) {
        self.app = app
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.underPageBackgroundColor = .black
        observers = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.urlChanged() } },
            webView.observe(\.canGoBack) { [weak self] wv, _ in Task { @MainActor in self?.canGoBack = wv.canGoBack } },
            webView.observe(\.canGoForward) { [weak self] wv, _ in Task { @MainActor in self?.canGoForward = wv.canGoForward } },
            webView.observe(\.isLoading) { [weak self] wv, _ in Task { @MainActor in self?.isLoading = wv.isLoading } },
        ]
        webView.load(URLRequest(url: Marketplace.home))
    }

    // MARK: - Navigation

    func goBack() -> Bool {
        guard webView.canGoBack else { return false }
        webView.goBack()
        return true
    }
    func goForward() { webView.goForward() }
    func reload() { webView.reload() }
    func goHome() { webView.load(URLRequest(url: Marketplace.home)) }

    /// The link box: a GitHub repo is checked directly; a web link is opened in the browser.
    func open(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let repo = GitHubRepo.parse(t) {
            check(ThemeListing(repo: repo))
        } else if let u = URL(string: t.contains("://") ? t : "https://" + t), u.host != nil {
            webView.load(URLRequest(url: u))
        } else {
            state = .failed(nil, "Paste a themes.omarchy.org or GitHub link")
        }
    }

    // MARK: - Theme detection

    private func urlChanged() {
        url = webView.url
        guard let u = webView.url else { return }
        // While a theme downloads, the bar keeps showing its progress; the page is checked when it finishes.
        if case .installing = state { return }
        checkTask?.cancel()
        // Never leave the previous theme's "Add" button up while a different page loads.
        state = .idle
        if Marketplace.themeSlug(u) != nil {
            checkTask = Task { [http] in
                let data = try? await http.get(u).0
                guard !Task.isCancelled else { return }
                guard let data else { self.state = .failed(nil, "Couldn't load this theme page"); return }
                if let listing = Marketplace.listing(fromHTML: String(decoding: data, as: UTF8.self), page: u) {
                    self.check(listing)
                } else {
                    self.state = .failed(nil, "This theme page has no GitHub link")
                }
            }
        } else if let repo = GitHubRepo.parse(u.absoluteString), u.host?.contains("github.com") == true {
            check(ThemeListing(repo: repo))
        }
    }

    /// Try a failed check or download again.
    func retry(_ listing: ThemeListing) { check(listing) }

    /// Stops a download; nothing is added.
    func cancelInstall() { installTask?.cancel() }

    /// Opens the current page in the default browser.
    func openInBrowser() { if let u = webView.url { NSWorkspace.shared.open(u) } }

    private func check(_ listing: ThemeListing) {
        guard let app else { return }
        if app.installer.isInstalled(listing) { state = .installed(listing); return }
        state = .checking(listing)
        checkTask?.cancel()
        checkTask = Task {
            do {
                let remote = try await app.installer.inspect(listing)
                if !Task.isCancelled { state = .ready(remote) }
            } catch {
                if !Task.isCancelled { state = .failed(listing, (error as? InstallError)?.message ?? error.localizedDescription) }
            }
        }
    }

    func add() {
        guard case .ready(let remote) = state, let app else { return }
        let listing = remote.listing
        checkTask?.cancel()
        state = .installing(listing, done: 0, total: remote.imagePaths.count)
        installTask = Task {
            do {
                try await app.installer.install(remote) { done, total in
                    Task { @MainActor in
                        if case .installing = self.state { self.state = .installing(listing, done: done, total: total) }
                    }
                }
                state = .installed(listing)
                app.rescan()
            } catch is CancellationError {
                state = .idle
                urlChanged()
            } catch {
                state = .failed(listing, (error as? InstallError)?.message ?? error.localizedDescription)
            }
            installTask = nil
        }
    }

    /// Jump to the added theme in the library.
    func show(_ listing: ThemeListing) {
        guard let app else { return }
        app.open(themeKey: "\(listing.repo.owner)/\(app.installer.folder(for: listing).lastPathComponent)")
    }

    // MARK: - WKUIDelegate: open target=_blank links in the same view

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}
