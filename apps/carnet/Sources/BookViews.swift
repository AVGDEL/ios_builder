import SwiftUI

// MARK: - Images

final class ImageCache {
    static let shared = NSCache<NSString, UIImage>()
}

func loadImage(_ path: String) -> UIImage? {
    if let c = ImageCache.shared.object(forKey: path as NSString) { return c }
    guard let i = UIImage(contentsOfFile: path) else { return nil }
    ImageCache.shared.setObject(i, forKey: path as NSString)
    return i
}

/// Couverture aplatie en une seule image (photo + dégradé) : évite la page noire dans le PDF.
func coverImage(_ path: String) -> UIImage? {
    let key = ("cover:" + path) as NSString
    if let c = ImageCache.shared.object(forKey: key) { return c }
    guard let src = loadImage(path) else { return nil }
    let size = CGSize(width: 1000, height: 750)
    let fmt = UIGraphicsImageRendererFormat()
    fmt.scale = 2
    fmt.opaque = true
    let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
        UIColor.black.setFill()
        ctx.fill(CGRect(origin: .zero, size: size))
        let k = max(size.width / src.size.width, size.height / src.size.height)
        let w = src.size.width * k, h = src.size.height * k
        src.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        let cs = CGColorSpaceCreateDeviceRGB()
        let colors = [UIColor.black.withAlphaComponent(0.35).cgColor, UIColor.black.withAlphaComponent(0.6).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }
    ImageCache.shared.setObject(img, forKey: key)
    return img
}

struct PhotoView: View {
    let path: String
    var body: some View {
        if let img = loadImage(path) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            Color.gray.opacity(0.25)
        }
    }
}

func layout(_ n: Int) -> [CGRect] {
    switch n {
    case 1:
        return [CGRect(x: 0, y: 0, width: 1, height: 1)]
    case 2:
        return [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 1)]
    case 3:
        return [CGRect(x: 0, y: 0, width: 0.6, height: 1),
                CGRect(x: 0.6, y: 0, width: 0.4, height: 0.5),
                CGRect(x: 0.6, y: 0.5, width: 0.4, height: 0.5)]
    case 4:
        return [CGRect(x: 0, y: 0, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)]
    case 5:
        return [CGRect(x: 0, y: 0, width: 0.5, height: 1),
                CGRect(x: 0.5, y: 0, width: 0.25, height: 0.5), CGRect(x: 0.75, y: 0, width: 0.25, height: 0.5),
                CGRect(x: 0.5, y: 0.5, width: 0.25, height: 0.5), CGRect(x: 0.75, y: 0.5, width: 0.25, height: 0.5)]
    default:
        var r: [CGRect] = []
        for row in 0..<2 {
            for col in 0..<3 {
                r.append(CGRect(x: Double(col) / 3, y: Double(row) / 2, width: 1.0 / 3, height: 0.5))
            }
        }
        return r
    }
}

// MARK: - Page 1000 x 750

struct StatBlock: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 54, weight: .black, design: .rounded)).foregroundColor(teal)
            Text(label).font(.system(size: 15, weight: .bold)).foregroundColor(navy.opacity(0.6))
        }
        .frame(width: 230, alignment: .leading)
    }
}

struct PageView: View {
    let page: BookPage
    let trip: Trip

    var body: some View {
        content
            .frame(width: 1000, height: 750)
            .background(Color.white)
            .clipped()
    }

    @ViewBuilder var content: some View {
        switch page.kind {
        case .cover:
            ZStack {
                if let ci = coverImage(trip.cover.path) {
                    Image(uiImage: ci).resizable().frame(width: 1000, height: 750)
                } else {
                    Color.black
                }
                VStack(spacing: 16) {
                    Text(trip.year)
                        .font(.system(size: 22, weight: .bold)).foregroundColor(.white)
                        .padding(.horizontal, 16).padding(.vertical, 5).background(teal)
                    Text(trip.title.uppercased())
                        .font(.system(size: 76, weight: .black, design: .rounded)).foregroundColor(.white)
                        .multilineTextAlignment(.center).minimumScaleFactor(0.4).lineLimit(2)
                        .padding(.horizontal, 60)
                    if !trip.flagLine.isEmpty { Text(trip.flagLine).font(.system(size: 44)) }
                }
            }

        case .summary:
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("PAYS").font(.system(size: 20, weight: .heavy)).foregroundColor(.white.opacity(0.7))
                    ForEach(trip.countries.prefix(7)) { c in
                        HStack(spacing: 14) {
                            Text(flag(c.code)).font(.system(size: 40))
                            Text(c.name).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundColor(.white)
                        }
                    }
                    Spacer()
                }
                .padding(50)
                .frame(width: 400, height: 750, alignment: .topLeading)
                .background(navy)

                VStack(alignment: .leading, spacing: 34) {
                    Text("RÉSUMÉ DU VOYAGE").font(.system(size: 20, weight: .heavy)).foregroundColor(navy)
                    HStack(alignment: .top, spacing: 20) {
                        StatBlock(value: fmtNumber(trip.km), label: "KILOMÈTRES")
                        StatBlock(value: "\(trip.steps.count)", label: "ÉTAPES")
                    }
                    HStack(alignment: .top, spacing: 20) {
                        StatBlock(value: "\(trip.photoCount)", label: "PHOTOS")
                        StatBlock(value: "\(trip.dayCount)", label: "JOURS")
                    }
                    if let f = trip.farthest, let h = trip.home, f.km > 1 {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("POINT LE PLUS ÉLOIGNÉ").font(.system(size: 14, weight: .heavy)).foregroundColor(navy.opacity(0.6))
                            Text("\(h.place) → \(f.step.place)").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(navy)
                            Text("\(fmtNumber(f.km)) km").font(.system(size: 22, weight: .bold)).foregroundColor(teal)
                        }
                    }
                    Spacer()
                }
                .padding(50)
                .frame(width: 600, height: 750, alignment: .topLeading)
            }

        case .route:
            ZStack(alignment: .topLeading) {
                if let m = trip.routeMap {
                    Image(uiImage: m).resizable().scaledToFill().frame(width: 1000, height: 750).clipped()
                }
                Text("ITINÉRAIRE").font(.system(size: 22, weight: .heavy)).foregroundColor(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(navy.opacity(0.8)).padding(30)
            }

        case .header(let i):
            let s = trip.steps[i]
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("JOUR \(s.dayIndex)").font(.system(size: 15, weight: .heavy)).foregroundColor(.white)
                            .padding(.horizontal, 12).padding(.vertical, 5).background(teal)
                        Text(frDate(s.date, "d MMMM")).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(navy)
                        if let t = s.temp {
                            Text("\(t)°C" + (s.sky.isEmpty ? "" : " · \(s.sky)"))
                                .font(.system(size: 17, weight: .semibold)).foregroundColor(teal)
                        }
                        if let a = s.altitude {
                            Text("Altitude \(Int(a)) m").font(.system(size: 15, weight: .medium)).foregroundColor(navy.opacity(0.5))
                        }
                    }
                    .frame(width: 230, alignment: .leading)

                    VStack(spacing: 6) {
                        Text("\(flag(s.code)) \(s.country)".uppercased())
                            .font(.system(size: 16, weight: .heavy)).foregroundColor(navy.opacity(0.6))
                        Text(s.place).font(.system(size: 54, weight: .black, design: .rounded)).foregroundColor(navy)
                            .minimumScaleFactor(0.4).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .trailing, spacing: 6) {
                        if let m = s.mini {
                            Image(uiImage: m).resizable().scaledToFill().frame(width: 220, height: 150).clipped()
                        }
                        if let c = s.coord {
                            Text("\(dms(c.latitude, "N", "S")) / \(dms(c.longitude, "E", "W"))")
                                .font(.system(size: 12, weight: .medium)).foregroundColor(navy.opacity(0.5))
                        }
                    }
                    .frame(width: 230, alignment: .trailing)
                }
                .padding(28)
                .frame(width: 1000, height: 230, alignment: .top)

                PhotoView(path: s.photos[0].path).frame(width: 1000, height: 520).clipped()
            }

        case .photos(let ps):
            let rects = layout(ps.count)
            let pad: CGFloat = 30
            let gap: CGFloat = 12
            let W: CGFloat = 1000 - 2 * pad
            let H: CGFloat = 750 - 2 * pad
            ZStack(alignment: .topLeading) {
                Color.white
                ForEach(Array(ps.enumerated()), id: \.offset) { i, p in
                    if i < rects.count {
                        let r = rects[i]
                        PhotoView(path: p.path)
                            .frame(width: r.width * W - gap, height: r.height * H - gap)
                            .clipped()
                            .offset(x: pad + r.minX * W + gap / 2, y: pad + r.minY * H + gap / 2)
                    }
                }
            }

        case .end:
            ZStack {
                navy
                VStack(spacing: 16) {
                    Text(trip.flagLine).font(.system(size: 40))
                    Text("Fin").font(.system(size: 70, weight: .black, design: .rounded)).foregroundColor(.white)
                    Text(trip.title).font(.system(size: 26, weight: .medium)).foregroundColor(teal)
                }
            }
        }
    }
}

struct FittedPage: View {
    let page: BookPage
    let trip: Trip

    var body: some View {
        GeometryReader { g in
            let s = g.size.width / 1000
            PageView(page: page, trip: trip)
                .scaleEffect(s, anchor: .topLeading)
                .frame(width: g.size.width, height: 750 * s, alignment: .topLeading)
                .clipped()
        }
        .aspectRatio(4.0 / 3.0, contentMode: .fit)
    }
}

// MARK: - Export PDF

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

@MainActor
func exportPDF(trip: Trip, pages: [BookPage]) -> URL? {
    let raw = trip.title.replacingOccurrences(of: "/", with: "-")
    let name = raw.isEmpty ? "Carnet" : raw
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf")
    var box = CGRect(x: 0, y: 0, width: 1000, height: 750)
    guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
    for p in pages {
        let r = ImageRenderer(content: PageView(page: p, trip: trip))
        r.render { _, draw in
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
        }
    }
    ctx.closePDF()
    return url
}
