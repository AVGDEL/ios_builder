import SwiftUI
import PhotosUI

// MARK: - Miniatures légères pour l'éditeur

func loadThumb(_ path: String) -> UIImage? {
    let key = ("t:" + path) as NSString
    if let c = ImageCache.shared.object(forKey: key) { return c }
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 240
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
    let img = UIImage(cgImage: cg)
    ImageCache.shared.setObject(img, forKey: key)
    return img
}

struct Thumb: View {
    let path: String
    var body: some View {
        if let i = loadThumb(path) {
            Image(uiImage: i).resizable().scaledToFill()
        } else {
            Color.gray.opacity(0.25)
        }
    }
}

// MARK: - Modifications du voyage

extension Trip {
    mutating func normalize() {
        let homeID = home?.id
        steps.removeAll { $0.photos.isEmpty }
        if let h = homeID, let i = steps.firstIndex(where: { $0.id == h }) { homeIndex = i } else { homeIndex = 0 }
        let coverStillUsed = steps.contains { $0.photos.contains { $0.id == cover.id } }
        if !coverStillUsed, let f = steps.first?.photos.first { cover = f }
    }

    mutating func removePhoto(_ si: Int, _ pi: Int) {
        guard photoCount > 1, steps.indices.contains(si), steps[si].photos.indices.contains(pi) else { return }
        let p = steps[si].photos.remove(at: pi)
        rejected.append(Rejected(photo: p, reason: "Retirée"))
        normalize()
    }

    mutating func moveSteps(from: IndexSet, to: Int) {
        let h = home?.id
        steps.move(fromOffsets: from, toOffset: to)
        if let h = h, let i = steps.firstIndex(where: { $0.id == h }) { homeIndex = i }
    }
}

extension Store {
    func mutate(_ f: (inout Trip) -> Void) {
        guard var t = trip else { return }
        f(&t)
        t.normalize()
        trip = t
    }

    func refreshRoute() async {
        guard let t = trip else { return }
        let r = await TripBuilder.routeSnapshot(t.steps)
        trip?.routeMap = r
    }
}

// MARK: - Photos : ordre, ajout, remplacement

struct PagesEditor: View {
    @ObservedObject var store: Store

    enum Pick { case add(Int), replace(Int, Int) }
    @State private var pick: Pick?
    @State private var showPicker = false
    @State private var items: [PhotosPickerItem] = []
    @State private var busy = false

    var body: some View {
        ZStack {
            List {
                Section {
                    Text("Maintiens ≡ pour déplacer une photo. La 1re photo d'une étape est celle affichée en grand sous le titre du lieu. Les photos retirées restent récupérables dans « Modifier ».")
                        .font(.footnote).foregroundColor(.secondary)
                }
                if let trip = store.trip {
                    ForEach(Array(trip.steps.enumerated()), id: \.element.id) { si, step in
                        Section {
                            ForEach(Array(step.photos.enumerated()), id: \.element.id) { pi, p in
                                row(trip, si, pi, p)
                            }
                            .onMove { from, to in
                                store.mutate { $0.steps[si].photos.move(fromOffsets: from, toOffset: to) }
                            }
                            .onDelete { offs in
                                store.mutate { t in
                                    for o in offs.sorted(by: >) { t.removePhoto(si, o) }
                                }
                            }
                        } header: {
                            HStack {
                                Text("\(si + 1). \(step.place) · \(step.photos.count)").textCase(nil)
                                Spacer()
                                Button {
                                    pick = .add(si)
                                    showPicker = true
                                } label: {
                                    Label("Ajouter", systemImage: "plus.circle.fill").textCase(nil)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            if busy {
                ZStack {
                    Color.black.opacity(0.5).ignoresSafeArea()
                    ProgressView("Import des photos…").padding(20)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.systemBackground)))
                }
            }
        }
        .navigationTitle("Photos et ordre")
        .environment(\.editMode, .constant(.active))
        .photosPicker(isPresented: $showPicker, selection: $items, maxSelectionCount: 100, matching: .images)
        .onChange(of: items) { new in
            guard !new.isEmpty else { return }
            let list = new
            items = []
            Task { await handle(list) }
        }
    }

    func row(_ trip: Trip, _ si: Int, _ pi: Int, _ p: PhotoItem) -> some View {
        HStack(spacing: 12) {
            Thumb(path: p.path).frame(width: 64, height: 48).clipped().cornerRadius(6)
            VStack(alignment: .leading, spacing: 3) {
                Text(frDate(p.date, "d MMM · HH:mm")).font(.system(size: 14, weight: .medium))
                if pi == 0 { Text("Photo d'en-tête").font(.system(size: 11, weight: .bold)).foregroundColor(teal) }
                if p.id == trip.cover.id { Text("Couverture").font(.system(size: 11, weight: .bold)).foregroundColor(.orange) }
            }
            Spacer()
            Menu {
                Button("Mettre en couverture") { store.mutate { $0.cover = p } }
                if pi > 0 {
                    Button("Photo d'en-tête de l'étape") {
                        store.mutate { t in
                            let ph = t.steps[si].photos.remove(at: pi)
                            t.steps[si].photos.insert(ph, at: 0)
                        }
                    }
                }
                Button("Remplacer…") {
                    pick = .replace(si, pi)
                    showPicker = true
                }
                if trip.steps.count > 1 {
                    Menu("Déplacer vers…") {
                        ForEach(Array(trip.steps.enumerated()), id: \.element.id) { ti, s in
                            if ti != si {
                                Button("\(ti + 1). \(s.place)") {
                                    store.mutate { t in
                                        let ph = t.steps[si].photos.remove(at: pi)
                                        t.steps[ti].photos.append(ph)
                                    }
                                }
                            }
                        }
                    }
                }
                Button("Retirer du livre", role: .destructive) { store.mutate { $0.removePhoto(si, pi) } }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 22))
            }
        }
    }

    func handle(_ list: [PhotosPickerItem]) async {
        busy = true
        var loaded: [PhotoItem] = []
        for it in list {
            if let p = await Importer.load(it) { loaded.append(p) }
        }
        switch pick {
        case .add(let si):
            store.mutate { t in
                guard t.steps.indices.contains(si) else { return }
                t.steps[si].photos.append(contentsOf: loaded)
            }
        case .replace(let si, let pi):
            if let n = loaded.first {
                store.mutate { t in
                    guard t.steps.indices.contains(si), t.steps[si].photos.indices.contains(pi) else { return }
                    let old = t.steps[si].photos[pi]
                    t.steps[si].photos[pi] = n
                    if t.cover.id == old.id { t.cover = n }
                }
            }
        case nil:
            break
        }
        busy = false
    }
}

// MARK: - Étapes : ordre et noms

struct StepsEditor: View {
    @ObservedObject var store: Store
    @State private var moved = false

    func placeBinding(_ i: Int) -> Binding<String> {
        Binding(
            get: {
                guard let t = store.trip, t.steps.indices.contains(i) else { return "" }
                return t.steps[i].place
            },
            set: { v in
                guard let t = store.trip, t.steps.indices.contains(i) else { return }
                store.trip?.steps[i].place = v
            }
        )
    }

    var body: some View {
        List {
            Section {
                Text("Renomme un lieu ou change l'ordre des étapes avec ≡. La carte du trajet est recalculée au retour.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            if let trip = store.trip {
                Section {
                    ForEach(Array(trip.steps.enumerated()), id: \.element.id) { i, s in
                        HStack(spacing: 10) {
                            Text("\(i + 1)").foregroundColor(.secondary).frame(width: 24)
                            TextField("Lieu", text: placeBinding(i))
                            Text("\(s.photos.count) 📷").font(.footnote).foregroundColor(.secondary)
                        }
                    }
                    .onMove { from, to in
                        moved = true
                        store.mutate { $0.moveSteps(from: from, to: to) }
                    }
                }
            }
        }
        .navigationTitle("Étapes")
        .environment(\.editMode, .constant(.active))
        .onDisappear {
            if moved { Task { await store.refreshRoute() } }
        }
    }
}
