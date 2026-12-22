import SwiftUI
import WebKit
import AVFoundation
import CryptoKit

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
        config.setURLSchemeHandler(PosterCache(), forURLScheme: "poster")
        config.userContentController.addUserScript(WKUserScript(
            source: "window.APPCACHE = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: config)
        if let url = Bundle.main.url(forResource: "mediatheque", withExtension: "html") {
            view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

// Garde les affiches dans le dossier Caches : elles ne sont téléchargées qu'une fois.
final class PosterCache: NSObject, WKURLSchemeHandler {
    private var active = Set<ObjectIdentifier>()
    private let folder = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("posters", isDirectory: true)

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let page = task.request.url,
              let value = URLComponents(url: page, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "u" })?.value,
              let remote = URL(string: value),
              remote.scheme == "https", remote.host == "archive.org"
        else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let name = SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name)
        let id = ObjectIdentifier(task)
        active.insert(id)

        if let data = try? Data(contentsOf: file) {
            finish(task, id, page, data, "image/jpeg")
            return
        }
        let folder = self.folder
        URLSession.shared.dataTask(with: remote) { data, response, error in
            let http = response as? HTTPURLResponse
            let mime = http?.mimeType ?? ""
            var image: Data?
            if let data = data, http?.statusCode == 200, mime.hasPrefix("image/") {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
                image = data
            }
            DispatchQueue.main.async {
                if let image = image {
                    self.finish(task, id, page, image, mime)
                } else if self.active.remove(id) != nil {
                    task.didFailWithError(error ?? URLError(.badServerResponse))
                }
            }
        }.resume()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        active.remove(ObjectIdentifier(task))
    }

    private func finish(_ task: WKURLSchemeTask, _ id: ObjectIdentifier, _ url: URL, _ data: Data, _ mime: String) {
        guard active.remove(id) != nil else { return }
        task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
        task.didReceive(data)
        task.didFinish()
    }
}
