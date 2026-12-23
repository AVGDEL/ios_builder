import SwiftUI
import UIKit

@main
struct StreamingTestApp: App {
    var body: some Scene { WindowGroup { RootView().environmentObject(Store()).preferredColorScheme(.dark) } }
}

// MARK: - Modèles

struct Show: Codable, Identifiable {
    let id: String
    let title: String
    let showType: String
    let releaseYear: Int?
    let firstAirYear: Int?
    let imageSet: ImageSet?
    let streamingOptions: [String: [Option]]?
    let seasons: [Season]?
}
struct ImageSet: Codable { let verticalPoster: Poster? }
struct Poster: Codable { let w240: String? }
struct Season: Codable { let title: String?; let episodes: [Episode]? }
struct Episode: Codable { let title: String?; let streamingOptions: [String: [Option]]? }
struct Service: Codable { let id: String; let name: String }
struct Option: Codable {
    let service: Service
    let type: String
    let link: String
    let videoLink: String?
}

// MARK: - API

enum API {
    static func show(_ id: String, key: String) async throws -> Show {
        var r = URLRequest(url: URL(string: "https://api.movieofthenight.com/v4/shows/\(id)?country=fr&series_granularity=episode&output_language=fr")!)
        r.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "X-API-Key")
        let (data, _) = try await URLSession.shared.data(for: r)
        return try JSONDecoder().decode(Show.self, from: data)
    }

    static func search(_ title: String, key: String) async throws -> [Show] {
        var c = URLComponents(string: "https://api.movieofthenight.com/v4/shows/search/title")!
        c.queryItems = [
            .init(name: "title", value: title),
            .init(name: "country", value: "fr"),
            .init(name: "series_granularity", value: "episode"),
            .init(name: "output_language", value: "fr")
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

// MARK: - Données enregistrées

struct Playlist: Codable, Identifiable { var id = UUID(); var name: String; var ids: [String] = [] }

struct Library: Codable {
    var shows: [String: Show] = [:]
    var lists = [Playlist(name: "À voir"), Playlist(name: "Favoris")]
    var purchases: [String] = []
    var watched: Set<String> = []
    var services: Set<String> = ["netflix", "prime", "canalplus", "paramount"]
}

@MainActor
final class Store: ObservableObject {
    private static let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("library.json")
    @Published var lib: Library { didSet { try? JSONEncoder().encode(lib).write(to: Self.file, options: .atomic) } }
    init() {
        lib = (try? JSONDecoder().decode(Library.self, from: Data(contentsOf: Self.file))) ?? Library()
    }
    func toggle(_ show: Show, list i: Int) {
        lib.shows[show.id] = show
        if let j = lib.lists[i].ids.firstIndex(of: show.id) { lib.lists[i].ids.remove(at: j) }
        else { lib.lists[i].ids.append(show.id) }
    }
    func togglePurchase(_ show: Show) {
        lib.shows[show.id] = show
        if let j = lib.purchases.firstIndex(of: show.id) { lib.purchases.remove(at: j) }
        else { lib.purchases.append(show.id) }
    }
}

// MARK: - Écrans

let allServices = [("netflix", "Netflix"), ("prime", "Prime Video"), ("canalplus", "Canal+"), ("paramount", "Paramount+"),
                   ("disney", "Disney+"), ("hbo", "HBO Max"), ("apple", "Apple TV")]

struct RootView: View {
    var body: some View {
        TabView {
            CatalogueView().tabItem { Label("Catalogue", systemImage: "square.grid.2x2") }
            SearchView().tabItem { Label("Recherche", systemImage: "magnifyingglass") }
            ListsView().tabItem { Label("Listes", systemImage: "rectangle.stack") }
            PurchasesView().tabItem { Label("Achats", systemImage: "bag") }
        }
    }
}

struct Poster2: View {
    let show: Show
    var body: some View {
        Color.gray.opacity(0.2).aspectRatio(2/3, contentMode: .fit)
            .overlay {
                AsyncImage(url: URL(string: show.imageSet?.verticalPoster?.w240 ?? "")) { $0.resizable().scaledToFill() }
                    placeholder: { Text(show.title).font(.caption).padding(4) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct Grid2: View {
    let shows: [Show]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 16) {
            ForEach(shows) { show in
                NavigationLink { DetailView(show: show) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Poster2(show: show)
                        Text(show.title).font(.caption).lineLimit(1).foregroundStyle(.primary)
                    }
                }
            }
        }
        .padding()
    }
}

struct SearchView: View {
    @AppStorage("apiKey") private var key = ""
    @State private var query = ""
    @State private var shows: [Show] = []
    @State private var message = "Cherche un film ou une série."
    @State private var loading = false
    @State private var settings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if loading { ProgressView().padding() }
                else if shows.isEmpty { Text(message).foregroundStyle(.secondary).padding() }
                Grid2(shows: shows)
            }
            .navigationTitle("Mes Films")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Film ou série")
            .onSubmit(of: .search) { Task { await run() } }
            .toolbar { Button { settings = true } label: { Image(systemName: "gearshape") } }
            .sheet(isPresented: $settings) { SettingsView() }
        }
    }

    func run() async {
        guard !key.isEmpty else { message = "Ajoute ta clé dans les réglages (roue dentée)."; settings = true; return }
        loading = true
        do {
            shows = try await API.search(query, key: key)
            message = "Aucun résultat."
        } catch { shows = []; message = error.localizedDescription }
        loading = false
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("apiKey") private var key = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("Mes abonnements") {
                    ForEach(allServices, id: \.0) { id, name in
                        Toggle(name, isOn: Binding(
                            get: { store.lib.services.contains(id) },
                            set: { if $0 { store.lib.services.insert(id) } else { store.lib.services.remove(id) } }))
                    }
                }
                Section("Clé Streaming Availability") {
                    SecureField("motn-key-…", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            .navigationTitle("Réglages")
            .toolbar { Button("OK") { dismiss() } }
        }
    }
}

struct ListsView: View {
    @EnvironmentObject var store: Store
    @State private var adding = false
    @State private var name = ""
    var body: some View {
        NavigationStack {
            List {
                ForEach(store.lib.lists) { l in
                    NavigationLink { PlaylistView(id: l.id) } label: { LabeledContent(l.name, value: "\(l.ids.count)") }
                }
                .onDelete { store.lib.lists.remove(atOffsets: $0) }
            }
            .navigationTitle("Listes")
            .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
            .alert("Nouvelle liste", isPresented: $adding) {
                TextField("Nom", text: $name)
                Button("Créer") { if !name.isEmpty { store.lib.lists.append(Playlist(name: name)) }; name = "" }
                Button("Annuler", role: .cancel) { name = "" }
            }
        }
    }
}

struct PlaylistView: View {
    @EnvironmentObject var store: Store
    let id: UUID
    var body: some View {
        if let i = store.lib.lists.firstIndex(where: { $0.id == id }) {
            List {
                ForEach(store.lib.lists[i].ids, id: \.self) { sid in
                    if let show = store.lib.shows[sid] {
                        NavigationLink { DetailView(show: show) } label: {
                            HStack { Poster2(show: show).frame(width: 46); Text(show.title) }
                        }
                    }
                }
                .onDelete { store.lib.lists[i].ids.remove(atOffsets: $0) }
                .onMove { store.lib.lists[i].ids.move(fromOffsets: $0, toOffset: $1) }
            }
            .navigationTitle(store.lib.lists[i].name)
            .toolbar { EditButton() }
        }
    }
}

struct PurchasesView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            ScrollView {
                if store.lib.purchases.isEmpty {
                    Text("Cherche un titre, puis touche « Acheté sur iTunes ».").foregroundStyle(.secondary).padding()
                }
                Grid2(shows: store.lib.purchases.compactMap { store.lib.shows[$0] })
            }
            .navigationTitle("Achats iTunes")
        }
    }
}

struct DetailView: View {
    @EnvironmentObject var store: Store
    @AppStorage("apiKey") private var key = ""
    @State var show: Show
    @State private var season = 0

    var bought: Bool { store.lib.purchases.contains(show.id) }

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    Poster2(show: show).frame(width: 120)
                    VStack(alignment: .leading, spacing: 10) {
                        Text((show.releaseYear ?? show.firstAirYear).map(String.init) ?? "").foregroundStyle(.secondary)
                        Menu {
                            ForEach(Array(store.lib.lists.enumerated()), id: \.element.id) { i, l in
                                Button { store.toggle(show, list: i) } label: {
                                    Label(l.name, systemImage: l.ids.contains(show.id) ? "checkmark" : "plus")
                                }
                            }
                        } label: { Label("Ajouter à une liste", systemImage: "text.badge.plus") }
                        Button { store.togglePurchase(show) } label: {
                            Label("Acheté sur iTunes", systemImage: bought ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
            if bought {
                Section("Mon achat") {
                    Button("▶︎ Ouvrir dans Apple TV") {
                        let term = show.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
                        let link = show.streamingOptions?["fr"]?.first { $0.service.id == "apple" }?.link
                            ?? "https://tv.apple.com/fr/search?term=\(term)"
                        if let u = URL(string: link) { UIApplication.shared.open(u) }
                    }
                }
            }
            if show.showType == "movie" {
                Section("Regarder") { WatchRows(options: show.streamingOptions?["fr"] ?? []) }
            } else if let seasons = show.seasons, !seasons.isEmpty {
                Picker("Saison", selection: $season) {
                    ForEach(seasons.indices, id: \.self) { Text(seasons[$0].title ?? "Saison \($0 + 1)").tag($0) }
                }
                ForEach(Array((seasons[min(season, seasons.count - 1)].episodes ?? []).enumerated()), id: \.offset) { j, ep in
                    let tag = "\(show.id)-\(season)-\(j)"
                    Section {
                        Button {
                            if store.lib.watched.contains(tag) { store.lib.watched.remove(tag) } else { store.lib.watched.insert(tag) }
                        } label: {
                            Label("\(j + 1). \(ep.title ?? "")", systemImage: store.lib.watched.contains(tag) ? "checkmark.circle.fill" : "circle")
                        }
                        .foregroundStyle(.primary)
                        WatchRows(options: ep.streamingOptions?["fr"] ?? [])
                    }
                }
            }
        }
        .navigationTitle(show.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard show.showType == "series", show.seasons?.isEmpty ?? true else { return }
            if let s = try? await API.show(show.id, key: key) {
                show = s
                if store.lib.shows[s.id] != nil { store.lib.shows[s.id] = s }
            }
        }
        .refreshable {
            if let s = try? await API.show(show.id, key: key) {
                show = s
                if store.lib.shows[s.id] != nil { store.lib.shows[s.id] = s }
            }
        }
    }
}

struct WatchRows: View {
    @EnvironmentObject var store: Store
    let options: [Option]
    @State private var all = false
    @State private var failed: String?

    // Une ligne par service : abonnement ou gratuit avant location et achat
    var rows: [Option] {
        let rank = ["subscription": 0, "free": 1, "addon": 2, "rent": 3, "buy": 4]
        var seen = Set<String>()
        return options.sorted { rank[$0.type, default: 5] < rank[$1.type, default: 5] }
            .filter { (all || store.lib.services.contains($0.service.id.hasPrefix("canal") ? "canalplus" : $0.service.id)) && seen.insert($0.service.id).inserted }
    }

    var body: some View {
        ForEach(rows, id: \.link) { o in
            HStack {
                VStack(alignment: .leading) {
                    Text(o.service.name).bold()
                    Text(["subscription": "Abonnement", "rent": "Location", "buy": "Achat", "addon": "Option", "free": "Gratuit"][o.type] ?? o.type)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { go(o.link) } label: { Image(systemName: "info.circle").font(.title2) }
                Button { go(o.videoLink ?? o.link) } label: { Image(systemName: "play.circle.fill").font(.largeTitle) }
            }
            .buttonStyle(.borderless)
            .alert("L’application n’a pas accepté le lien", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } })) {
                Button("Ouvrir dans Safari") { if let f = failed, let u = URL(string: f) { UIApplication.shared.open(u) } }
                Button("Fermer", role: .cancel) {}
            }
        }
        if !all {
            Button(rows.isEmpty ? "Rien sur tes abonnements · voir tout" : "Voir les autres services") { all = true }
                .font(.caption).buttonStyle(.borderless)
        } else if rows.isEmpty { Text("Pas de lien en France").foregroundStyle(.secondary) }
    }

    func go(_ link: String) { Task { if await !openInApp(link) { failed = link } } }
}
