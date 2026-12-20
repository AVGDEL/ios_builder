import SwiftUI

private let bgTop = Color(hex: 0x0B0B12)
private let bgBottom = Color(hex: 0x1A0A24)
private let accent = Color(hex: 0xE5242C)

// MARK: - Racine

struct RootView: View {
    @StateObject private var scraper = Scraper()
    @StateObject private var web = WebModel()
    @State private var playing: Match?
    @State private var showAccount = false
    @State private var showReport = false

    var body: some View {
        ZStack {
            // Lecteur de données invisible (session Betclic)
            WebContainer(webView: scraper.webView)
                .frame(width: 390, height: 844)
                .opacity(0.01)
                .allowsHitTesting(false)

            HomeView(scraper: scraper,
                     play: { m in
                         web.playMatch(m.id)
                         playing = m
                     },
                     account: {
                         web.load("/")
                         showAccount = true
                     },
                     report: { showReport = true })
        }
        .fullScreenCover(item: $playing, onDismiss: { web.stop() }) { m in
            PlayerScreen(model: web, match: m, close: { playing = nil })
        }
        .sheet(isPresented: $showAccount, onDismiss: {
            web.stop()
            Task { await scraper.refresh() }
        }) {
            AccountScreen(model: web, close: { showAccount = false })
        }
        .sheet(isPresented: $showReport) {
            ReportScreen(text: scraper.report + "\n== Lecteur (dernier match ouvert) ==\n" + web.log)
        }
        .task { await scraper.refresh() }
    }
}

// MARK: - Accueil

struct HomeView: View {
    @ObservedObject var scraper: Scraper
    let play: (Match) -> Void
    let account: () -> Void
    let report: () -> Void
    @State private var tvOnly = true

    // Tous les matchs, sans doublon (on garde la version avec image).
    var allMatches: [Match] {
        var out: [Match] = []
        for m in scraper.rails.flatMap({ $0.matches }) {
            if let i = out.firstIndex(where: { $0.id == m.id }) {
                if out[i].image == nil && m.image != nil { out[i] = m }
            } else {
                out.append(m)
            }
        }
        return out
    }

    var anyTV: Bool { allMatches.contains { $0.hasTV } }
    var filtering: Bool { tvOnly && anyTV }
    func visible(_ ms: [Match]) -> [Match] { filtering ? ms.filter { $0.hasTV } : ms }
    func byInterest(_ ms: [Match]) -> [Match] { ms.sorted { $0.interest > $1.interest } }

    var upcoming: [Match] { byInterest(visible(allMatches).filter { !$0.isLive }) }
    var live: [Match] { byInterest(visible(allMatches).filter { $0.isLive }) }

    var hero: Match? {
        upcoming.first(where: { $0.image != nil }) ?? upcoming.first ?? live.first
    }

    var highlights: [Match] {
        let pool = upcoming.filter { $0.id != hero?.id }
        let withImg = pool.filter { $0.image != nil }
        return Array((withImg.count >= 3 ? withImg : pool).prefix(10))
    }

    var sportRails: [Rail] {
        scraper.rails
            .filter { $0.channel.id != "live" }
            .map { Rail(channel: $0.channel, matches: byInterest(visible($0.matches).filter { !$0.isLive })) }
            .filter { !$0.matches.isEmpty }
            .sorted { ($0.matches.first?.interest ?? 0) > ($1.matches.first?.interest ?? 0) }
    }

    var hasAny: Bool { !allMatches.isEmpty }

    var body: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    header

                    if let h = hero {
                        Button { play(h) } label: { FeaturedCard(match: h) }.buttonStyle(.plain)
                    }

                    if scraper.isRefreshing && !hasAny {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Chargement des matchs…").foregroundColor(.white.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 30)
                    }

                    if !highlights.isEmpty {
                        RailView(title: "⭐  À ne pas rater",
                                 colors: [Color(hex: 0x6D1B7B), Color(hex: 0x1B1040)],
                                 matches: highlights, play: play)
                    }

                    ForEach(sportRails) { rail in
                        RailView(title: "\(rail.channel.emoji)  \(rail.channel.name)",
                                 colors: rail.channel.colors, matches: rail.matches, play: play)
                    }

                    if !live.isEmpty {
                        RailView(title: "🔴  En direct · \(live.count)", colors: Channel.live.colors,
                                 matches: live, play: play, compact: true)
                    } else if hasAny {
                        Text("Aucun match Betclic TV en direct pour l'instant.")
                            .font(.system(size: 13)).foregroundColor(.white.opacity(0.5))
                    }

                    if !scraper.isRefreshing && !hasAny { emptyState }
                    if tvOnly && !anyTV && hasAny {
                        Text("Détection Betclic TV indisponible : tous les matchs sont affichés.")
                            .font(.system(size: 12)).foregroundColor(.white.opacity(0.5))
                    }
                    Text("Application non officielle, non affiliée à Betclic.")
                        .font(.system(size: 11)).foregroundColor(.white.opacity(0.35))
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
        }
    }

    var header: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Text("STADIUM").font(.system(size: 30, weight: .black, design: .rounded)).foregroundColor(.white)
                Circle().fill(accent).frame(width: 10, height: 10)
            }
            Spacer()
            Button { tvOnly.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "play.tv.fill")
                    Text("TV")
                }
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(tvOnly ? .black : .white.opacity(0.7))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(tvOnly ? Color.white : Color.white.opacity(0.15)))
            }
            Button { Task { await scraper.refresh() } } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
                    .rotationEffect(.degrees(scraper.isRefreshing ? 180 : 0))
                    .animation(.easeInOut(duration: 0.6), value: scraper.isRefreshing)
            }
            Button(action: report) {
                Image(systemName: "ladybug").font(.system(size: 18)).foregroundColor(.white.opacity(0.5))
            }
            Button(action: account) {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 30)).foregroundColor(.white.opacity(0.85))
            }
        }
    }

    var emptyState: some View {
        VStack(spacing: 12) {
            Text("📺").font(.system(size: 44))
            Text("Aucun match trouvé").font(.system(size: 18, weight: .bold, design: .rounded)).foregroundColor(.white)
            Text("Connecte-toi à ton compte (icône en haut à droite), puis actualise.")
                .font(.system(size: 13)).foregroundColor(.white.opacity(0.6)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 30)
    }
}

// MARK: - Cartes

struct Poster: View {
    let match: Match
    let colors: [Color]

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            if let url = match.image {
                AsyncImage(url: url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { Color.clear }
                }
            }
            LinearGradient(colors: [.clear, Color.black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
        }
    }
}

struct Badges: View {
    let match: Match
    var body: some View {
        HStack(spacing: 6) {
            if match.isLive {
                Text(match.minute.isEmpty ? "LIVE" : "LIVE · \(match.minute)")
                    .font(.system(size: 10, weight: .heavy)).foregroundColor(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(accent))
                if !match.score.isEmpty {
                    Text(match.score).font(.system(size: 11, weight: .heavy)).foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                }
            } else if !match.time.isEmpty {
                Text(match.time).font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.white.opacity(0.18)))
            }
            if match.hasTV {
                Image(systemName: "play.tv.fill").font(.system(size: 12)).foregroundColor(.white)
            }
        }
    }
}

struct FeaturedCard: View {
    let match: Match
    var body: some View {
        Poster(match: match, colors: [Color(hex: 0xE5242C), Color(hex: 0x1B1040)])
            .frame(height: 230)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Badges(match: match)
                    Text(match.title).font(.system(size: 26, weight: .black, design: .rounded)).foregroundColor(.white)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    if !match.comp.isEmpty {
                        Text(match.comp).font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.7))
                    }
                    HStack(spacing: 8) { Image(systemName: "play.fill"); Text(match.isLive ? "Regarder" : "Voir le match") }
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.black)
                        .padding(.horizontal, 16).padding(.vertical, 9).background(Capsule().fill(Color.white))
                }
                .padding(20)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct RailView: View {
    let title: String
    let colors: [Color]
    let matches: [Match]
    let play: (Match) -> Void
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 20, weight: .bold, design: .rounded)).foregroundColor(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(matches) { m in
                        Button { play(m) } label: {
                            Poster(match: m, colors: colors)
                                .frame(width: compact ? 210 : 250, height: compact ? 124 : 150)
                                .overlay(alignment: .topLeading) { Badges(match: m).padding(12) }
                                .overlay(alignment: .topTrailing) { if compact { Text(m.sportEmoji).font(.system(size: 18)).padding(10) } }
                                .overlay(alignment: .bottomLeading) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(m.title).font(.system(size: 16, weight: .heavy, design: .rounded))
                                            .foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading)
                                        if !m.comp.isEmpty {
                                            Text(m.comp).font(.system(size: 11, weight: .medium))
                                                .foregroundColor(.white.opacity(0.7)).lineLimit(1)
                                        }
                                    }
                                    .padding(14)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(Color.white.opacity(0.08), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Ligne "en direct"

struct LiveRow: View {
    let match: Match
    var body: some View {
        HStack(spacing: 12) {
            Poster(match: match, colors: Channel.live.colors)
                .frame(width: 96, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(match.title).font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading)
                if !match.comp.isEmpty {
                    Text(match.comp).font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.6)).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                if !match.score.isEmpty {
                    Text(match.score).font(.system(size: 17, weight: .black, design: .rounded)).foregroundColor(.white)
                }
                Text(match.minute.isEmpty ? "LIVE" : match.minute)
                    .font(.system(size: 11, weight: .heavy)).foregroundColor(accent)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

// MARK: - Lecteur plein écran (paysage)

enum Orientation {
    static func set(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene else { return }
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask), errorHandler: { _ in })
    }
}

struct PlayerScreen: View {
    @ObservedObject var model: WebModel
    let match: Match
    let close: () -> Void
    @State private var showSite = false

    var ready: Bool { model.isolated || showSite }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            WebContainer(webView: model.webView)
                .ignoresSafeArea()
                .opacity(ready ? 1 : 0)
                .allowsHitTesting(ready)

            if !ready {
                if model.searching {
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text(match.title).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(.white)
                        Text("Chargement du match…").font(.system(size: 13)).foregroundColor(.white.opacity(0.6))
                    }
                } else {
                    VStack(spacing: 14) {
                        Text("📡").font(.system(size: 36))
                        Text("Le lecteur n'a pas démarré")
                            .font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(.white)
                        HStack(spacing: 12) {
                            Button("Réessayer") { model.retry() }
                                .font(.system(size: 14, weight: .bold)).foregroundColor(.black)
                                .padding(.horizontal, 16).padding(.vertical, 9).background(Capsule().fill(Color.white))
                            Button("Page Betclic") { showSite = true }
                                .font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                                .padding(.horizontal, 16).padding(.vertical, 9)
                                .background(Capsule().fill(Color.white.opacity(0.2)))
                        }
                    }
                }
            }

            VStack {
                HStack {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                            .frame(width: 38, height: 38).background(Circle().fill(Color.black.opacity(0.55)))
                    }
                    Spacer()
                }
                Spacer()
            }
            .padding(14)
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear { Orientation.set(.landscape) }
        .onDisappear { Orientation.set(.portrait) }
    }
}

// MARK: - Compte & rapport

struct AccountScreen: View {
    @ObservedObject var model: WebModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Connexion Betclic").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                Spacer()
                Button("Terminé", action: close).font(.system(size: 15, weight: .bold))
            }
            .padding(14).background(bgTop)
            WebContainer(webView: model.webView)
        }
        .background(bgTop.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

struct ReportScreen: View {
    let text: String
    var body: some View {
        NavigationView {
            ScrollView {
                Text(text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle("Rapport")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Copier") { UIPasteboard.general.string = text }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
