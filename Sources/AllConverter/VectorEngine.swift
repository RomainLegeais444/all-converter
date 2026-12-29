import Foundation
import CoreGraphics

/// Image vers SVG : couleurs réduites à une palette, puis chaque couleur tracée par potrace et empilée.
/// Fait pour les logos, icônes et dessins ; une photo donne un effet « affiche ».
enum VectorEngine {
    static var potrace: String? { Tools.find("potrace") }

    static func convert(_ input: URL, to output: URL, quality: Quality, progress: (Double) -> Void) throws {
        guard let potrace else { throw ConversionError("potrace introuvable. Installe-le : brew install potrace") }
        let image = try ImageEngine.load(input, quality: quality)
        // Petite image agrandie (courbes plus justes), grande image bornée à 2000 px.
        let longest = Double(max(image.width, image.height))
        let scale = longest > 2000 ? 2000 / longest : min(4, max(1, 1600 / longest))
        let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
        let pixels = try ImageEngine.rgba(image, width: w, height: h)
        let limit = quality == .high ? 24 : (quality == .balanced ? 12 : 6)
        let (index, palette) = quantize(pixels, width: w, height: h, limit: limit)
        guard !palette.isEmpty else { throw ConversionError("Image entièrement transparente") }

        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let bitmap = tmp.appendingPathComponent("c.pbm"), traced = tmp.appendingPathComponent("c.svg")
        let stride = (w + 7) / 8
        var svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" width="\(image.width)" height="\(image.height)" viewBox="0 0 \(w) \(h)">

        """
        // La première couleur sert de fond à tout. Les autres débordent un peu sous les couleurs posées après elles :
        // aucun jour entre deux formes voisines, et aucune troisième couleur visible sur leur bord.
        let bleed = max(2, Int((2 * scale).rounded()))
        for (n, color) in palette.enumerated() {
            try Task.checkCancellation()
            var bits = [UInt8](repeating: 0, count: stride * h)
            let near = n == 0 ? [] : spread(index, of: UInt8(n), width: w, height: h, by: bleed)
            for y in 0..<h {
                for x in 0..<w {
                    let p = y * w + x, c = index[p]
                    if c != 255, n == 0 || c == n || (c > n && near[p]) { bits[y * stride + x / 8] |= 0x80 >> UInt8(x % 8) }
                }
            }
            try (Data("P4\n\(w) \(h)\n".utf8) + Data(bits)).write(to: bitmap)
            let hex = String(format: "#%02x%02x%02x", color.0, color.1, color.2)
            let speck = String(Int((3 * scale * scale).rounded()))
            try ImageEngine.runTool(potrace, ["-s", "-C", hex, "-t", speck, "-O", "0.3", "-o", traced.path, bitmap.path], name: "potrace")
            let text = try String(contentsOf: traced, encoding: .utf8)
            if text.contains("<path"), let a = text.range(of: "<g "), let b = text.range(of: "</g>", options: .backwards) {
                svg += text[a.lowerBound..<b.upperBound] + "\n"
            }
            progress(Double(n + 1) / Double(palette.count))
        }
        try (svg + "</svg>\n").write(to: output, atomically: true, encoding: .utf8)
    }

    /// Pixels à moins de `r` de la couleur `c` (carré), en deux passes : lignes puis colonnes.
    private static func spread(_ index: [UInt8], of c: UInt8, width w: Int, height h: Int, by r: Int) -> [Bool] {
        func pass(_ source: (Int) -> Bool, lines: Int, length: Int, at: (Int, Int) -> Int) -> [Bool] {
            var out = [Bool](repeating: false, count: w * h)
            for l in 0..<lines {
                var last = -r - 1
                for i in 0..<length { let p = at(l, i); if source(p) { last = i }; if i - last <= r { out[p] = true } }
                last = length + r + 1
                for i in stride(from: length - 1, through: 0, by: -1) { let p = at(l, i); if source(p) { last = i }; if last - i <= r { out[p] = true } }
            }
            return out
        }
        let rows = pass({ index[$0] == c }, lines: h, length: w) { $0 * w + $1 }
        return pass({ rows[$0] }, lines: w, length: h) { $1 * w + $0 }
    }

    /// Palette des couleurs franches (contours lissés ignorés), de la plus étendue à la plus petite. 255 = transparent.
    static func quantize(_ px: [UInt8], width w: Int, height h: Int, limit: Int) -> (index: [UInt8], palette: [(UInt8, UInt8, UInt8)]) {
        func bin(_ i: Int) -> Int { Int(px[i] >> 3) << 10 | Int(px[i + 1] >> 3) << 5 | Int(px[i + 2] >> 3) }
        func near(_ a: Int, _ b: Int) -> Bool {
            px[b + 3] >= 128 && abs(Int(px[a]) - Int(px[b])) + abs(Int(px[a + 1]) - Int(px[b + 1])) + abs(Int(px[a + 2]) - Int(px[b + 2])) <= 12
        }
        struct Bin { var n = 0.0, r = 0.0, g = 0.0, b = 0.0 }
        var flat = [Bin](repeating: Bin(), count: 32768), all = flat
        var flatCount = 0, opaque = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                guard px[i + 3] >= 128 else { continue }
                opaque += 1
                let k = bin(i), r = Double(px[i]), g = Double(px[i + 1]), b = Double(px[i + 2])
                all[k].n += 1; all[k].r += r; all[k].g += g; all[k].b += b
                if x + 1 < w, y + 1 < h, near(i, i + 4), near(i, i + 4 * w) {
                    flatCount += 1
                    flat[k].n += 1; flat[k].r += r; flat[k].g += g; flat[k].b += b
                }
            }
        }
        guard opaque > 0 else { return ([UInt8](repeating: 255, count: w * h), []) }
        let bins = (flatCount * 20 > opaque ? flat : all).filter { $0.n > 0 }.map { ($0.n, $0.r / $0.n, $0.g / $0.n, $0.b / $0.n) }
        let total = bins.reduce(0) { $0 + $1.0 }
        typealias C = (Double, Double, Double)
        func d2(_ a: C, _ b: C) -> Double {
            let r = a.0 - b.0, g = a.1 - b.1, u = a.2 - b.2
            return 0.9 * r * r + 1.5 * g * g + 0.6 * u * u
        }
        // Départ : la couleur la plus étendue, puis à chaque fois celle qui manque le plus.
        let first = bins.max { $0.0 < $1.0 }!
        var centers: [C] = [(first.1, first.2, first.3)]
        while centers.count < limit {
            var best = 0.0, pick: C?
            for b in bins where b.0 > total * 0.0003 {
                let c: C = (b.1, b.2, b.3)
                let d = centers.map { d2($0, c) }.min()!
                if d > 900, d * b.0 > best { best = d * b.0; pick = c }
            }
            guard let pick else { break }
            centers.append(pick)
        }
        func nearest(_ c: C) -> Int {
            var best = Double.infinity, k = 0
            for (i, p) in centers.enumerated() { let d = d2(p, c); if d < best { best = d; k = i } }
            return k
        }
        for _ in 0..<8 {
            var sums = [Bin](repeating: Bin(), count: centers.count)
            for b in bins {
                let k = nearest((b.1, b.2, b.3))
                sums[k].n += b.0; sums[k].r += b.0 * b.1; sums[k].g += b.0 * b.2; sums[k].b += b.0 * b.3
            }
            for (k, s) in sums.enumerated() where s.n > 0 { centers[k] = (s.r / s.n, s.g / s.n, s.b / s.n) }
        }
        var lut = [Int](repeating: 0, count: 32768), area = [Double](repeating: 0, count: centers.count)
        for k in 0..<32768 where all[k].n > 0 {
            let s = all[k]
            lut[k] = nearest((s.r / s.n, s.g / s.n, s.b / s.n))
            area[lut[k]] += s.n
        }
        let order = centers.indices.filter { area[$0] > 0 }.sorted { area[$0] > area[$1] }
        var rank = [UInt8](repeating: 0, count: centers.count)
        for (r, k) in order.enumerated() { rank[k] = UInt8(r) }
        var index = [UInt8](repeating: 255, count: w * h)
        for p in 0..<(w * h) where px[p * 4 + 3] >= 128 { index[p] = rank[lut[bin(p * 4)]] }
        func byte(_ v: Double) -> UInt8 { UInt8(min(255, max(0, v.rounded()))) }
        return (index, order.map { (byte(centers[$0].0), byte(centers[$0].1), byte(centers[$0].2)) })
    }
}
