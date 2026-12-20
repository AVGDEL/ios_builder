import SwiftUI
import WebKit

final class WebModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var isLoading = false
    private var observers: [NSKeyValueObservation] = []

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.preferences.isElementFullscreenEnabled = true
        cfg.websiteDataStore = WKWebsiteDataStore.default()
        cfg.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"
        webView = WKWebView(frame: .zero, configuration: cfg)
        super.init()

        let bg = UIColor(red: 0.043, green: 0.043, blue: 0.07, alpha: 1)
        webView.isOpaque = false
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        webView.uiDelegate = self

        observers.append(webView.observe(\.isLoading, options: [.new]) { [weak self] w, _ in
            DispatchQueue.main.async { self?.isLoading = w.isLoading }
        })
    }

    func load(_ path: String) {
        let full = path.hasPrefix("http") ? path : Channel.base + path
        guard let url = URL(string: full) else { return }
        webView.load(URLRequest(url: url))
    }

    // Si une rubrique n'existe pas (404), retour à l'accueil du site.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           http.statusCode == 404,
           let url = http.url, url.path != "/" {
            decisionHandler(.cancel)
            load("/")
            return
        }
        decisionHandler(.allow)
    }

    // Les liens qui s'ouvrent dans une nouvelle fenêtre restent dans l'app.
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

struct WebContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
