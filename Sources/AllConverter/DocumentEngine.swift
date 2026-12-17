import AppKit
import PDFKit

/// Documents texte : moteur natif de macOS (celui de TextEdit) + Markdown + PDF.
@MainActor
enum DocumentEngine {

    static func convert(_ input: URL, to output: URL, ext: String) throws {
        let attr = try load(input)
        try write(attr, to: output, ext: ext)
    }

    // MARK: Lecture
    static func load(_ url: URL) throws -> NSAttributedString {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "pdf":
            guard let doc = PDFDocument(url: url) else { throw ConversionError("PDF illisible") }
            if doc.isLocked { throw ConversionError("PDF protégé par mot de passe") }
            let result = NSMutableAttributedString()
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i) else { continue }
                if let a = page.attributedString { result.append(a) }
                if i < doc.pageCount - 1 { result.append(NSAttributedString(string: "\n\n")) }
            }
            if result.length == 0 {
                throw ConversionError("Ce PDF ne contient pas de texte (scan) : convertis-le d'abord en PNG puis en Texte (OCR)")
            }
            return result
        case "md", "markdown":
            let text = try readText(url)
            let html = Markdown.toHTML(text)
            return try fromHTML(html)
        case "txt", "text", "log":
            let text = try readText(url)
            return NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 12)])
        default:
            do {
                return try NSAttributedString(url: url, options: [:], documentAttributes: nil)
            } catch {
                throw ConversionError("Document illisible : \(error.localizedDescription)")
            }
        }
    }

    private static func readText(_ url: URL) throws -> String {
        var enc = String.Encoding.utf8
        if let s = try? String(contentsOf: url, usedEncoding: &enc) { return s }
        if let s = try? String(contentsOf: url, encoding: .isoLatin1) { return s }
        throw ConversionError("Encodage du texte non reconnu")
    }

    static func fromHTML(_ html: String) throws -> NSAttributedString {
        let full = "<html><head><meta charset=\"utf-8\"><style>body{font-family:-apple-system,Helvetica;font-size:12pt}pre,code{font-family:Menlo;font-size:10.5pt}</style></head><body>\(html)</body></html>"
        return try NSAttributedString(data: Data(full.utf8),
                                      options: [.documentType: NSAttributedString.DocumentType.html,
                                                .characterEncoding: String.Encoding.utf8.rawValue],
                                      documentAttributes: nil)
    }

    // MARK: Écriture
    static func write(_ attr: NSAttributedString, to url: URL, ext: String) throws {
        let range = NSRange(location: 0, length: attr.length)
        func data(_ type: NSAttributedString.DocumentType) throws -> Data {
            try attr.data(from: range, documentAttributes: [.documentType: type])
        }
        switch ext {
        case "txt":
            try attr.string.write(to: url, atomically: true, encoding: .utf8)
        case "rtf":
            try data(.rtf).write(to: url)
        case "rtfd":
            let wrapper = try attr.fileWrapper(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
            try wrapper.write(to: url, options: .atomic, originalContentsURL: nil)
        case "doc":
            try data(.docFormat).write(to: url)
        case "docx":
            try data(.officeOpenXML).write(to: url)
        case "odt":
            try data(.openDocument).write(to: url)
        case "html":
            try data(.html).write(to: url)
        case "webarchive":
            try data(.webArchive).write(to: url)
        case "md":
            try Markdown.fromAttributed(attr).write(to: url, atomically: true, encoding: .utf8)
        case "pdf":
            try writePDF(attr, to: url)
        default:
            throw ConversionError("Sortie \(ext) non gérée")
        }
    }

    /// Mise en page A4 paginée, marges 2 cm, rendu clair même en mode sombre.
    private static func writePDF(_ attr: NSAttributedString, to url: URL) throws {
        let info = NSPrintInfo(dictionary: [.jobSavingURL: url])
        info.paperSize = NSSize(width: 595.28, height: 841.89)
        let margin: CGFloat = 56.7
        info.topMargin = margin; info.bottomMargin = margin
        info.leftMargin = margin; info.rightMargin = margin
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save

        let width = info.paperSize.width - 2 * margin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.appearance = NSAppearance(named: .aqua)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        view.backgroundColor = .white
        view.drawsBackground = true

        // Texte sans couleur explicite : noir.
        let colored = NSMutableAttributedString(attributedString: attr)
        colored.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: colored.length)) { value, r, _ in
            if value == nil { colored.addAttribute(.foregroundColor, value: NSColor.black, range: r) }
        }
        view.textStorage?.setAttributedString(colored)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        let used = view.layoutManager?.usedRect(for: view.textContainer!).height ?? 100
        view.frame.size.height = max(used + 20, 100)

        let op = NSPrintOperation(view: view, printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        guard op.run(), FileManager.default.fileExists(atPath: url.path) else {
            throw ConversionError("Création du PDF impossible")
        }
    }
}

/// Markdown minimal mais propre : titres, gras, italique, code, listes, citations, liens, images.
enum Markdown {
    static func toHTML(_ md: String) -> String {
        var html: [String] = []
        var inCode = false, inUL = false, inOL = false, para: [String] = []

        func closeLists() {
            if inUL { html.append("</ul>"); inUL = false }
            if inOL { html.append("</ol>"); inOL = false }
        }
        func flushPara() {
            if !para.isEmpty { html.append("<p>\(inline(para.joined(separator: " ")))</p>"); para = [] }
        }

        for raw in md.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                flushPara(); closeLists()
                html.append(inCode ? "</code></pre>" : "<pre><code>")
                inCode.toggle(); continue
            }
            if inCode { html.append(escape(raw)); continue }
            if line.isEmpty { flushPara(); closeLists(); continue }

            if let m = line.firstMatch(of: /^(#{1,6})\s+(.*)$/) {
                flushPara(); closeLists()
                let n = m.1.count
                html.append("<h\(n)>\(inline(String(m.2)))</h\(n)>")
            } else if line.firstMatch(of: /^([-*_])\1{2,}$/) != nil {
                flushPara(); closeLists(); html.append("<hr>")
            } else if let m = line.firstMatch(of: /^[-*+]\s+(.*)$/) {
                flushPara()
                if inOL { html.append("</ol>"); inOL = false }
                if !inUL { html.append("<ul>"); inUL = true }
                html.append("<li>\(inline(String(m.1)))</li>")
            } else if let m = line.firstMatch(of: /^\d+[.)]\s+(.*)$/) {
                flushPara()
                if inUL { html.append("</ul>"); inUL = false }
                if !inOL { html.append("<ol>"); inOL = true }
                html.append("<li>\(inline(String(m.1)))</li>")
            } else if let m = line.firstMatch(of: /^>\s?(.*)$/) {
                flushPara(); closeLists()
                html.append("<blockquote>\(inline(String(m.1)))</blockquote>")
            } else {
                closeLists(); para.append(line)
            }
        }
        flushPara(); closeLists()
        if inCode { html.append("</code></pre>") }
        return html.joined(separator: "\n")
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func inline(_ s: String) -> String {
        var t = escape(s)
        t = t.replacing(/`([^`]+)`/) { "<code>\($0.1)</code>" }
        t = t.replacing(/!\[([^\]]*)\]\(([^)]+)\)/) { "<img alt=\"\($0.1)\" src=\"\($0.2)\">" }
        t = t.replacing(/\[([^\]]+)\]\(([^)]+)\)/) { "<a href=\"\($0.2)\">\($0.1)</a>" }
        t = t.replacing(/\*\*([^*]+)\*\*|__([^_]+)__/) { "<b>\($0.1 ?? $0.2 ?? "")</b>" }
        t = t.replacing(/\*([^*]+)\*|\b_([^_]+)_\b/) { "<i>\($0.1 ?? $0.2 ?? "")</i>" }
        t = t.replacing(/~~([^~]+)~~/) { "<s>\($0.1)</s>" }
        return t
    }

    /// Texte enrichi -> Markdown : titres (taille de police), gras, italique, liens, listes.
    static func fromAttributed(_ attr: NSAttributedString) -> String {
        let ns = attr.string as NSString
        var out: [String] = []
        var base: CGFloat = 12
        // Taille de police la plus fréquente = corps de texte.
        var sizes: [CGFloat: Int] = [:]
        attr.enumerateAttribute(.font, in: NSRange(location: 0, length: attr.length)) { v, r, _ in
            if let f = v as? NSFont { sizes[f.pointSize, default: 0] += r.length }
        }
        if let top = sizes.max(by: { $0.value < $1.value }) { base = top.key }

        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byParagraphs) { _, pr, _, _ in
            guard pr.length > 0 else { out.append(""); return }
            var line = ""
            var maxSize: CGFloat = 0
            attr.enumerateAttributes(in: pr) { attrs, r, _ in
                var piece = ns.substring(with: r)
                let font = attrs[.font] as? NSFont
                maxSize = max(maxSize, font?.pointSize ?? base)
                let traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []
                let trimmed = piece.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    if traits.contains(.boldFontMask) { piece = piece.replacingOccurrences(of: trimmed, with: "**\(trimmed)**") }
                    if traits.contains(.italicFontMask) { piece = piece.replacingOccurrences(of: trimmed, with: "*\(trimmed)*") }
                    if let link = attrs[.link] {
                        let href = (link as? URL)?.absoluteString ?? "\(link)"
                        piece = "[\(trimmed)](\(href))"
                    }
                }
                line += piece
            }
            // Listes natives (TextEdit/Word) : "\t•\t" ou "\t1\t".
            if let m = line.firstMatch(of: /^\t*[•◦▪‣–-]\t(.*)$/) ?? line.firstMatch(of: /^\s*[•◦▪‣]\s+(.*)$/) { line = "- \(m.1)" }
            else if let m = line.firstMatch(of: /^\t*(\d+)[.)]?\t(.*)$/) { line = "\(m.1). \(m.2)" }
            line = line.replacingOccurrences(of: "\t", with: " ")
            let ratio = maxSize / base
            let plain = line.replacingOccurrences(of: "**", with: "")
            if ratio >= 1.25, plain.count < 120, !line.hasPrefix("- ") {
                let level = ratio >= 1.9 ? 1 : (ratio >= 1.5 ? 2 : 3)
                line = String(repeating: "#", count: level) + " " + plain
            }
            out.append(line)
        }
        // Une ligne vide entre paragraphes, sauf entre items de liste.
        var result: [String] = []
        for (i, l) in out.enumerated() {
            result.append(l)
            let next = i + 1 < out.count ? out[i + 1] : ""
            let isItem: (String) -> Bool = { $0.hasPrefix("- ") || $0.firstMatch(of: /^\d+\.\s/) != nil }
            if !l.isEmpty, !next.isEmpty, !(isItem(l) && isItem(next)) { result.append("") }
        }
        return result.joined(separator: "\n").replacing(/\n{3,}/, with: "\n\n") + "\n"
    }
}
