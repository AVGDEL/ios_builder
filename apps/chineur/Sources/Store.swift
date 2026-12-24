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
    var recherche: String?
}

final class Store: NSObject, ObservableObject, WKScriptMessageHandler {
    @Published var data = Saved() { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(data), forKey: "data") } }
    @Published var onglet = 0
    @Published var statut: String?
    private var attendue = 0
    private var derniere = 0
    let web: WKWebView

    func numero(_ u: URL) -> Int {
        Int(URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value ?? "") ?? 1
    }
    // Ce qui identifie une recherche : tout sauf la page et le tri
    func signature(_ u: URL) -> String {
        let c = URLComponents(url: u, resolvingAgainstBaseURL: false)
        let q = (c?.queryItems ?? []).filter { !["page", "sort", "order"].contains($0.name) }
        return (c?.path ?? "") + "?" + q.map { "\($0.name)=\($0.value ?? "")" }.sorted().joined(separator: "&")
    }
    func charger(_ n: Int) {
        guard let u = web.url, var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return }
        c.queryItems = (c.queryItems ?? []).filter { $0.name != "page" } + [URLQueryItem(name: "page", value: String(n))]
        attendue = n
        statut = "Analyse de la page \(n) sur \(derniere)…"
        if let v = c.url { web.load(URLRequest(url: v)) }
    }
    func analyserTrois() {
        guard let u = web.url, (u.query ?? "").count > 0 else {
            statut = "Lancez d’abord une recherche"
            return
        }
        derniere = 3
        charger(1)
    }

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
            let page = (body["page"] as? String).flatMap { URL(string: $0) }
            if let p = page, d.recherche != signature(p) {
                d.ads = [:]
                d.recherche = signature(p)
            }
            for a in ads {
                d.ads[a.id] = a
                if d.favoris[a.id] != nil { d.favoris[a.id] = a }
            }
            data = d
            if attendue > 0, let p = page, numero(p) == attendue {
                if attendue < derniere && !ads.isEmpty {
                    let suivante = attendue + 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        if self.attendue == suivante - 1 { self.charger(suivante) }
                    }
                } else {
                    attendue = 0
                    statut = "Terminé : \(data.ads.count) annonces"
                }
            }
        }
        if let id = body["id"] as? String, let r = body["reponse"] as? String {
            let v = data.ads[id]?.vendeur ?? ""
            data.reponses[v.isEmpty ? id : v] = r
        }
    }

    func reponse(_ a: Ad) -> String? { data.reponses[a.vendeur.isEmpty ? a.id : a.vendeur] }
}
