import SwiftUI
import PhotosUI

enum Orientation {
    static func set(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene else { return }
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask), errorHandler: { _ in })
    }
}

struct RootView: View {
    @StateObject private var store = Store()

    var body: some View {
        switch store.phase {
        case .home:
            HomeView(store: store)
        case .working(let msg, let f):
            WorkingView(message: msg, progress: f)
        case .ready:
            ViewerView(store: store)
        }
    }
}

// MARK: - Accueil

struct HomeView: View {
    @ObservedObject var store: Store
    @State private var picked: [PhotosPickerItem] = []

    var body: some View {
        ZStack {
            LinearGradient(colors: [navy, Color(red: 0.05, green: 0.28, blue: 0.3)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                Text("📖").font(.system(size: 76))
                Text("Carnet").font(.system(size: 44, weight: .black, design: .rounded)).foregroundColor(.white)
                Text("Choisis les photos d'un voyage. Le livre se crée tout seul : jours, lieux, cartes, stats et mise en page.")
                    .font(.system(size: 16)).foregroundColor(.white.opacity(0.75))
                    .multilineTextAlignment(.center).padding(.horizontal, 36)

                PhotosPicker(selection: $picked, maxSelectionCount: 400, matching: .images, photoLibrary: .shared()) {
                    Label("Choisir les photos", systemImage: "photo.on.rectangle.angled")
                        .font(.system(size: 18, weight: .bold)).foregroundColor(navy)
                        .padding(.horizontal, 28).padding(.vertical, 15)
                        .background(Capsule().fill(Color.white))
                }
                .padding(.top, 10)

                if let e = store.error {
                    Text(e).font(.system(size: 14)).foregroundColor(.orange)
                }
                Spacer()
                Text("Les photos doivent contenir leur date et leur lieu (réglages Appareil photo > Lieux).")
                    .font(.system(size: 12)).foregroundColor(.white.opacity(0.45))
                    .multilineTextAlignment(.center).padding(.horizontal, 40).padding(.bottom, 20)
            }
        }
        .onChange(of: picked) { items in
            guard !items.isEmpty else { return }
            Task {
                await store.create(from: items)
                picked = []
            }
        }
    }
}

struct WorkingView: View {
    let message: String
    let progress: Double

    var body: some View {
        ZStack {
            navy.ignoresSafeArea()
            VStack(spacing: 18) {
                Text("✈️").font(.system(size: 56))
                Text("Création du livre…").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundColor(.white)
                ProgressView(value: min(max(progress, 0), 1)).tint(teal).frame(width: 240)
                Text(message).font(.system(size: 14)).foregroundColor(.white.opacity(0.7))
            }
        }
    }
}

// MARK: - Lecteur du livre

struct ViewerView: View {
    @ObservedObject var store: Store
    @State private var index = 0
    @State private var showEdit = false
    @State private var zoom = false
    @State private var exporting = false
    @State private var share: ShareItem?

    func roundIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 16, weight: .bold)).foregroundColor(.white)
            .frame(width: 42, height: 42).background(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1.5))
    }

    func go(_ i: Int) {
        withAnimation { index = max(0, min(store.pages.count - 1, i)) }
    }

    var body: some View {
        ZStack {
            navy.ignoresSafeArea()
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    Button { store.reset() } label: { roundIcon("chevron.left") }
                    Spacer()
                    Text(store.trip?.title ?? "").font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(.white).lineLimit(1)
                    Spacer()
                    Button { showEdit = true } label: { roundIcon("pencil") }
                    Button { runExport() } label: { roundIcon("square.and.arrow.up") }
                }
                .padding(.horizontal, 16).padding(.top, 6)

                if let trip = store.trip {
                    TabView(selection: $index) {
                        ForEach(Array(store.pages.enumerated()), id: \.element.id) { i, p in
                            FittedPage(page: p, trip: trip)
                                .shadow(color: .black.opacity(0.4), radius: 10)
                                .padding(.horizontal, 12)
                                .tag(i)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }

                Text("\(index + 1) / \(store.pages.count)")
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(.white.opacity(0.7))

                HStack(spacing: 18) {
                    Button { go(0) } label: { roundIcon("backward.end.fill") }
                    Button { go(index - 1) } label: { roundIcon("chevron.left") }
                    Button { zoom = true } label: { roundIcon("plus.magnifyingglass") }
                    Button { go(index + 1) } label: { roundIcon("chevron.right") }
                    Button { go(store.pages.count - 1) } label: { roundIcon("forward.end.fill") }
                }
                .padding(.bottom, 14)
            }

            if exporting {
                ZStack {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Création du PDF…").foregroundColor(.white)
                    }
                }
            }
        }
        .onChange(of: store.pages.count) { n in
            if index >= n { index = max(0, n - 1) }
        }
        .sheet(isPresented: $showEdit) { EditorView(store: store) }
        .sheet(item: $share) { item in ShareSheet(url: item.url) }
        .fullScreenCover(isPresented: $zoom) {
            ZoomView(store: store, index: index, close: { zoom = false })
        }
    }

    func runExport() {
        guard let trip = store.trip else { return }
        exporting = true
        let pages = store.pages
        Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            let url = exportPDF(trip: trip, pages: pages)
            exporting = false
            if let url = url { share = ShareItem(url: url) }
        }
    }
}

struct ZoomView: View {
    @ObservedObject var store: Store
    @State var index: Int
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let trip = store.trip, index < store.pages.count {
                FittedPage(page: store.pages[index], trip: trip).ignoresSafeArea()
                    .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                        if v.translation.width < 0 { index = min(index + 1, store.pages.count - 1) }
                        else { index = max(index - 1, 0) }
                    })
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
        .onAppear { Orientation.set(.landscape) }
        .onDisappear { Orientation.set(.portrait) }
    }
}

// MARK: - Modifier le livre

struct EditorView: View {
    @ObservedObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var titleBinding: Binding<String> {
        Binding(get: { store.trip?.title ?? "" }, set: { store.trip?.title = $0 })
    }
    var travelersBinding: Binding<String> {
        Binding(get: { store.trip?.travelers ?? "" }, set: { store.trip?.travelers = $0 })
    }
    var homeBinding: Binding<Int> {
        Binding(get: { store.trip?.homeIndex ?? 0 }, set: { store.trip?.homeIndex = $0 })
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    NavigationLink("Photos : ordre, ajout, remplacement") { PagesEditor(store: store) }
                    NavigationLink("Étapes : ordre et noms") { StepsEditor(store: store) }
                }
                Section("Livre") {
                    TextField("Titre", text: titleBinding)
                    TextField("Voyageurs", text: travelersBinding)
                }
                if let trip = store.trip {
                    Section("Point de départ (pour la distance max)") {
                        Picker("Départ", selection: homeBinding) {
                            ForEach(Array(trip.steps.enumerated()), id: \.offset) { i, s in
                                Text("\(i + 1). \(s.place)").tag(i)
                            }
                        }
                    }
                    if !trip.rejected.isEmpty {
                        Section("Photos écartées (\(trip.rejected.count)) · touche pour remettre") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 8) {
                                    ForEach(trip.rejected) { r in
                                        Button { store.trip?.restore(r) } label: {
                                            VStack(spacing: 4) {
                                                PhotoView(path: r.photo.path)
                                                    .frame(width: 84, height: 64).clipped()
                                                Text(r.reason).font(.system(size: 10)).foregroundColor(.secondary)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(height: 86)
                        }
                    }
                    Section("Photo de couverture") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(trip.steps.flatMap { $0.photos }.prefix(80)) { p in
                                    Button { store.trip?.cover = p } label: {
                                        PhotoView(path: p.path)
                                            .frame(width: 84, height: 64).clipped()
                                            .overlay(Rectangle().stroke(teal, lineWidth: p.id == trip.cover.id ? 4 : 0))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Modifier")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("OK") { dismiss() } }
            }
        }
    }
}
