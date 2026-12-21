import SwiftUI
import CoreLocation

let navy = Color(red: 0.04, green: 0.15, blue: 0.23)
let teal = Color(red: 0.37, green: 0.69, blue: 0.63)

let gmt: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    return c
}()

func frDate(_ d: Date, _ f: String) -> String {
    let df = DateFormatter()
    df.locale = Locale(identifier: "fr_FR")
    df.timeZone = TimeZone(secondsFromGMT: 0)
    df.dateFormat = f
    return df.string(from: d)
}

func dist(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
    CLLocation(latitude: a.latitude, longitude: a.longitude)
        .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
}

func flag(_ code: String) -> String {
    guard code.count == 2 else { return "" }
    var s = ""
    for u in code.uppercased().unicodeScalars {
        if let f = UnicodeScalar(127397 + u.value) { s.unicodeScalars.append(f) }
    }
    return s
}

func fmtNumber(_ v: Double) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "fr_FR")
    f.numberStyle = .decimal
    f.maximumFractionDigits = 0
    return f.string(from: NSNumber(value: v)) ?? "\(Int(v))"
}

func dms(_ v: Double, _ pos: String, _ neg: String) -> String {
    let a = abs(v)
    let d = Int(a)
    let m = Int((a - Double(d)) * 60)
    let s = Int(((a - Double(d)) * 60 - Double(m)) * 60)
    return "\(d)° \(m)' \(s)\" \(v >= 0 ? pos : neg)"
}

struct PhotoItem: Identifiable, Hashable {
    let id: UUID
    let path: String
    let date: Date
    var lat: Double?
    var lon: Double?
    var alt: Double?
    var coord: CLLocationCoordinate2D? {
        if let lat = lat, let lon = lon { return CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        return nil
    }
}

struct Step: Identifiable {
    let id = UUID()
    var photos: [PhotoItem]
    var date: Date
    var coord: CLLocationCoordinate2D?
    var altitude: Double?
    var place = ""
    var country = ""
    var code = ""
    var dayIndex = 1
    var temp: Int?
    var sky = ""
    var mini: UIImage?
}

struct Country: Identifiable {
    let name: String
    let code: String
    var id: String { code }
}

struct Trip {
    var title: String
    var travelers: String
    var steps: [Step]
    var cover: PhotoItem
    var homeIndex = 0
    var routeMap: UIImage?
    var rejected: [Rejected] = []

    mutating func restore(_ r: Rejected) {
        guard !steps.isEmpty else { return }
        let gap = { (s: Step) in s.photos.map { abs($0.date.timeIntervalSince(r.photo.date)) }.min() ?? .infinity }
        let i = steps.indices.min { gap(steps[$0]) < gap(steps[$1]) }!
        steps[i].photos.append(r.photo)
        steps[i].photos.sort { $0.date < $1.date }
        rejected.removeAll { $0.id == r.id }
    }

    var year: String {
        guard let d = steps.first?.date else { return "" }
        return frDate(d, "yyyy")
    }
    var photoCount: Int { steps.reduce(0) { $0 + $1.photos.count } }
    var dayCount: Int {
        guard let f = steps.first?.date, let l = steps.last?.date else { return 0 }
        return (gmt.dateComponents([.day], from: gmt.startOfDay(for: f), to: gmt.startOfDay(for: l)).day ?? 0) + 1
    }
    var km: Double {
        let cs = steps.compactMap { $0.coord }
        var t = 0.0
        for i in cs.indices.dropFirst() { t += dist(cs[i - 1], cs[i]) }
        return t / 1000
    }
    var countries: [Country] {
        var seen = Set<String>()
        var out: [Country] = []
        for s in steps where !s.code.isEmpty && !seen.contains(s.code) {
            seen.insert(s.code)
            out.append(Country(name: s.country, code: s.code))
        }
        return out
    }
    var flagLine: String { countries.map { flag($0.code) }.joined(separator: " ") }
    var home: Step? { steps.indices.contains(homeIndex) ? steps[homeIndex] : nil }
    var farthest: (step: Step, km: Double)? {
        guard let h = home?.coord else { return nil }
        var best: (Step, Double)?
        for s in steps {
            if let c = s.coord {
                let d = dist(h, c) / 1000
                if best == nil || d > best!.1 { best = (s, d) }
            }
        }
        return best.map { (step: $0.0, km: $0.1) }
    }
}

struct BookPage: Identifiable {
    enum Kind {
        case cover, summary, route, header(Int), photos([PhotoItem]), end
    }
    let id = UUID()
    let kind: Kind
}

func makePages(_ t: Trip) -> [BookPage] {
    var out: [BookPage] = [BookPage(kind: .cover), BookPage(kind: .summary)]
    if t.routeMap != nil { out.append(BookPage(kind: .route)) }
    let sizes = [4, 3, 6, 2, 5, 4]
    for (i, s) in t.steps.enumerated() {
        out.append(BookPage(kind: .header(i)))
        var rest = Array(s.photos.dropFirst())
        var k = 0
        while !rest.isEmpty {
            let n = min(sizes[k % sizes.count], rest.count)
            out.append(BookPage(kind: .photos(Array(rest.prefix(n)))))
            rest.removeFirst(n)
            k += 1
        }
    }
    out.append(BookPage(kind: .end))
    return out
}
