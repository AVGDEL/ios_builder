import SwiftUI
import WebKit
import AVFoundation

@main
struct MediathequeApp: App {
    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }
    var body: some Scene {
        WindowGroup { Web().ignoresSafeArea() }
    }
}

struct Web: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        if let url = Bundle.main.url(forResource: "mediatheque", withExtension: "html") {
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
