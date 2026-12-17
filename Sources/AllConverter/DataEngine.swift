import Foundation

/// JSON, CSV, TSV, Property List, YAML (écriture), Excel XLSX (lecture + écriture).
enum DataEngine {

    /// Représentation pivot : soit un tableau (en-têtes + lignes), soit un arbre libre (JSON/plist).
    enum Value {
        case table(headers: [String], rows: [[String]])
        case tree(Any)
    }

    static func convert(_ input: URL, to output: URL, ext: String) throws {
        let value = try load(input)
        try write(value, to: output, ext: ext)
    }

    // MARK: Lecture
    static func load(_ url: URL) throws -> Value {
        switch url.pathExtension.lowercased() {
        case "json":
            let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url), options: [.fragmentsAllowed])
            return .tree(obj)
        case "plist":
            let obj = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
            return .tree(obj)
        case "csv":
            return table(parseDelimited(try text(url), separator: detectSeparator(try text(url))))
        case "tsv":
            return table(parseDelimited(try text(url), separator: "\t"))
        case "xlsx":
            return table(try XLSX.read(url))
        default:
            throw ConversionError("Format de données non reconnu")
        }
    }

    private static func text(_ url: URL) throws -> String {
        var enc = String.Encoding.utf8
        if let s = try? String(contentsOf: url, usedEncoding: &enc) { return s }
        return try String(contentsOf: url, encoding: .isoLatin1)
    }

    private static func table(_ rows: [[String]]) -> Value {
        guard let first = rows.first else { return .table(headers: [], rows: []) }
        return .table(headers: first, rows: Array(rows.dropFirst()))
    }

    /// CSV français (point-virgule) ou anglais (virgule).
    private static func detectSeparator(_ s: String) -> Character {
        let firstLine = s.prefix { $0 != "\n" }
        let semi = firstLine.filter { $0 == ";" }.count
        let comma = firstLine.filter { $0 == "," }.count
        return semi > comma ? ";" : ","
    }

    static func parseDelimited(_ s: String, separator: Character) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var inQuotes = false
        var chars = Array(s)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else { field.append(c) }
            } else if c == "\"" {
                inQuotes = true
            } else if c == separator {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r\n" || c == "\r" {
                row.append(field); field = ""
                rows.append(row); row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows.filter { !($0.count == 1 && $0[0].isEmpty) }
    }

    // MARK: Conversions de forme
    private static func asTable(_ v: Value) throws -> (headers: [String], rows: [[String]]) {
        switch v {
        case let .table(h, r): return (h, r)
        case let .tree(obj):
            var list: [Any]
            if let a = obj as? [Any] { list = a }
            else if let d = obj as? [String: Any] {
                // Un objet contenant un seul tableau : on prend ce tableau.
                if d.count == 1, let a = d.values.first as? [Any] { list = a } else { list = [d] }
            } else { list = [obj] }
            var headers: [String] = []
            var seen = Set<String>()
            for item in list {
                if let d = item as? [String: Any] {
                    for k in d.keys.sorted() where !seen.contains(k) { seen.insert(k); headers.append(k) }
                }
            }
            if headers.isEmpty {
                return (["valeur"], list.map { [cell($0)] })
            }
            let rows = list.map { item -> [String] in
                let d = item as? [String: Any] ?? [:]
                return headers.map { d[$0].map(cell) ?? "" }
            }
            return (headers, rows)
        }
    }

    private static func cell(_ v: Any) -> String {
        switch v {
        case is NSNull: return ""
        case let s as String: return s
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return n.stringValue
        case let d as Date: return ISO8601DateFormatter().string(from: d)
        default:
            if JSONSerialization.isValidJSONObject(v), let data = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]) {
                return String(decoding: data, as: UTF8.self)
            }
            return "\(v)"
        }
    }

    private static func asTree(_ v: Value) -> Any {
        switch v {
        case let .tree(obj): return obj
        case let .table(h, rows):
            return rows.map { r -> [String: Any] in
                var d: [String: Any] = [:]
                for (i, key) in h.enumerated() { d[key.isEmpty ? "col\(i + 1)" : key] = typed(i < r.count ? r[i] : "") }
                return d
            }
        }
    }

    /// "12" -> nombre, "true" -> booléen, sinon texte.
    private static func typed(_ s: String) -> Any {
        if s == "true" { return true }
        if s == "false" { return false }
        if let i = Int(s), String(i) == s { return i }
        if let d = Double(s), s.contains("."), !s.hasPrefix("0") || s.hasPrefix("0.") { return d }
        return s
    }

    // MARK: Écriture
    static func write(_ value: Value, to url: URL, ext: String) throws {
        switch ext {
        case "json":
            let data = try JSONSerialization.data(withJSONObject: asTree(value), options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
            try data.write(to: url)
        case "plist":
            let data = try PropertyListSerialization.data(fromPropertyList: plistSafe(asTree(value)), format: .xml, options: 0)
            try data.write(to: url)
        case "csv", "tsv":
            let t = try asTable(value)
            let sep = ext == "csv" ? "," : "\t"
            let lines = ([t.headers] + t.rows).map { $0.map { escape($0, sep: sep) }.joined(separator: sep) }
            try ("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").write(to: url, atomically: true, encoding: .utf8)
        case "yaml":
            try (YAML.dump(asTree(value)) + "\n").write(to: url, atomically: true, encoding: .utf8)
        case "xlsx":
            let t = try asTable(value)
            try XLSX.write([t.headers] + t.rows, to: url)
        default:
            throw ConversionError("Sortie \(ext) non gérée")
        }
    }

    private static func escape(_ s: String, sep: String) -> String {
        if s.contains(sep) || s.contains("\"") || s.contains("\n") || s.contains("\r") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    /// Les plist refusent null : on le remplace par une chaîne vide.
    private static func plistSafe(_ v: Any) -> Any {
        switch v {
        case is NSNull: return ""
        case let a as [Any]: return a.map(plistSafe)
        case let d as [String: Any]: return d.mapValues(plistSafe)
        default: return v
        }
    }
}

enum YAML {
    static func dump(_ v: Any, indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent)
        switch v {
        case let d as [String: Any]:
            if d.isEmpty { return pad + "{}" }
            return d.keys.sorted().map { k in
                let val = d[k]!
                if isScalar(val) { return "\(pad)\(key(k)): \(scalar(val))" }
                if let a = val as? [Any], a.isEmpty { return "\(pad)\(key(k)): []" }
                if let dd = val as? [String: Any], dd.isEmpty { return "\(pad)\(key(k)): {}" }
                return "\(pad)\(key(k)):\n" + dump(val, indent: indent + 1)
            }.joined(separator: "\n")
        case let a as [Any]:
            if a.isEmpty { return pad + "[]" }
            return a.map { item in
                if isScalar(item) { return "\(pad)- \(scalar(item))" }
                let inner = dump(item, indent: indent + 1)
                let trimmed = inner.drop(while: { $0 == " " })
                return "\(pad)- " + trimmed
            }.joined(separator: "\n")
        default:
            return pad + scalar(v)
        }
    }

    private static func isScalar(_ v: Any) -> Bool { !(v is [Any]) && !(v is [String: Any]) }

    private static func key(_ k: String) -> String { needsQuotes(k) ? quote(k) : k }

    private static func scalar(_ v: Any) -> String {
        switch v {
        case is NSNull: return "null"
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return n.stringValue
        case let s as String: return needsQuotes(s) ? quote(s) : s
        default: return quote("\(v)")
        }
    }

    private static func needsQuotes(_ s: String) -> Bool {
        if s.isEmpty { return true }
        if ["true", "false", "null", "yes", "no", "~"].contains(s.lowercased()) { return true }
        if Double(s) != nil { return true }
        let special = CharacterSet(charactersIn: ":#{}[],&*!|>'\"%@`\n")
        return s.rangeOfCharacter(from: special) != nil || s.first == " " || s.last == " " || s.first == "-"
    }

    private static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n") + "\""
    }
}

/// XLSX minimal : une feuille, texte et nombres. Zip via ditto (natif).
enum XLSX {
    static func write(_ rows: [[String]], to url: URL) throws {
        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let fm = FileManager.default
        for d in ["_rels", "docProps", "xl/_rels", "xl/worksheets"] {
            try fm.createDirectory(at: tmp.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        func put(_ path: String, _ s: String) throws {
            try s.write(to: tmp.appendingPathComponent(path), atomically: true, encoding: .utf8)
        }
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        try put("[Content_Types].xml", head + """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>
        """)
        try put("_rels/.rels", head + """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
        """)
        try put("xl/workbook.xml", head + """
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Feuille1" sheetId="1" r:id="rId1"/></sheets></workbook>
        """)
        try put("xl/_rels/workbook.xml.rels", head + """
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>
        """)
        var sheet = head + "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
        for (r, row) in rows.enumerated() {
            sheet += "<row r=\"\(r + 1)\">"
            for (c, value) in row.enumerated() {
                let ref = column(c) + "\(r + 1)"
                if r > 0, let n = Double(value), !value.isEmpty, !value.hasPrefix("0") || value == "0" || value.hasPrefix("0.") {
                    sheet += "<c r=\"\(ref)\"><v>\(n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n))</v></c>"
                } else if !value.isEmpty {
                    sheet += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(value))</t></is></c>"
                }
            }
            sheet += "</row>"
        }
        sheet += "</sheetData></worksheet>"
        try put("xl/worksheets/sheet1.xml", sheet)

        if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.currentDirectoryURL = tmp
        p.arguments = ["-q", "-X", "-r", url.path, "[Content_Types].xml", "_rels", "xl"]
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw ConversionError("Création XLSX impossible") }
    }

    private static func column(_ i: Int) -> String {
        var n = i + 1, s = ""
        while n > 0 { let m = (n - 1) % 26; s = String(UnicodeScalar(65 + m)!) + s; n = (n - 1) / 26 }
        return s
    }

    private static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: Lecture (première feuille)
    static func read(_ url: URL) throws -> [[String]] {
        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-q", "-o", url.path, "-d", tmp.path]
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw ConversionError("Fichier Excel illisible") }

        var shared: [String] = []
        let ssURL = tmp.appendingPathComponent("xl/sharedStrings.xml")
        if let data = try? Data(contentsOf: ssURL) {
            let parser = SharedStringsParser()
            let x = XMLParser(data: data); x.delegate = parser; x.parse()
            shared = parser.strings
        }
        let sheetsDir = tmp.appendingPathComponent("xl/worksheets")
        let first = (try? FileManager.default.contentsOfDirectory(atPath: sheetsDir.path))?
            .filter { $0.hasSuffix(".xml") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.first
        guard let first, let data = try? Data(contentsOf: sheetsDir.appendingPathComponent(first)) else {
            throw ConversionError("Aucune feuille dans ce classeur")
        }
        let parser = SheetParser(shared: shared)
        let x = XMLParser(data: data); x.delegate = parser; x.parse()
        return parser.rows
    }

    private final class SharedStringsParser: NSObject, XMLParserDelegate {
        var strings: [String] = []
        private var current = "", inSI = false, inT = false
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if e == "si" { inSI = true; current = "" }
            if e == "t" { inT = true }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { if inSI && inT { current += s } }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            if e == "t" { inT = false }
            if e == "si" { strings.append(current); inSI = false }
        }
    }

    private final class SheetParser: NSObject, XMLParserDelegate {
        let shared: [String]
        var rows: [[String]] = []
        private var row: [Int: String] = [:]
        private var col = 0, type = "", text = "", capture = false
        init(shared: [String]) { self.shared = shared }

        private func colIndex(_ ref: String) -> Int {
            var n = 0
            for ch in ref.unicodeScalars where ch.value >= 65 && ch.value <= 90 { n = n * 26 + Int(ch.value - 64) }
            return max(n - 1, 0)
        }
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
            switch e {
            case "row": row = [:]
            case "c": col = a["r"].map(colIndex) ?? (row.keys.max().map { $0 + 1 } ?? 0); type = a["t"] ?? ""; text = ""
            case "v", "t": capture = true
            default: break
            }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { if capture { text += s } }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            switch e {
            case "v", "t": capture = false
            case "c":
                var value = text
                if type == "s", let i = Int(text), i < shared.count { value = shared[i] }
                if type == "b" { value = text == "1" ? "true" : "false" }
                row[col] = value
            case "row":
                let width = (row.keys.max() ?? -1) + 1
                rows.append((0..<width).map { row[$0] ?? "" })
            default: break
            }
        }
    }
}
