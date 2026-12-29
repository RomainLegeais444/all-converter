import XCTest
import ImageIO
import PDFKit
import CoreText
@testable import AllConverter

final class ConversionTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ACTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func write(_ name: String, _ text: String) throws -> URL {
        let u = dir.appendingPathComponent(name)
        try text.write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    // MARK: Détection et nommage
    func testKindDetection() {
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.MOV")), .video)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.flac")), .audio)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.heic")), .image)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.cr2")), .image)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.pdf")), .pdf)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.docx")), .document)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.xlsx")), .data)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.srt")), .subtitle)
        XCTAssertEqual(Formats.kind(of: URL(fileURLWithPath: "/x/a.7z")), .archive)
    }

    func testUniqueOutputNeverOverwrites() throws {
        let input = try write("a.txt", "x")
        _ = try write("a.md", "existe")
        XCTAssertEqual(Paths.uniqueOutput(for: input, ext: "md", in: dir).lastPathComponent, "a (1).md")
        XCTAssertEqual(Paths.uniqueOutput(for: input, ext: "txt", in: dir).lastPathComponent, "a (1).txt")
    }

    func testFormatIDsAreUnique() {
        let all = Formats.video + Formats.audio + Formats.image + Formats.frames + Formats.documents + Formats.pandocDocs + Formats.kindle + [Formats.ocr, Formats.pdfPages, Formats.vector] + Formats.data + Formats.subtitles + Formats.archives
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
    }

    // MARK: Données
    func testCSVParsingQuotesAndSemicolons() {
        let rows = DataEngine.parseDelimited("nom;ville\n\"Bob; Jr\";\"Lyon \"\"centre\"\"\"\n", separator: ";")
        XCTAssertEqual(rows, [["nom", "ville"], ["Bob; Jr", "Lyon \"centre\""]])
    }

    func testCSVToJSONToXLSXRoundTrip() throws {
        let csv = try write("t.csv", "nom;age\nAlice;30\n\"Bob, Jr\";25\n")
        let json = dir.appendingPathComponent("t.json")
        try DataEngine.convert(csv, to: json, ext: "json")
        let arr = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as! [[String: Any]]
        XCTAssertEqual(arr.count, 2)
        XCTAssertEqual(arr[1]["nom"] as? String, "Bob, Jr")
        XCTAssertEqual(arr[0]["age"] as? Int, 30)

        let xlsx = dir.appendingPathComponent("t.xlsx")
        try DataEngine.convert(csv, to: xlsx, ext: "xlsx")
        XCTAssertEqual(try XLSX.read(xlsx), [["nom", "age"], ["Alice", "30"], ["Bob, Jr", "25"]])
    }

    func testYAMLDump() {
        let y = YAML.dump([["nom": "Alice", "tags": ["a", "b"], "vide": NSNull()]] as [Any])
        XCTAssertEqual(y, "- nom: Alice\n  tags:\n    - a\n    - b\n  vide: null")
    }

    // MARK: Documents
    func testMarkdownToHTML() {
        let html = Markdown.toHTML("# Titre\n\nUn **gras** et [lien](https://x.fr).\n\n- un\n- deux")
        XCTAssertTrue(html.contains("<h1>Titre</h1>"))
        XCTAssertTrue(html.contains("<b>gras</b>"))
        XCTAssertTrue(html.contains("<a href=\"https://x.fr\">lien</a>"))
        XCTAssertTrue(html.contains("<ul>\n<li>un</li>\n<li>deux</li>\n</ul>"))
    }

    @MainActor
    func testMarkdownToDocxAndPDF() throws {
        let md = try write("n.md", "# Titre\n\nTexte **gras**.\n")
        let docx = dir.appendingPathComponent("n.docx")
        try DocumentEngine.convert(md, to: docx, ext: "docx")
        let back = try DocumentEngine.load(docx).string
        XCTAssertTrue(back.contains("Titre") && back.contains("gras"))

        let pdf = dir.appendingPathComponent("n.pdf")
        try DocumentEngine.convert(md, to: pdf, ext: "pdf")
        let text = try DocumentEngine.load(pdf).string
        XCTAssertTrue(text.contains("Titre"))
    }

    // MARK: Images
    private func makePNG() throws -> URL {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 64, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.5))
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 40))
        let url = dir.appendingPathComponent("p.png")
        try ImageEngine.write(ctx.makeImage()!, to: url, ext: "png", quality: .high)
        return url
    }

    func testImageConversions() throws {
        let png = try makePNG()
        for ext in ["jpg", "heic", "tiff", "ico", "icns", "pdf"] {
            let out = dir.appendingPathComponent("p.\(ext)")
            try ImageEngine.convert(png, to: out, ext: ext, quality: .balanced)
            let size = (try out.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            XCTAssertGreaterThan(size, 0, ext)
        }
        let src = CGImageSourceCreateWithURL(dir.appendingPathComponent("p.jpg") as CFURL, nil)!
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [CFString: Any]
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 64)
    }

    // MARK: Média (ffmpeg)
    func testAudioAndVideoConversion() async throws {
        guard let ffmpeg = MediaEngine.ffmpeg else { throw XCTSkip("ffmpeg absent") }
        let mov = dir.appendingPathComponent("v.mov")
        try await Shell.run(ffmpeg, ["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=321x181:rate=25", "-f", "lavfi", "-i", "sine", "-t", "1", "-pix_fmt", "yuv420p", mov.path])
        for id in ["vid.mp4", "vid.webm", "aud.mp3", "aud.flac", "frame.jpg", "vid.gif"] {
            let f = Formats.all(id: id)!
            let out = dir.appendingPathComponent("out-\(id).\(f.ext)")
            try await MediaEngine.convert(mov, to: out, format: f, quality: .small) { _ in }
            XCTAssertTrue(FileManager.default.fileExists(atPath: out.path), id)
        }
    }

    // MARK: Archives
    func testArchiveRepack() async throws {
        let folder = dir.appendingPathComponent("dossier")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "a".write(to: folder.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let zip = dir.appendingPathComponent("d.zip")
        try await ArchiveEngine.convert(folder, kind: .folder, to: zip, ext: "zip")
        let seven = dir.appendingPathComponent("d.7z")
        try await ArchiveEngine.convert(zip, kind: .archive, to: seven, ext: "7z")
        let list = try await Shell.run("/usr/bin/tar", ["-tf", seven.path])
        XCTAssertTrue(list.contains("dossier/a.txt"))
    }

    // MARK: Compression vidéo
    func testVideoCompressionHitsTargetSizeAndHeight() async throws {
        guard let ffmpeg = MediaEngine.ffmpeg else { throw XCTSkip("ffmpeg absent") }
        let mov = dir.appendingPathComponent("big.mov")
        try await Shell.run(ffmpeg, ["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30,noise=alls=10:allf=t",
                                     "-f", "lavfi", "-i", "sine", "-t", "6", "-c:v", "libx264", "-crf", "14", "-pix_fmt", "yuv420p", mov.path])
        var opts = VideoOptions()
        opts.targetMB = 1
        opts.maxHeight = 480
        let out = dir.appendingPathComponent("small.mp4")
        try await MediaEngine.convert(mov, to: out, format: Formats.all(id: "vid.mp4")!, quality: .balanced, options: opts) { _ in }
        let mb = Double(try out.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) / 1_048_576
        XCTAssertLessThan(mb, 1.1)
        XCTAssertGreaterThan(mb, 0.7)
        let dims = try await Shell.run(MediaEngine.ffprobe!, ["-v", "error", "-select_streams", "v", "-show_entries", "stream=height", "-of", "csv=p=0", out.path])
        XCTAssertEqual(dims.trimmingCharacters(in: .whitespacesAndNewlines), "480")
    }

    func testTargetSizeTooSmallIsRefused() async throws {
        guard let ffmpeg = MediaEngine.ffmpeg else { throw XCTSkip("ffmpeg absent") }
        let mov = dir.appendingPathComponent("v.mov")
        try await Shell.run(ffmpeg, ["-v", "error", "-f", "lavfi", "-i", "testsrc2", "-t", "10", "-pix_fmt", "yuv420p", mov.path])
        var opts = VideoOptions(); opts.targetMB = 0.01
        let out = dir.appendingPathComponent("x.mp4")
        do {
            try await MediaEngine.convert(mov, to: out, format: Formats.all(id: "vid.mp4")!, quality: .balanced, options: opts) { _ in }
            XCTFail("aurait dû refuser")
        } catch let e as ConversionError {
            XCTAssertTrue(e.message.contains("trop petit"))
        }
    }

    // MARK: SVG, pandoc, LibreOffice
    func testSVGRasterization() throws {
        let svg = try write("l.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"50\" height=\"20\"><rect width=\"50\" height=\"20\" fill=\"red\"/></svg>")
        let png = dir.appendingPathComponent("l.png")
        try ImageEngine.convert(svg, to: png, ext: "png", quality: .balanced)
        let src = CGImageSourceCreateWithURL(png as CFURL, nil)!
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [CFString: Any]
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 100) // x2 en qualité équilibrée
    }

    @MainActor
    func testPandocRoutes() async throws {
        guard Formats.hasPandoc else { throw XCTSkip("pandoc absent") }
        let md = try write("n.md", "# Titre\n\nTexte **gras**.\n")
        for id in ["pan.epub", "pan.pptx", "pan.tex", "doc.pdf"] {
            let f = Formats.all(id: id)!
            let out = dir.appendingPathComponent("n-\(f.id).\(f.ext)")
            try await Converter.convertDocument(md, to: out, format: f)
            XCTAssertTrue(FileManager.default.fileExists(atPath: out.path), id)
        }
        let tex = try write("d.tex", "\\documentclass{article}\\begin{document}\\section{Intro}Bonjour.\\end{document}\n")
        let docx = dir.appendingPathComponent("d.docx")
        try await Converter.convertDocument(tex, to: docx, format: Formats.all(id: "doc.docx")!)
        XCTAssertTrue(try DocumentEngine.load(docx).string.contains("Bonjour"))
    }

    func testLibreOfficeSpreadsheet() async throws {
        guard Formats.hasOffice else { throw XCTSkip("LibreOffice absent") }
        let csv = try write("t.csv", "nom,age\nAlice,30\n")
        let xlsx = dir.appendingPathComponent("t.xlsx")
        try DataEngine.convert(csv, to: xlsx, ext: "xlsx")
        let xls = dir.appendingPathComponent("t.xls")
        try await OfficeEngine.convert(xlsx, to: xls, ext: "xls")
        let ods = dir.appendingPathComponent("t.ods")
        try await OfficeEngine.convert(xls, to: ods, ext: "ods")
        XCTAssertTrue(FileManager.default.fileExists(atPath: ods.path))
    }

    // MARK: PDF
    private func makePDF(_ name: String, texts: [String]) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var box = CGRect(x: 0, y: 0, width: 300, height: 200)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for t in texts {
            ctx.beginPDFPage(nil)
            ctx.textPosition = CGPoint(x: 40, y: 100)
            let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): font])), ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }
    private func pages(_ url: URL) -> [String] {
        let d = PDFDocument(url: url)!
        return (0..<d.pageCount).map { (d.page(at: $0)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    func testPDFMergeKeepsOrderAndOriginals() throws {
        let a = try makePDF("a.pdf", texts: ["un", "deux"]), b = try makePDF("b.pdf", texts: ["trois"])
        let before = try Data(contentsOf: a)
        let out = dir.appendingPathComponent("m.pdf")
        try PDFEngine.merge([PDFEngine.open(b), PDFEngine.open(a)], to: out)
        XCTAssertEqual(pages(out), ["trois", "un", "deux"])
        XCTAssertEqual(try Data(contentsOf: a), before)
    }

    @MainActor
    func testPDFSplitUsesNewFolder() async throws {
        let a = try makePDF("a.pdf", texts: ["un", "deux"])
        let first = try await Converter.run(job: Job(url: a), format: Formats.pdfPages, quality: .balanced, folder: nil)
        let second = try await Converter.run(job: Job(url: a), format: Formats.pdfPages, quality: .balanced, folder: nil)
        XCTAssertEqual([first, second].map(\.lastPathComponent), ["a", "a (1)"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
        XCTAssertEqual(pages(second.appendingPathComponent("page-002.pdf")), ["deux"])
        XCTAssertThrowsError(try PDFEngine.split(makePDF("s.pdf", texts: ["seul"]), in: dir) { _ in })
    }

    @MainActor
    func testMergeFromListMarksLockedPDF() async throws {
        let a = try makePDF("a.pdf", texts: ["un"])
        let locked = dir.appendingPathComponent("verrou.pdf")
        PDFDocument(url: a)!.write(to: locked, withOptions: [.userPasswordOption: "x", .ownerPasswordOption: "y"])
        let model = AppModel()
        model.revealWhenDone = false
        model.add([a, locked])
        model.mergePDFs()
        while model.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.jobs[0].status, .waiting)
        XCTAssertEqual(model.jobs[1].status, .failed("PDF protégé par mot de passe"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("PDF fusionné.pdf").path))
    }

    // MARK: Vectorisation et WebP
    func testVectorizeKeepsColorsAndTransparency() throws {
        guard Formats.hasPotrace else { throw XCTSkip("potrace absent") }
        let svg = try write("l.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"200\" height=\"100\"><circle cx=\"50\" cy=\"50\" r=\"40\" fill=\"#e02020\"/><rect x=\"110\" y=\"10\" width=\"80\" height=\"80\" fill=\"#2040c0\"/></svg>")
        let png = dir.appendingPathComponent("l.png"), out = dir.appendingPathComponent("v.svg"), back = dir.appendingPathComponent("b.png")
        try ImageEngine.convert(svg, to: png, ext: "png", quality: .small)
        try VectorEngine.convert(png, to: out, quality: .balanced) { _ in }
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8).components(separatedBy: "<g ").count - 1, 2)
        try ImageEngine.convert(out, to: back, ext: "png", quality: .small)
        let px = try ImageEngine.rgba(ImageEngine.load(back, quality: .small), width: 200, height: 100)
        func at(_ x: Int, _ y: Int) -> [Int] { (0..<4).map { Int(px[(y * 200 + x) * 4 + $0]) } }
        for (found, wanted) in [(at(50, 50), [224, 32, 32, 255]), (at(150, 50), [32, 64, 192, 255])] {
            for (f, w) in zip(found, wanted) { XCTAssertLessThan(abs(f - w), 8, "\(found)") }
        }
        XCTAssertEqual(at(100, 5)[3], 0)
    }

    func testWebPKeepsTransparency() throws {
        guard Tools.find("cwebp") != nil else { throw XCTSkip("cwebp absent") }
        let out = dir.appendingPathComponent("p.webp")
        try ImageEngine.convert(makePNG(), to: out, ext: "webp", quality: .high)
        let px = try ImageEngine.rgba(ImageEngine.load(out, quality: .high), width: 64, height: 40)
        XCTAssertGreaterThan(px[0], 245)
        XCTAssertLessThan(abs(Int(px[3]) - 128), 3)
    }
}
