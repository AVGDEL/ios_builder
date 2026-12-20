import SwiftUI

private let bgTop = Color(hex: 0x0B0B12)
private let bgBottom = Color(hex: 0x1A0A24)
private let accent = Color(hex: 0xE5242C)

// MARK: - Racine

struct RootView: View {
    @StateObject private var model = WebModel()
    @State private var current: Channel?

    var body: some View {
        ZStack {
            HomeView(open: open)
            if let ch = current {
                BrowserScreen(model: model, current: ch, select: open, close: close)
                    .transition(.move(edge: .trailing))
                    .zIndex(1)
            }
        }
    }

    func open(_ ch: Channel) {
        model.load(ch.path)
        withAnimation(.easeInOut(duration: 0.25)) { current = ch }
    }

    func close() {
        withAnimation(.easeInOut(duration: 0.25)) { current = nil }
    }
}

// MARK: - Accueil style "chaînes"

struct HomeView: View {
    let open: (Channel) -> Void

    var body: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    Hero { open(Channel.live) }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Les chaînes")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                            ForEach(Channel.grid) { ch in
                                Button { open(ch) } label: { ChannelCard(ch: ch) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    Button { open(Channel.home) } label: {
                        HStack(spacing: 14) {
                            Text(Channel.home.emoji).font(.system(size: 30))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mon compte").font(.system(size: 17, weight: .bold, design: .rounded))
                                Text("Connexion et accueil du site").font(.system(size: 13)).opacity(0.7)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").opacity(0.6)
                        }
                        .foregroundColor(.white)
                        .padding(18)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)

                    Text("Application non officielle, non affiliée à Betclic. La connexion se fait directement sur betclic.fr.")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.4))
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
        }
    }

    var header: some View {
        HStack {
            HStack(spacing: 8) {
                Text("STADIUM")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                Circle().fill(accent).frame(width: 10, height: 10)
            }
            Spacer()
            Button { open(Channel.home) } label: {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 30))
                    .foregroundColor(.white.opacity(0.85))
            }
        }
    }
}

struct Hero: View {
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xE5242C), Color(hex: 0x6D1B7B), Color(hex: 0x1B1040)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(height: 230)
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Color.white.opacity(0.08)).frame(width: 200, height: 200).offset(x: 60, y: -60)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Circle().fill(Color.white).frame(width: 8, height: 8)
                                .scaleEffect(pulse ? 1.4 : 0.8)
                            Text("EN DIRECT").font(.system(size: 12, weight: .heavy)).foregroundColor(.white)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.35)))

                        Text("Tous les matchs\nen direct")
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .foregroundColor(.white)

                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                            Text("Regarder")
                        }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Capsule().fill(Color.white))
                    }
                    .padding(22)
                }
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.plain)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

struct ChannelCard: View {
    let ch: Channel

    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LinearGradient(colors: ch.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(height: 118)
            .overlay(alignment: .topTrailing) {
                Text(ch.emoji).font(.system(size: 58)).opacity(0.3).padding(8)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ch.name.uppercased()).font(.system(size: 19, weight: .heavy, design: .rounded))
                    Text(ch.subtitle).font(.system(size: 12, weight: .medium)).opacity(0.8)
                }
                .foregroundColor(.white)
                .padding(16)
            }
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - Navigateur

struct BrowserScreen: View {
    @ObservedObject var model: WebModel
    let current: Channel
    let select: (Channel) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Channel.all) { ch in
                            Button { select(ch) } label: {
                                Text("\(ch.emoji) \(ch.name)")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(ch.id == current.id ? .black : .white)
                                    .padding(.horizontal, 14).padding(.vertical, 9)
                                    .background(Capsule().fill(ch.id == current.id ? Color.white : Color.white.opacity(0.12)))
                            }
                        }
                    }
                }
                Button { model.webView.reload() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(bgTop)

            ZStack(alignment: .top) {
                WebContainer(webView: model.webView)
                if model.isLoading {
                    ProgressView().progressViewStyle(.linear).tint(accent)
                }
            }
        }
        .background(bgTop.ignoresSafeArea())
    }
}
