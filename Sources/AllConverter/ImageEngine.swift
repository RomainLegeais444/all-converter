import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers
import PDFKit
import Vision
import AppKit
import Accelerate

/// Images (ImageIO natif, RAW compris), WebP (cwebp), pages de PDF en images, OCR (Vision).
enum ImageEngine {

    // MARK: Image -> image
    static func convert(_ input: URL, to output: URL, ext: String, quality: Quality) throws {
        try write(try load(input, quality: quality), to: output, ext: ext, quality: quality)
    }

    static func load(_ input: URL, quality: Quality) throws -> CGImage {
        if input.pathExtension.lowercased() == "svg" { return try rasterizeSVG(input, quality: quality) }
        guard let src = CGImageSourceCreateWithURL(input as CFURL, nil) else {
            throw ConversionError("Image illisible")
        }
        // Taille réelle puis miniature à pleine taille : applique l'orientation EXIF.
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        let w = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h, 1),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw ConversionError("Impossible de décoder l'image")
        }
        return image
    }

    static func write(_ source: CGImage, to output: URL, ext: String, quality: Quality) throws {
        var image = source
        switch ext {
        case "jpg", "bmp", "pbm":
            image = flatten(image) ?? image
        case "ico":
            image = squared(image, side: min(256, max(image.width, image.height))) ?? image
        default: break
        }

        if ext == "webp" {
            try writeWebP(image, to: output, quality: quality)
            return
        }
        if ext == "icns" {
            try writeICNS(image, to: output)
            return
        }
        guard let uti = Formats.imageUTI(for: ext),
              let dest = CGImageDestinationCreateWithURL(output as CFURL, uti as CFString, 1, nil) else {
            throw ConversionError("Format \(ext.uppercased()) non pris en charge par ce Mac")
        }
        let q: Double = quality == .high ? 0.95 : (quality == .balanced ? 0.85 : 0.7)
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: q]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ConversionError("Écriture \(ext.uppercased()) impossible")
        }
    }

    private static func writeWebP(_ image: CGImage, to output: URL, quality: Quality) throws {
        guard let cwebp = Tools.find("cwebp") else {
            throw ConversionError("cwebp introuvable. Installe-le : brew install webp")
        }
        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }
        // PAM : pixels bruts avec transparence, le seul format lu par le cwebp embarqué (sans libpng).
        let pam = tmp.appendingPathComponent("in.pam")
        let head = "P7\nWIDTH \(image.width)\nHEIGHT \(image.height)\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n"
        try (Data(head.utf8) + Data(rgba(image, width: image.width, height: image.height))).write(to: pam)
        let qv = quality == .high ? "95" : (quality == .balanced ? "82" : "70")
        try runTool(cwebp, ["-quiet", "-mt", "-q", qv, pam.path, "-o", output.path], name: "cwebp")
    }

    static func runTool(_ exe: String, _ args: [String], name: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw ConversionError("\(name) a échoué") }
    }

    /// Pixels RVBA 8 bits en sRGB, transparence non prémultipliée.
    static func rgba(_ image: CGImage, width: Int, height: Int) throws -> [UInt8] {
        var px = [UInt8](repeating: 0, count: width * height * 4)
        let ok = px.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var buffer = vImage_Buffer(data: raw.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
            return vImageUnpremultiplyData_RGBA8888(&buffer, &buffer, vImage_Flags(kvImageNoFlags)) == kvImageNoError
        }
        guard ok else { throw ConversionError("Image trop grande pour la mémoire") }
        return px
    }

    /// Jeu d'icônes complet (16 à 1024 px) assemblé par iconutil, l'outil d'Apple.
    private static func writeICNS(_ image: CGImage, to output: URL) throws {
        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let set = tmp.appendingPathComponent("icon.iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let side = base * scale
                guard let img = squared(image, side: side) else { continue }
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                try write(img, to: set.appendingPathComponent(name), ext: "png", quality: .high)
            }
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        p.arguments = ["-c", "icns", set.path, "-o", output.path]
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw ConversionError("iconutil a échoué") }
    }

    /// Fond blanc pour les formats sans transparence.
    private static func flatten(_ image: CGImage) -> CGImage? {
        guard image.alphaInfo != .none, image.alphaInfo != .noneSkipFirst, image.alphaInfo != .noneSkipLast else { return image }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }

    /// Image centrée dans un carré transparent (icônes).
    private static func squared(_ image: CGImage, side: Int) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        let scale = Double(side) / Double(max(image.width, image.height))
        let w = Double(image.width) * scale, h = Double(image.height) * scale
        ctx.draw(image, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
        return ctx.makeImage()
    }

    /// SVG lu par macOS (NSImage), rendu en pixels : x4, x2 ou x1 selon la qualité.
    static func rasterizeSVG(_ url: URL, quality: Quality) throws -> CGImage {
        guard let img = NSImage(contentsOf: url), img.size.width > 0 else { throw ConversionError("SVG illisible") }
        let scale: CGFloat = quality == .high ? 4 : (quality == .balanced ? 2 : 1)
        let w = Int(img.size.width * scale), h = Int(img.size.height * scale)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ConversionError("Rendu SVG impossible")
        }
        let ns = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ns
        img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        guard let out = ctx.makeImage() else { throw ConversionError("Rendu SVG impossible") }
        return out
    }

    // MARK: PDF -> images (une par page)
    /// Renvoie le fichier écrit, ou le dossier si plusieurs pages.
    static func renderPDF(_ input: URL, to output: URL, ext: String, quality: Quality,
                          progress: (Double) -> Void) throws -> URL {
        guard let doc = PDFDocument(url: input) else { throw ConversionError("PDF illisible") }
        if doc.isLocked { throw ConversionError("PDF protégé par mot de passe") }
        let dpi: Double = quality == .high ? 300 : (quality == .balanced ? 200 : 110)
        let count = doc.pageCount
        guard count > 0 else { throw ConversionError("PDF vide") }

        var target = output
        var folder: URL? = nil
        if count > 1 {
            folder = try Paths.newFolder(output.deletingPathExtension())
        }
        for i in 0..<count {
            guard let page = doc.page(at: i) else { continue }
            let box = page.bounds(for: .mediaBox)
            let scale = dpi / 72
            let w = Int(box.width * scale), h = Int(box.height * scale)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: ctx)
            guard let img = ctx.makeImage() else { continue }
            if let folder {
                target = folder.appendingPathComponent(String(format: "page-%03d.%@", i + 1, ext))
            }
            try write(img, to: target, ext: ext, quality: quality)
            progress(Double(i + 1) / Double(count))
        }
        return folder ?? target
    }

    // MARK: OCR
    static func recognizeText(in input: URL, to output: URL) throws {
        let image: CGImage
        if input.pathExtension.lowercased() == "svg" {
            image = try rasterizeSVG(input, quality: .high)
        } else {
            guard let src = CGImageSourceCreateWithURL(input as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                throw ConversionError("Image illisible")
            }
            image = img
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        if lines.isEmpty { throw ConversionError("Aucun texte détecté") }
        try lines.joined(separator: "\n").write(to: output, atomically: true, encoding: .utf8)
    }
}
