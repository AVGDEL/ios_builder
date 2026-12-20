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
            ReportScreen(text: scraper.report)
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

    var featured: Match? {
        scraper.rails.first(where: { $0.channel.id == "live" })?.matches.first
    }
    var hasAny: Bool { scraper.rails.contains { !$0.matches.isEmpty } }

    var body: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if let f = featured {
                        Button { play(f) } label: { FeaturedCard(match: f) }.buttonStyle(.plain)
                    }
                    if scraper.isRefreshing && !hasAny {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Chargement des matchs…").foregroundColor(.white.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                    ForEach(scraper.rails) { rail in
                        if !rail.matches.isEmpty {
                            RailView(rail: rail, play: play)
                        }
                    }
                    if !scraper.isRefreshing && !hasAny {
                        emptyState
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
            Text("Connecte-toi à ton compte (icône en haut à droite), puis actualise. Si la liste reste vide, ouvre le rapport (🐞) et envoie-le moi.")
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
                Text("LIVE").font(.system(size: 10, weight: .heavy)).foregroundColor(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(accent))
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
                    HStack(spacing: 8) { Image(systemName: "play.fill"); Text("Regarder") }
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.black)
                        .padding(.horizontal, 16).padding(.vertical, 9).background(Capsule().fill(Color.white))
                }
                .padding(20)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct RailView: View {
    let rail: Rail
    let play: (Match) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(rail.channel.emoji)  \(rail.channel.name)")
                .font(.system(size: 20, weight: .bold, design: .rounded)).foregroundColor(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(rail.matches) { m in
                        Button { play(m) } label: {
                            Poster(match: m, colors: rail.channel.colors)
                                .frame(width: 250, height: 150)
                                .overlay(alignment: .topLeading) { Badges(match: m).padding(12) }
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

// MARK: - Lecteur du match

struct PlayerScreen: View {
    @ObservedObject var model: WebModel
    let match: Match
    let close: () -> Void
    @State private var showSite = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            WebContainer(webView: model.webView)
                .ignoresSafeArea(edges: .bottom)
                .opacity(model.playerState == .ready || showSite ? 1 : 0)
                .allowsHitTesting(model.playerState == .ready || showSite)

            if model.playerState == .loading {
                VStack(spacing: 14) {
                    ProgressView().tint(.white)
                    Text(match.title).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(.white)
                    Text("Chargement du match…").font(.system(size: 13)).foregroundColor(.white.opacity(0.6))
                }
            }
            if model.playerState == .noVideo && !showSite {
                VStack(spacing: 14) {
                    Text("📡").font(.system(size: 40))
                    Text("Pas de flux vidéo trouvé").font(.system(size: 17, weight: .bold, design: .rounded)).foregroundColor(.white)
                    Text("Ce match n'est peut-être pas diffusé, ou ton compte n'est pas éligible.")
                        .font(.system(size: 13)).foregroundColor(.white.opacity(0.6)).multilineTextAlignment(.center)
                    Button("Voir la page Betclic") { showSite = true }
                        .font(.system(size: 14, weight: .bold)).foregroundColor(.black)
                        .padding(.horizontal, 18).padding(.vertical, 10).background(Capsule().fill(Color.white))
                }
                .padding(30)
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
        .preferredColorScheme(.dark)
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
