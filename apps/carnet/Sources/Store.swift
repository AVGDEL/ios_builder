import SwiftUI
import PhotosUI
import Photos
import ImageIO
import CoreLocation
import MapKit

enum Phase {
    case home
    case working(String, Double)
    case ready
}

@MainActor
final class Store: ObservableObject {
    @Published var phase: Phase = .home
    @Published var error: String?
    @Published var pages: [BookPage] = []
    @Published var trip: Trip? {
        didSet { pages = trip.map { makePages($0) } ?? [] }
    }

    func reset() {
        phase = .home
        trip = nil
    }

    func create(from items: [PhotosPickerItem]) async {
        error = nil
        phase = .working("Lecture des photos…", 0)
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        var photos: [PhotoItem] = []
        for (i, item) in items.enumerated() {
            phase = .working("Lecture des photos \(i + 1)/\(items.count)", 0.45 * Double(i) / Double(items.count))
            if let p = await Importer.load(item) { photos.append(p) }
        }
        guard !photos.isEmpty else {
            error = "Impossible de lire les photos choisies."
            phase = .home
            return
        }
        let sorted = await Cleaner.clean(photos) { f in
            self.phase = .working("Tri des photos…", 0.45 + 0.17 * f)
        }
        var t = await TripBuilder.build(photos: sorted.kept) { msg, f in
            self.phase = .working(msg, f)
        }
        t.rejected = sorted.rejected
        trip = t
        phase = .ready
    }
}

// MARK: - Lecture des photos (EXIF + miniature)

enum Importer {
    static let exifFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    static func load(_ item: PhotosPickerItem) async -> PhotoItem? {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]

        var date: Date?
        var lat: Double?
        var lon: Double?
        var alt: Double?

        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let s = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            date = exifFmt.date(from: s)
        }
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let la = gps[kCGImagePropertyGPSLatitude] as? Double,
           let lo = gps[kCGImagePropertyGPSLongitude] as? Double {
            let latRef = gps[kCGImagePropertyGPSLatitudeRef] as? String ?? "N"
            let lonRef = gps[kCGImagePropertyGPSLongitudeRef] as? String ?? "E"
            lat = latRef == "S" ? -la : la
            lon = lonRef == "W" ? -lo : lo
            if let a = gps[kCGImagePropertyGPSAltitude] as? Double {
                let ref = gps[kCGImagePropertyGPSAltitudeRef] as? Int ?? 0
                alt = ref == 1 ? -a : a
            }
        }

        // Plan B : la photothèque, si l'accès a été accordé
        if (lat == nil || date == nil), let id = item.itemIdentifier {
            let r = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
            if let a = r.firstObject {
                if date == nil { date = a.creationDate }
                if lat == nil, let loc = a.location {
                    lat = loc.coordinate.latitude
                    lon = loc.coordinate.longitude
                    alt = loc.altitude
                }
            }
        }

        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
              let jpg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85) else { return nil }

        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("carnet", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID()
        let url = dir.appendingPathComponent("\(id.uuidString).jpg")
        do { try jpg.write(to: url) } catch { return nil }

        return PhotoItem(id: id, path: url.path, date: date ?? Date(), lat: lat, lon: lon, alt: alt)
    }
}

// MARK: - Construction du voyage

enum TripBuilder {
    static func sameStep(_ cur: Step, _ p: PhotoItem) -> Bool {
        guard gmt.isDate(cur.date, inSameDayAs: p.date) else { return false }
        if let a = cur.photos.last?.coord, let b = p.coord { return dist(a, b) < 15_000 }
        return true
    }

    static func isoDay(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    static func skyText(_ c: Int) -> String {
        switch c {
        case 0: return "Ciel dégagé"
        case 1, 2: return "Peu nuageux"
        case 3: return "Couvert"
        case 45, 48: return "Brouillard"
        case 51...57: return "Bruine"
        case 61...67, 80...82: return "Pluie"
        case 71...77, 85, 86: return "Neige"
        case 95...99: return "Orage"
        default: return ""
        }
    }

    static func weather(_ c: CLLocationCoordinate2D, _ date: Date) async -> (Int, String)? {
        let day = isoDay(date)
        let u = "https://archive-api.open-meteo.com/v1/archive?latitude=\(c.latitude)&longitude=\(c.longitude)&start_date=\(day)&end_date=\(day)&daily=temperature_2m_max,weathercode&timezone=auto"
        guard let url = URL(string: u),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = j["daily"] as? [String: Any],
              let t = (d["temperature_2m_max"] as? [Any])?.first as? Double,
              let code = (d["weathercode"] as? [Any])?.first as? Int else { return nil }
        return (Int(t.rounded()), skyText(code))
    }

    @MainActor
    static func build(photos input: [PhotoItem], progress: (String, Double) -> Void) async -> Trip {
        var photos = input.sorted { $0.date < $1.date }

        // Les photos sans lieu héritent de la précédente (ou de la première géolocalisée).
        var last: PhotoItem?
        for i in photos.indices {
            if photos[i].lat == nil, let l = last {
                photos[i].lat = l.lat; photos[i].lon = l.lon; photos[i].alt = l.alt
            } else if photos[i].lat != nil {
                last = photos[i]
            }
        }
        if let firstGPS = photos.first(where: { $0.lat != nil }) {
            for i in photos.indices where photos[i].lat == nil {
                photos[i].lat = firstGPS.lat; photos[i].lon = firstGPS.lon; photos[i].alt = firstGPS.alt
            }
        }

        // Étapes : un changement de jour ou de lieu (> 15 km) ouvre une nouvelle étape.
        var steps: [Step] = []
        for p in photos {
            if var cur = steps.last, sameStep(cur, p) {
                cur.photos.append(p)
                steps[steps.count - 1] = cur
            } else {
                steps.append(Step(photos: [p], date: p.date))
            }
        }

        let firstDay = gmt.startOfDay(for: steps[0].date)
        for i in steps.indices {
            let cs = steps[i].photos.compactMap { $0.coord }
            if !cs.isEmpty {
                let la = cs.map { $0.latitude }.reduce(0, +) / Double(cs.count)
                let lo = cs.map { $0.longitude }.reduce(0, +) / Double(cs.count)
                steps[i].coord = CLLocationCoordinate2D(latitude: la, longitude: lo)
            }
            let alts = steps[i].photos.compactMap { $0.alt }.sorted()
            if !alts.isEmpty { steps[i].altitude = alts[alts.count / 2] }
            let d = gmt.dateComponents([.day], from: firstDay, to: gmt.startOfDay(for: steps[i].date)).day ?? 0
            steps[i].dayIndex = d + 1
        }

        // Noms des lieux
        let geocoder = CLGeocoder()
        var cache: [(CLLocationCoordinate2D, String, String, String)] = []
        for i in steps.indices {
            progress("Recherche des lieux \(i + 1)/\(steps.count)", 0.62 + 0.15 * Double(i) / Double(steps.count))
            guard let c = steps[i].coord else { steps[i].place = "Lieu inconnu"; continue }
            if let hit = cache.first(where: { dist($0.0, c) < 5_000 }) {
                steps[i].place = hit.1; steps[i].country = hit.2; steps[i].code = hit.3
                continue
            }
            let loc = CLLocation(latitude: c.latitude, longitude: c.longitude)
            if let pm = try? await geocoder.reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "fr_FR")).first {
                let place = pm.locality ?? pm.subAdministrativeArea ?? pm.administrativeArea ?? pm.name ?? "Étape \(i + 1)"
                let country = pm.country ?? ""
                let code = pm.isoCountryCode ?? ""
                steps[i].place = place; steps[i].country = country; steps[i].code = code
                cache.append((c, place, country, code))
                try? await Task.sleep(nanoseconds: 300_000_000)
            } else {
                steps[i].place = "Étape \(i + 1)"
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }

        // Météo du jour
        var wcache: [String: (Int, String)] = [:]
        for i in steps.indices {
            progress("Météo \(i + 1)/\(steps.count)", 0.78 + 0.1 * Double(i) / Double(steps.count))
            guard let c = steps[i].coord else { continue }
            let key = "\(isoDay(steps[i].date))-\(Int(c.latitude.rounded()))-\(Int(c.longitude.rounded()))"
            var found = wcache[key]
            if found == nil { found = await weather(c, steps[i].date) }
            if let w = found {
                wcache[key] = w
                steps[i].temp = w.0
                steps[i].sky = w.1
            }
        }

        // Cartes
        progress("Création des cartes…", 0.9)
        let route = await routeSnapshot(steps)
        for i in steps.indices.prefix(40) {
            if let c = steps[i].coord { steps[i].mini = await miniSnapshot(c) }
        }

        // Titre et couverture par défaut
        let named = steps.filter { !$0.country.isEmpty }
        let main = Dictionary(grouping: named, by: { $0.country }).max { $0.value.count < $1.value.count }?.key
        let title = main ?? steps.first?.place ?? "Mon voyage"
        let big = steps.max { $0.photos.count < $1.photos.count } ?? steps[0]
        let cover = big.photos[big.photos.count / 2]

        progress("Création des pages…", 0.97)
        return Trip(title: title, travelers: "", steps: steps, cover: cover, homeIndex: 0, routeMap: route)
    }

    static func routeSnapshot(_ steps: [Step]) async -> UIImage? {
        let cs = steps.compactMap { $0.coord }
        guard !cs.isEmpty else { return nil }
        let lats = cs.map { $0.latitude }, lons = cs.map { $0.longitude }
        let minLat = lats.min()!, maxLat = lats.max()!, minLon = lons.min()!, maxLon = lons.max()!
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(latitudeDelta: min(max((maxLat - minLat) * 1.6, 0.1), 170),
                                    longitudeDelta: min(max((maxLon - minLon) * 1.6, 0.1), 340))
        let opts = MKMapSnapshotter.Options()
        opts.region = MKCoordinateRegion(center: center, span: span)
        opts.size = CGSize(width: 1000, height: 750)
        opts.mapType = .hybrid
        guard let snap = try? await MKMapSnapshotter(options: opts).start() else { return nil }

        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = snap.image.scale
        return UIGraphicsImageRenderer(size: snap.image.size, format: fmt).image { ctx in
            snap.image.draw(at: .zero)
            let g = ctx.cgContext
            g.setStrokeColor(UIColor.white.cgColor)
            g.setLineWidth(4)
            g.setLineDash(phase: 0, lengths: [10, 8])
            for (i, c) in cs.enumerated() {
                let p = snap.point(for: c)
                if i == 0 { g.move(to: p) } else { g.addLine(to: p) }
            }
            g.strokePath()
            g.setLineDash(phase: 0, lengths: [])
            for c in cs {
                let p = snap.point(for: c)
                UIColor.white.setFill()
                g.fillEllipse(in: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20))
                UIColor(red: 0.37, green: 0.69, blue: 0.63, alpha: 1).setFill()
                g.fillEllipse(in: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14))
            }
        }
    }

    static func miniSnapshot(_ c: CLLocationCoordinate2D) async -> UIImage? {
        let opts = MKMapSnapshotter.Options()
        opts.region = MKCoordinateRegion(center: c, latitudinalMeters: 60_000, longitudinalMeters: 60_000)
        opts.size = CGSize(width: 320, height: 240)
        opts.mapType = .mutedStandard
        guard let snap = try? await MKMapSnapshotter(options: opts).start() else { return nil }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = snap.image.scale
        return UIGraphicsImageRenderer(size: snap.image.size, format: fmt).image { ctx in
            snap.image.draw(at: .zero)
            let p = snap.point(for: c)
            UIColor(red: 0.37, green: 0.69, blue: 0.63, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20))
        }
    }
}
