import Foundation

/// LibreOffice en mode sans interface : PowerPoint, Keynote, Excel ancien, ODS, Numbers, Pages, PDF fidèle.
enum OfficeEngine {
    static var soffice: String? {
        let app = "/Applications/LibreOffice.app/Contents/MacOS/soffice"
        if FileManager.default.isExecutableFile(atPath: app) { return app }
        let home = NSHomeDirectory() + "/Applications/LibreOffice.app/Contents/MacOS/soffice"
        if FileManager.default.isExecutableFile(atPath: home) { return home }
        return Tools.find("soffice")
    }

    /// Profil LibreOffice dédié : marche même si LibreOffice est ouvert à côté.
    private static var profileURL: String {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AllConverter/lo-profile")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.absoluteString
    }

    /// Convertit vers `filter` (ex. "pdf", "xlsx", "csv:…") dans `folder` ; renvoie le fichier produit.
    static func convert(_ input: URL, filter: String, ext: String, in folder: URL) async throws -> URL {
        guard let soffice else {
            throw ConversionError("LibreOffice introuvable. Installe-le : brew install --cask libreoffice")
        }
        try await Shell.run(soffice, ["-env:UserInstallation=\(profileURL)", "--headless", "--norestore", "--nologo",
                                      "--nodefault", "--nolockcheck", "--convert-to", filter, "--outdir", folder.path, input.path])
        var base = input.deletingPathExtension().lastPathComponent
        if input.pathExtension.isEmpty { base = input.lastPathComponent }
        let produced = folder.appendingPathComponent("\(base).\(ext)")
        guard FileManager.default.fileExists(atPath: produced.path) else {
            throw ConversionError("LibreOffice n'a pas pu convertir ce fichier en \(ext.uppercased())")
        }
        return produced
    }

    static func filter(for ext: String) -> String {
        switch ext {
        case "csv": return "csv:Text - txt - csv (StarCalc):44,34,76,1"
        default: return ext
        }
    }

    /// Conversion directe vers le fichier final.
    static func convert(_ input: URL, to output: URL, ext: String) async throws {
        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let produced = try await convert(input, filter: filter(for: ext), ext: ext, in: tmp)
        try FileManager.default.moveItem(at: produced, to: output)
    }
}

/// Pandoc : Markdown, LaTeX, EPUB, reStructuredText, Org, Typst, Jupyter, PowerPoint depuis du texte…
enum PandocEngine {
    static var pandoc: String? { Tools.find("pandoc") }

    /// Extensions que pandoc sait lire, avec leur nom de format.
    static let readers: [String: String] = [
        "md": "markdown", "markdown": "markdown", "txt": "markdown", "text": "markdown",
        "tex": "latex", "latex": "latex", "rst": "rst", "org": "org", "epub": "epub",
        "ipynb": "ipynb", "textile": "textile", "fb2": "fb2", "typ": "typst", "wiki": "mediawiki",
        "docx": "docx", "odt": "odt", "html": "html", "htm": "html", "xhtml": "html", "rtf": "rtf",
        "csv": "csv", "tsv": "tsv",
    ]

    /// Formats lus uniquement par pandoc (macOS ne sait pas les ouvrir).
    static let pandocOnly: Set<String> = ["tex", "latex", "rst", "org", "epub", "ipynb", "textile", "fb2", "typ", "wiki"]

    static func canRead(_ url: URL) -> Bool { readers[url.pathExtension.lowercased()] != nil }

    static func writer(for ext: String) -> String {
        switch ext {
        case "md": return "gfm"
        case "txt": return "plain"
        case "tex": return "latex"
        case "typ": return "typst"
        case "adoc": return "asciidoc"
        case "wiki": return "mediawiki"
        case "epub": return "epub3"
        case "html": return "html5"
        default: return ext
        }
    }

    static func convert(_ input: URL, to output: URL, ext: String) async throws {
        guard let pandoc else { throw ConversionError("pandoc introuvable. Installe-le : brew install pandoc") }
        guard let reader = readers[input.pathExtension.lowercased()] else {
            throw ConversionError("pandoc ne lit pas le format \(input.pathExtension)")
        }
        var args = [input.path, "-f", reader, "-t", writer(for: ext), "-o", output.path,
                    "--resource-path", input.deletingLastPathComponent().path]
        let title = input.deletingPathExtension().lastPathComponent
        switch ext {
        case "html": args += ["--standalone", "--embed-resources", "--metadata", "pagetitle=\(title)"]
        case "tex", "typ", "rtf", "fb2", "epub", "pptx", "docx", "odt", "ipynb": args += ["--standalone"]
        default: break
        }
        if ext == "epub" { args += ["--metadata", "title=\(title)"] }
        try await Shell.run(pandoc, args)
    }
}
