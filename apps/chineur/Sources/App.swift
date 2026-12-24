import SwiftUI
import WebKit

@main
struct ChineurApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            TabView(selection: $store.onglet) {
                Recherche(store: store).tabItem { Label("Leboncoin", systemImage: "magnifyingglass") }.tag(0)
                Classement(store: store).tabItem { Label("Classement", systemImage: "list.number") }.tag(1)
                Favoris(store: store).tabItem { Label("Favoris", systemImage: "star") }.tag(2)
            }
        }
    }
}

struct WebView: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

struct Recherche: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(spacing: 0) {
            WebView(view: store.web)
            if let s = store.statut { Text(s).font(.caption).padding(.top, 6) }
            HStack {
                Button { store.web.goBack() } label: { Image(systemName: "chevron.left") }
                Spacer()
                Button("Analyser la page") { store.web.reload() }
                Button("Analyser 3 pages") { store.analyserTrois() }.buttonStyle(.borderedProminent)
                Spacer()
                Button { store.ouvrir("https://www.leboncoin.fr/") } label: { Image(systemName: "house") }
            }.padding(10)
        }
    }
}

struct Ligne: View {
    @ObservedObject var store: Store
    let a: Ad
    var alerte = false
    var body: some View {
        Button { store.ouvrir(a.url) } label: {
            HStack(alignment: .top) {
                AsyncImage(url: URL(string: a.image)) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                    .frame(width: 70, height: 70).clipped().cornerRadius(8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.prix, format: .currency(code: "EUR")).font(.headline)
                    Text(a.titre).lineLimit(2)
                    Text("\(a.jours) j · \(a.ville) · \(a.livraison ? "livraison" : "sans livraison")").font(.caption).foregroundColor(.secondary)
                    Text(store.reponse(a) ?? "Réponse inconnue").font(.caption).foregroundColor(.secondary)
                    if alerte { Text("Prix anormalement bas : méfiance").font(.caption).foregroundColor(.orange) }
                }
            }
        }
        .foregroundColor(.primary)
        .swipeActions(edge: .leading) {
            Button(store.data.favoris[a.id] == nil ? "Favori" : "Retirer") {
                store.data.favoris[a.id] = store.data.favoris[a.id] == nil ? a : nil
            }.tint(.yellow)
        }
    }
}

struct Classement: View {
    @ObservedObject var store: Store
    @AppStorage("mode") var mode = 0
    @AppStorage("tri") var tri = 0
    @AppStorage("age") var age = 60
    @AppStorage("min") var mini = ""
    @AppStorage("max") var maxi = ""
    @AppStorage("requis") var requis = ""
    @AppStorage("exclus") var exclus = "hs, pour pièces, cassé, boîte vide, recherche"

    func mots(_ s: String) -> [String] {
        s.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var resultats: (liste: [Ad], seuil: Double) {
        let l = store.data.ads.values.filter { a in
            let t = a.titre.lowercased()
            return !store.data.masques.contains(a.id) && a.jours <= age
                && a.prix >= (Double(mini) ?? 0) && a.prix <= (Double(maxi) ?? .infinity)
                && mots(requis).allSatisfy { t.contains($0) }
                && !mots(exclus).contains { t.contains($0) }
                && (mode == 0 || a.livraison == (mode == 1))
        }
        let prix = l.map(\.prix).sorted()
        let med = prix.isEmpty ? 1 : prix[prix.count / 2]
        func score(_ a: Ad) -> Double {
            var s = a.prix / med + 0.4 * Double(a.jours) / Double(age)
            if a.prix < med * 0.4 { s += 0.6 }
            if let r = store.reponse(a) { s += r.contains("jour") ? 0.2 : -0.1 }
            return s
        }
        let t = l.sorted { x, y in
            tri == 1 ? x.prix < y.prix : tri == 2 ? x.jours < y.jours : score(x) < score(y)
        }
        return (t, med * 0.4)
    }

    var body: some View {
        let r = resultats
        NavigationStack {
            List {
                DisclosureGroup("Filtres") {
                    Picker("Remise", selection: $mode) {
                        Text("Tout").tag(0); Text("Livraison").tag(1); Text("Sans livraison").tag(2)
                    }.pickerStyle(.segmented)
                    Stepper("Âge max : \(age) j", value: $age, in: 5...730, step: 5)
                    TextField("Prix minimum", text: $mini).keyboardType(.numberPad)
                    TextField("Prix maximum", text: $maxi).keyboardType(.numberPad)
                    TextField("Mots obligatoires (virgules)", text: $requis)
                    TextField("Mots exclus (virgules)", text: $exclus)
                    Button("Réafficher les annonces masquées") { store.data.masques = [] }
                }
                Picker("Tri", selection: $tri) {
                    Text("Intérêt").tag(0); Text("Prix").tag(1); Text("Récent").tag(2)
                }.pickerStyle(.segmented)
                if r.liste.isEmpty {
                    Text("Lancez une recherche dans l’onglet Leboncoin, puis touchez « Analyser la page ». Sinon, élargissez les filtres.")
                }
                ForEach(r.liste) { a in
                    Ligne(store: store, a: a, alerte: a.prix < r.seuil)
                        .swipeActions { Button("Masquer", role: .destructive) { store.data.masques.insert(a.id) } }
                }
            }
            .navigationTitle("\(r.liste.count) annonces")
            .toolbar { Button("Nouvelle recherche") { store.data.ads = [:]; store.ouvrir("https://www.leboncoin.fr/") } }
        }
    }
}

struct Favoris: View {
    @ObservedObject var store: Store
    var body: some View {
        NavigationStack {
            List {
                if store.data.favoris.isEmpty { Text("Glissez une annonce vers la droite pour la garder ici.") }
                ForEach(store.data.favoris.values.sorted { $0.prix < $1.prix }) { Ligne(store: store, a: $0) }
            }.navigationTitle("Favoris")
        }
    }
}
