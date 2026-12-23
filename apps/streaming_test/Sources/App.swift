import SwiftUI
import UIKit

@main
struct StreamingTestApp: App {
    var body: some Scene { WindowGroup { SearchView() } }
}

// MARK: - Modèles

struct Show: Decodable, Identifiable {
    let id: String
    let title: String
    let showType: String
    let releaseYear: Int?
    let firstAirYear: Int?
    let imageSet: ImageSet?
    let streamingOptions: [String: [Option]]?
    let seasons: [Season]?
}
struct ImageSet: Decodable { let verticalPoster: Poster? }
struct Poster: Decodable { let w240: String? }
struct Season: Decodable { let title: String?; let episodes: [Episode]? }
struct Episode: Decodable { let title: String?; let streamingOptions: [String: [Option]]? }
struct Service: Decodable { let id: String; let name: String }
struct Option: Decodable {
    let service: Service
    let type: String
    let link: String
    let videoLink: String?
}

// MARK: - API

enum API {
    static func search(_ title: String, key: String) async throws -> [Show] {
        var c = URLComponents(string: "https://api.movieofthenight.com/v4/shows/search/title")!
        c.queryItems = [
            .init(name: "title", value: title),
            .init(name: "country", value: "fr"),
            .init(name: "series_granularity", value: "episode")
        ]
        var r = URLRequest(url: c.url!)
        r.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "X-API-Key")
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw NSError(domain: "API", code: code,
                          userInfo: [NSLocalizedDescriptionKey: "Erreur API \(code) (clé ou quota ?)"])
        }
        return try JSONDecoder().decode([Show].self, from: data)
    }
}

// MARK: - Ouverture dans l'app uniquement

@MainActor
func openInApp(_ link: String) async -> Bool {
    guard let url = URL(string: link) else { return false }
    if await UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { return true }
    let host = url.host ?? ""
    var scheme: String?
    if host.contains("netflix") { scheme = "nflx" }
    if host.contains("paramountplus") { scheme = "pplus" }
    if let s = scheme, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
        c.scheme = s
        if let u = c.url { return await UIApplication.shared.open(u) }
    }
    return false
}

// MARK: - Écrans

struct SearchView: View {
    @AppStorage("apiKey") private var key = ""
    @State private var query = ""
    @State private var shows: [Show] = []
    @State private var message = ""
    @State private var loading = false

    var body: some View {
        NavigationStack {
            List {
                Section("Clé Streaming Availability") {
                    SecureField("motn-key-…", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    TextField("Film ou série, puis Entrée", text: $query)
                        .submitLabel(.search)
                        .onSubmit { Task { await run() } }
                    if loading { ProgressView() }
                    if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                }
                ForEach(shows) { show in
                    NavigationLink {
                        DetailView(show: show)
                    } label: {
                        HStack {
                            AsyncImage(url: URL(string: show.imageSet?.verticalPoster?.w240 ?? "")) {
                                $0.resizable().scaledToFit()
                            } placeholder: { Color.gray.opacity(0.2) }
                            .frame(width: 46, height: 68)
                            VStack(alignment: .leading) {
                                Text(show.title)
                                Text("\(show.showType == "movie" ? "Film" : "Série") \((show.releaseYear ?? show.firstAirYear).map(String.init) ?? "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Streaming Test")
        }
    }

    func run() async {
        guard !key.isEmpty, !query.isEmpty else { message = "Il faut la clé et un titre."; return }
        loading = true; message = ""
        do {
            shows = try await API.search(query, key: key)
            if shows.isEmpty { message = "Aucun résultat." }
        } catch { message = error.localizedDescription }
        loading = false
    }
}

struct DetailView: View {
    let show: Show

    var body: some View {
        List {
            Section(show.showType == "movie" ? "Film" : "Série entière") {
                OptionButtons(options: show.streamingOptions?["fr"] ?? [])
            }
            ForEach(Array((show.seasons ?? []).enumerated()), id: \.offset) { i, season in
                NavigationLink(season.title ?? "Saison \(i + 1)") {
                    List {
                        ForEach(Array((season.episodes ?? []).enumerated()), id: \.offset) { j, ep in
                            Section("\(j + 1). \(ep.title ?? "")") {
                                OptionButtons(options: ep.streamingOptions?["fr"] ?? [])
                            }
                        }
                    }
                    .navigationTitle(season.title ?? "")
                }
            }
        }
        .navigationTitle(show.title)
    }
}

struct OptionButtons: View {
    let options: [Option]
    @State private var failed: String?

    var body: some View {
        if options.isEmpty { Text("Pas de lien en France").foregroundStyle(.secondary) }
        ForEach(Array(options.enumerated()), id: \.offset) { _, o in
            VStack(alignment: .leading, spacing: 6) {
                Text("\(o.service.name) · \(label(o.type))").bold()
                HStack {
                    Button("Ouvrir la fiche") { go(o.link) }
                    if let v = o.videoLink { Button("Lancer la vidéo") { go(v) } }
                }
                .buttonStyle(.borderedProminent)
                Text(o.link).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .alert("L’application n’a pas accepté le lien", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } })) {
            Button("Ouvrir dans Safari") {
                if let f = failed, let u = URL(string: f) { UIApplication.shared.open(u) }
            }
            Button("Fermer", role: .cancel) {}
        } message: { Text(failed ?? "") }
    }

    func go(_ link: String) {
        Task { if await !openInApp(link) { failed = link } }
    }

    func label(_ t: String) -> String {
        ["subscription": "abonnement", "rent": "location", "buy": "achat", "addon": "option", "free": "gratuit"][t] ?? t
    }
}
