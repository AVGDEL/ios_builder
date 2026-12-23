import SwiftUI

// MARK: - API du catalogue

struct CountryInfo: Decodable { let services: [CatalogService] }
struct CatalogService: Decodable { let id: String; let streamingOptionTypes: [String: Bool] }
struct Page: Codable { var shows: [Show]; var hasMore: Bool; var nextCursor: String? }

extension API {
    static func get<T: Decodable>(_ path: String, _ query: [String: String], key: String) async throws -> T {
        var c = URLComponents(string: "https://api.movieofthenight.com/v4/" + path)!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        // Le curseur peut contenir des « + », que URLComponents n'encode pas
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var r = URLRequest(url: c.url!)
        r.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "X-API-Key")
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let text = code == 429 ? "Quota de requêtes atteint." : "Erreur API \(code) : \(String(decoding: data.prefix(200), as: UTF8.self))"
            throw NSError(domain: "API", code: code, userInfo: [NSLocalizedDescriptionKey: text])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // Catalogues des abonnements cochés, avec les identifiants réels de la France
    static func catalogs(for wanted: Set<String>, key: String) async throws -> String {
        let saved = UserDefaults.standard.data(forKey: "countryFR")
        let info: CountryInfo
        if let d = saved, let i = try? JSONDecoder().decode(SavedCountry.self, from: d) {
            info = CountryInfo(services: i.services.map { CatalogService(id: $0.key, streamingOptionTypes: $0.value) })
        } else {
            info = try await get("countries/fr", [:], key: key)
            let s = SavedCountry(services: Dictionary(info.services.map { ($0.id, $0.streamingOptionTypes) }, uniquingKeysWith: { a, _ in a }))
            UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: "countryFR")
        }
        var out: [String] = []
        for s in info.services where wanted.contains(s.id.hasPrefix("canal") ? "canalplus" : s.id) {
            let included = ["subscription", "free"].filter { s.streamingOptionTypes[$0] == true }
            // Sans abonnement direct (option seule), on prend tout le catalogue du service
            out += included.isEmpty ? [s.id] : included.map { "\(s.id).\($0)" }
        }
        return out.sorted().joined(separator: ",")
    }
}

struct SavedCountry: Codable { let services: [String: [String: Bool]] }

// MARK: - Chargement et cache

struct Filters: Hashable {
    var type = ""
    var genre = ""
    var order = "popularity_1week"
    var services: Set<String> = []
    var id: String { [type, genre, order, services.sorted().joined(separator: ".")].joined(separator: "-") }
}

@MainActor
final class Catalogue: ObservableObject {
    @Published var page = Page(shows: [], hasMore: true, nextCursor: nil)
    @Published var error: String?
    @Published var loading = false
    private var current = ""
    private var catalogs = ""

    private func file(_ id: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("catalogue-\(id).json")
    }

    func start(_ f: Filters, key: String, force: Bool = false) async {
        if current == f.id && !force && !page.shows.isEmpty { return }
        current = f.id; catalogs = ""; error = nil; loading = false
        // Cache gardé 24 h pour économiser le quota
        let date = (try? FileManager.default.attributesOfItem(atPath: file(f.id).path))?[.modificationDate] as? Date
        if !force, let d = date, -d.timeIntervalSinceNow < 86400,
           let saved = try? JSONDecoder().decode(Page.self, from: Data(contentsOf: file(f.id))) {
            page = saved
            return
        }
        page = Page(shows: [], hasMore: true, nextCursor: nil)
        await more(f, key: key)
    }

    func more(_ f: Filters, key: String) async {
        guard !loading, page.hasMore, !key.isEmpty, current == f.id else { return }
        loading = true; error = nil
        do {
            if catalogs.isEmpty { catalogs = try await API.catalogs(for: f.services, key: key) }
            guard current == f.id else { return }
            guard !catalogs.isEmpty else {
                page.hasMore = false; loading = false; error = "Coche au moins un abonnement dans les réglages."
                return
            }
            var q = ["country": "fr", "catalogs": catalogs, "order_by": f.order, "order_direction": "desc",
                     "series_granularity": "show", "output_language": "fr"]
            if !f.type.isEmpty { q["show_type"] = f.type }
            if !f.genre.isEmpty { q["genres"] = f.genre }
            if let c = page.nextCursor { q["cursor"] = c }
            let next: Page = try await API.get("shows/search/filters", q, key: key)
            guard current == f.id else { return }
            let known = Set(page.shows.map(\.id))
            page = Page(shows: page.shows + next.shows.filter { !known.contains($0.id) }, hasMore: next.hasMore, nextCursor: next.nextCursor)
            try? JSONEncoder().encode(page).write(to: file(f.id), options: .atomic)
        } catch {
            guard current == f.id else { return }
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - Écran

struct CatalogueView: View {
    @EnvironmentObject var store: Store
    @AppStorage("apiKey") private var key = ""
    @StateObject private var model = Catalogue()
    @State private var filters = Filters()
    @State private var settings = false

    private let genres = [("", "Tous les genres"), ("action", "Action"), ("adventure", "Aventure"), ("animation", "Animation"),
                          ("comedy", "Comédie"), ("crime", "Policier"), ("documentary", "Documentaire"), ("drama", "Drame"),
                          ("family", "Famille"), ("fantasy", "Fantastique"), ("horror", "Horreur"), ("mystery", "Mystère"),
                          ("romance", "Romance"), ("scifi", "Science-fiction"), ("thriller", "Thriller")]

    private var active: Filters { var f = filters; f.services = store.lib.services; return f }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack {
                    Picker("Type", selection: $filters.type) {
                        Text("Tout").tag("")
                        Text("Films").tag("movie")
                        Text("Séries").tag("series")
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    Grid2(shows: model.page.shows)
                    if key.isEmpty {
                        Button("Ajouter ma clé") { settings = true }.buttonStyle(.borderedProminent)
                    } else if let e = model.error {
                        Text(e).foregroundStyle(.secondary).padding()
                        Button("Réessayer") { Task { await model.more(active, key: key) } }
                    } else if model.page.hasMore {
                        // Charge la suite quand on arrive en bas
                        ProgressView().padding().task(id: "\(active.id)-\(model.page.shows.count)") { let f = active; await Task { await model.more(f, key: key) }.value }
                    } else if model.page.shows.isEmpty {
                        Text("Aucun titre avec ces filtres.").foregroundStyle(.secondary).padding()
                    }
                }
            }
            .navigationTitle("Catalogue")
            .refreshable { await model.start(active, key: key, force: true) }
            .task(id: "\(active.id)-\(key)") { let f = active; await Task { await model.start(f, key: key) }.value }
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Menu {
                        Picker("Trier par", selection: $filters.order) {
                            Text("Populaires cette semaine").tag("popularity_1week")
                            Text("Populaires cette année").tag("popularity_1year")
                            Text("Plus récents").tag("release_date")
                            Text("Mieux notés").tag("rating")
                        }
                        Picker("Genre", selection: $filters.genre) {
                            ForEach(genres, id: \.0) { g in Text(g.1).tag(g.0) }
                        }
                        .pickerStyle(.menu)
                    } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
                    Button { settings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $settings) { SettingsView() }
        }
    }
}
