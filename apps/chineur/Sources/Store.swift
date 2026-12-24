import SwiftUI
import WebKit

struct Ad: Codable, Identifiable {
    var id, titre, url, date, ville, image, vendeur: String
    var prix: Double
    var livraison: Bool
    var jours: Int {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let d = f.date(from: date) else { return 0 }
        return max(0, Int(Date().timeIntervalSince(d) / 86400))
    }
}

struct Saved: Codable {
    var ads: [String: Ad] = [:]
    var reponses: [String: String] = [:]
    var favoris: [String: Ad] = [:]
    var masques: Set<String> = []
}

final class Store: NSObject, ObservableObject, WKScriptMessageHandler {
    @Published var data = Saved() { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(data), forKey: "data") } }
    @Published var onglet = 0
    let web: WKWebView

    override init() {
        let c = WKWebViewConfiguration()
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        if let u = Bundle.main.url(forResource: "content", withExtension: "js"),
           let js = try? String(contentsOf: u, encoding: .utf8) {
            web.configuration.userContentController.addUserScript(
                WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        web.configuration.userContentController.add(self, name: "chineur")
        web.allowsBackForwardNavigationGestures = true
        if let d = UserDefaults.standard.data(forKey: "data"),
           let s = try? JSONDecoder().decode(Saved.self, from: d) { data = s }
        ouvrir("https://www.leboncoin.fr/")
    }

    func ouvrir(_ s: String) {
        if let u = URL(string: s) { web.load(URLRequest(url: u)) }
        onglet = 0
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.securityOrigin.host.hasSuffix("leboncoin.fr"),
              let body = m.body as? [String: Any] else { return }
        if let list = body["ads"], let json = try? JSONSerialization.data(withJSONObject: list),
           let ads = try? JSONDecoder().decode([Ad].self, from: json) {
            var d = data
            for a in ads {
                d.ads[a.id] = a
                if d.favoris[a.id] != nil { d.favoris[a.id] = a }
            }
            data = d
        }
        if let id = body["id"] as? String, let r = body["reponse"] as? String {
            let v = data.ads[id]?.vendeur ?? ""
            data.reponses[v.isEmpty ? id : v] = r
        }
    }

    func reponse(_ a: Ad) -> String? { data.reponses[a.vendeur.isEmpty ? a.id : a.vendeur] }
}
