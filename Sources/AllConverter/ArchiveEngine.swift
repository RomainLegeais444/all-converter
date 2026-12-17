import Foundation

/// Archives : bsdtar (natif macOS) lit zip, 7z, rar, iso, tar.*, xar, cab… et écrit zip, 7z, tar.*.
enum ArchiveEngine {
    static func convert(_ input: URL, kind: InputKind, to output: URL, ext: String) async throws {
        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }

        let source: URL
        switch kind {
        case .archive:
            // Contenu extrait puis réemballé.
            try await Shell.run("/usr/bin/tar", ["-xf", input.path, "-C", tmp.path])
            source = tmp
        default:
            // Fichier ou dossier : on l'emballe tel quel (avec son nom).
            let staged = tmp.appendingPathComponent(input.lastPathComponent)
            try FileManager.default.copyItem(at: input, to: staged)
            source = tmp
        }

        var args: [String]
        switch ext {
        case "zip": args = ["--format", "zip", "-cf"]
        case "7z": args = ["--format", "7zip", "-cf"]
        case "tar.gz": args = ["-czf"]
        case "tar.xz": args = ["-cJf"]
        case "tar.bz2": args = ["-cjf"]
        case "tar": args = ["-cf"]
        default: throw ConversionError("Archive \(ext) non gérée")
        }
        let items = try FileManager.default.contentsOfDirectory(atPath: source.path).filter { $0 != ".DS_Store" }
        if items.isEmpty { throw ConversionError("Archive vide") }
        args += [output.path, "--exclude", ".DS_Store", "-C", source.path] + items
        try await Shell.run("/usr/bin/tar", args)
    }
}
