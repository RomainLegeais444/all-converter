import Foundation

struct ConversionError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Tools {
    /// Cherche un outil : d'abord dans l'app (Contents/Resources/bin), puis Homebrew, puis système.
    static func find(_ name: String) -> String? {
        var candidates: [String] = []
        // Essais : ALLCONVERTER_OUTILS=outils/bin fait passer les outils embarqués avant ceux du Mac.
        if let dir = ProcessInfo.processInfo.environment["ALLCONVERTER_OUTILS"] { candidates.append("\(dir)/\(name)") }
        if let res = Bundle.main.resourcePath { candidates.append("\(res)/bin/\(name)") }
        candidates += ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)", "/usr/bin/\(name)", "/bin/\(name)"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

private final class Buffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    var string: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
    /// Ajoute un morceau et rend les lignes complètes (le reste attend le morceau suivant).
    func takeLines(adding d: Data) -> [String] {
        lock.lock(); defer { lock.unlock() }
        data.append(d)
        var lines: [String] = []
        while let nl = data.firstIndex(of: 0x0A) {
            lines.append(String(decoding: data[data.startIndex..<nl], as: UTF8.self))
            data.removeSubrange(data.startIndex...nl)
        }
        return lines
    }
}

enum Shell {
    /// Lance un exécutable, transmet chaque ligne de stdout à `onLine`, s'arrête si la tâche Swift est annulée.
    @discardableResult
    static func run(_ exe: String, _ args: [String], onLine: (@Sendable (String) -> Void)? = nil) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: exe)
        process.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["COPYFILE_DISABLE"] = "1" // pas de fichiers ._ dans les archives
        process.environment = env
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        let outBuf = Buffer(), errBuf = Buffer()
        let pending = Buffer()
        // Chaque flux signale sa fin (EOF) : on attend les deux ET la fin du processus avant de répondre.
        let group = DispatchGroup()
        group.enter(); group.enter(); group.enter()

        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; group.leave(); return }
            outBuf.append(d)
            guard let onLine else { return }
            for line in pending.takeLines(adding: d) { onLine(line) }
        }
        err.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; group.leave(); return }
            errBuf.append(d)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
                process.terminationHandler = { _ in group.leave() }
                do {
                    try process.run()
                } catch {
                    out.fileHandleForReading.readabilityHandler = nil
                    err.fileHandleForReading.readabilityHandler = nil
                    cont.resume(throwing: error)
                    return
                }
                // Le tuyau d'écriture appartient désormais au seul processus enfant.
                try? out.fileHandleForWriting.close()
                try? err.fileHandleForWriting.close()
                group.notify(queue: .global()) {
                    if process.terminationReason == .uncaughtSignal {
                        cont.resume(throwing: CancellationError())
                    } else if process.terminationStatus == 0 {
                        cont.resume(returning: outBuf.string)
                    } else {
                        let msg = errBuf.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        let tail = msg.split(separator: "\n").suffix(4).joined(separator: "\n")
                        cont.resume(throwing: ConversionError(tail.isEmpty ? "Échec (code \(process.terminationStatus))" : tail))
                    }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

enum Paths {
    /// Nom de sortie libre : "nom.ext", sinon "nom (1).ext"…
    static func uniqueOutput(for input: URL, ext: String, in folder: URL) -> URL {
        var base = input.deletingPathExtension().lastPathComponent
        if input.pathExtension.isEmpty { base = input.lastPathComponent }
        // "archive.tar.gz" -> "archive"
        if base.hasSuffix(".tar") { base = String(base.dropLast(4)) }
        var candidate = folder.appendingPathComponent("\(base).\(ext)")
        var n = 1
        while FileManager.default.fileExists(atPath: candidate.path) || candidate.standardizedFileURL == input.standardizedFileURL {
            candidate = folder.appendingPathComponent("\(base) (\(n)).\(ext)")
            n += 1
        }
        return candidate
    }

    /// Crée un dossier neuf : "nom", sinon "nom (1)"… Jamais d'écriture dans un dossier existant.
    static func newFolder(_ wanted: URL) throws -> URL {
        var candidate = wanted
        var n = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = wanted.deletingLastPathComponent().appendingPathComponent("\(wanted.lastPathComponent) (\(n))")
            n += 1
        }
        try FileManager.default.createDirectory(at: candidate, withIntermediateDirectories: true)
        return candidate
    }

    static func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AllConverter-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
