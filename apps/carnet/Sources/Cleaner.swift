import UIKit
import Vision

struct Rejected: Identifiable {
    let photo: PhotoItem
    let reason: String
    var id: UUID { photo.id }
}

private struct Analysis {
    var print: VNFeaturePrintObservation?
    var sharpness = 0.0
    var light = 128.0
    var aesthetic: Double?
    var utility = false
    var face = 0.0
    var score: Double { (aesthetic ?? 0) + 0.6 * face + 0.25 * min(sharpness / 500, 1) }
    var defect: String? {
        if utility { return "Capture / document" }
        if light < 25 { return "Trop sombre" }
        if light > 238 { return "Surexposée" }
        if sharpness < 35 { return "Floue" }
        if let a = aesthetic, a < -0.35 { return "Peu réussie" }
        return nil
    }
}

/// Écarte les photos ratées et ne garde qu'une photo par groupe de quasi-doublons.
enum Cleaner {
    static func clean(_ input: [PhotoItem], progress: @MainActor (Double) -> Void) async -> (kept: [PhotoItem], rejected: [Rejected]) {
        let photos = input.sorted { $0.date < $1.date }
        var infos: [Analysis] = []
        for (i, p) in photos.enumerated() {
            await progress(Double(i) / Double(max(photos.count, 1)))
            let path = p.path
            infos.append(await Task.detached(priority: .userInitiated) { analyze(path) }.value)
        }

        var rejected: [Rejected] = []
        var groups: [[Int]] = []
        for i in photos.indices {
            if let why = infos[i].defect {
                rejected.append(Rejected(photo: photos[i], reason: why))
            } else if let g = groups.lastIndex(where: { group in
                group.contains { similar(photos[$0], infos[$0], photos[i], infos[i]) }
            }) {
                groups[g].append(i)
            } else {
                groups.append([i])
            }
        }

        var kept: [PhotoItem] = []
        for group in groups {
            let best = group.max { infos[$0].score < infos[$1].score }!
            kept.append(photos[best])
            for i in group where i != best {
                rejected.append(Rejected(photo: photos[i], reason: "Doublon"))
            }
        }
        // Ne jamais produire un livre vide
        if kept.isEmpty { return (photos, []) }
        return (kept.sorted { $0.date < $1.date }, rejected.sorted { $0.photo.date < $1.photo.date })
    }

    private static func similar(_ a: PhotoItem, _ ia: Analysis, _ b: PhotoItem, _ ib: Analysis) -> Bool {
        let dt = abs(a.date.timeIntervalSince(b.date))
        guard dt < 900, let x = ia.print, let y = ib.print else { return false }
        var d: Float = 100
        guard (try? x.computeDistance(&d, to: y)) != nil else { return false }
        // L'échelle des distances dépend de la version de Vision
        if #available(iOS 17.0, *) {
            return d < (dt < 120 ? 0.5 : 0.35)
        }
        return d < (dt < 120 ? 11 : 8)
    }

    private static func analyze(_ path: String) -> Analysis {
        var out = Analysis()
        guard let cg = UIImage(contentsOfFile: path)?.cgImage else { return out }
        (out.sharpness, out.light) = measure(cg)
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])

        let fp = VNGenerateImageFeaturePrintRequest()
        if #available(iOS 17.0, *) { fp.revision = VNGenerateImageFeaturePrintRequestRevision2 }
        try? handler.perform([fp])
        out.print = fp.results?.first as? VNFeaturePrintObservation

        let faces = VNDetectFaceCaptureQualityRequest()
        try? handler.perform([faces])
        let q = (faces.results ?? []).compactMap { $0.faceCaptureQuality }
        if !q.isEmpty { out.face = Double(q.reduce(0, +)) / Double(q.count) }

        if #available(iOS 18.0, *) {
            let aes = VNCalculateImageAestheticsScoresRequest()
            try? handler.perform([aes])
            if let r = aes.results?.first {
                out.aesthetic = Double(r.overallScore)
                out.utility = r.isUtility
            }
        }
        return out
    }

    /// Netteté = variance du laplacien de la zone la plus nette (grille 4×4), pour ne pas
    /// pénaliser les grands ciels ou les fonds flous. Lumière = luminance moyenne.
    private static func measure(_ cg: CGImage) -> (Double, Double) {
        let w = 512
        let h = max(16, cg.height * w / max(cg.width, 1))
        var px = [UInt8](repeating: 0, count: w * h)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return (1000, 128) }
        let light = Double(px.reduce(0) { $0 + Int($1) }) / Double(px.count)
        var best = 0.0
        for ty in 0..<4 {
            for tx in 0..<4 {
                var sum = 0.0, sq = 0.0, n = 0.0
                for y in max(1, ty * h / 4)..<min(h - 1, (ty + 1) * h / 4) {
                    for x in max(1, tx * w / 4)..<min(w - 1, (tx + 1) * w / 4) {
                        let i = y * w + x
                        let around = Int(px[i - 1]) + Int(px[i + 1]) + Int(px[i - w]) + Int(px[i + w])
                        let v = Double(around - 4 * Int(px[i]))
                        sum += v; sq += v * v; n += 1
                    }
                }
                if n > 0 { best = max(best, sq / n - (sum / n) * (sum / n)) }
            }
        }
        return (best, light)
    }
}
