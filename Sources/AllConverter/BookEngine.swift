import Foundation

/// Livres Kindle. Lecture (MOBI, AZW, AZW3) par mobitool, embarqué ; écriture par calibre s'il est installé.
enum BookEngine {
    static let kindleExt: Set<String> = ["mobi", "azw", "azw3", "prc"]
    static var mobitool: String? { Tools.find("mobitool") }

    static var ebookConvert: String? {
        let inApp = "Applications/calibre.app/Contents/MacOS/ebook-convert"
        return ["/\(inApp)", "\(NSHomeDirectory())/\(inApp)"].first { FileManager.default.isExecutableFile(atPath: $0) }
            ?? Tools.find("ebook-convert")
    }

    /// Livre Kindle -> EPUB, dans `folder`.
    static func toEPUB(_ input: URL, in folder: URL) async throws -> URL {
        guard let mobitool else { throw ConversionError("mobitool introuvable. Installe-le : brew install libmobi") }
        // Nom neutre : mobitool nomme sa sortie d'après l'entrée.
        let source = folder.appendingPathComponent("livre.\(input.pathExtension.lowercased())")
        try FileManager.default.copyItem(at: input, to: source)
        let log = try? await Shell.run(mobitool, ["-e", "-o", folder.path, source.path])
        try Task.checkCancellation()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard log != nil, let epub = files.first(where: { $0.pathExtension == "epub" }) else {
            throw ConversionError("Livre illisible, ou protégé par DRM (achat Kindle) : il ne peut pas être converti")
        }
        return epub
    }

    /// Formats que calibre lit directement ; les autres passent d'abord par un EPUB.
    static let calibreReads: Set<String> = Set(["epub", "docx", "odt", "rtf", "html", "htm", "xhtml", "txt", "md", "markdown", "fb2", "pdf"]).union(kindleExt)

    static func toKindle(_ input: URL, to output: URL) async throws {
        guard let ebookConvert else { throw ConversionError("calibre introuvable. Installe-le : brew install --cask calibre") }
        var args = [input.path, output.path]
        if output.pathExtension == "mobi" { args += ["--mobi-file-type", "both"] } // lisible par les anciens et les nouveaux Kindle
        try await Shell.run(ebookConvert, args)
    }
}
