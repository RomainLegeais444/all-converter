import Foundation
import SwiftUI
import AppKit

enum JobStatus: Equatable {
    case waiting
    case running(Double)
    case done(URL)
    case failed(String)
    case cancelled
}

@MainActor
final class Job: ObservableObject, Identifiable {
    let id = UUID()
    let url: URL
    let kind: InputKind
    let outputs: [OutputFormat]
    @Published var format: OutputFormat?
    @Published var status: JobStatus = .waiting

    init(url: URL) {
        self.url = url
        self.kind = Formats.kind(of: url)
        self.outputs = Formats.outputs(for: kind)
        self.format = Job.defaultFormat(for: kind, outputs: outputs)
    }

    static func defaultFormat(for kind: InputKind, outputs: [OutputFormat]) -> OutputFormat? {
        let preferred: String
        switch kind {
        case .video: preferred = "vid.mp4"
        case .audio: preferred = "aud.mp3"
        case .image: preferred = "img.jpg"
        case .animatedGIF: preferred = "vid.mp4"
        case .pdf: preferred = "doc.docx"
        case .document: preferred = "doc.pdf"
        case .presentation: preferred = "lo.pdf"
        case .spreadsheet: preferred = "lo.xlsx"
        case .data: preferred = "data.xlsx"
        case .subtitle: preferred = "sub.srt"
        default: preferred = "arc.zip"
        }
        return outputs.first { $0.id == preferred } ?? outputs.first
    }

    var byteSize: Int64 { Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }

    var sizeText: String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return size > 0 ? ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) : ""
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var jobs: [Job] = []
    @Published var quality: Quality = .balanced
    @Published var outputFolder: URL? = nil   // nil = à côté de l'original
    @Published var isRunning = false
    @Published var revealWhenDone = true
    @Published var video = VideoOptions()

    var hasVideo: Bool { jobs.contains { $0.kind == .video || $0.kind == .animatedGIF } }
    private var task: Task<Void, Never>?

    var missingFFmpeg: Bool { MediaEngine.ffmpeg == nil }

    func add(_ urls: [URL]) {
        let known = Set(jobs.map { $0.url.standardizedFileURL })
        for url in urls where !known.contains(url.standardizedFileURL) {
            jobs.append(Job(url: url))
        }
    }

    func remove(_ job: Job) { jobs.removeAll { $0.id == job.id } }

    func clearFinished() {
        jobs.removeAll { if case .done = $0.status { return true }; return false }
    }

    /// Formats proposés à toute la liste : ceux que tous les fichiers acceptent.
    var commonFormats: [OutputFormat] {
        guard let first = jobs.first else { return [] }
        var ids = first.outputs.map(\.id)
        for j in jobs.dropFirst() {
            let set = Set(j.outputs.map(\.id))
            ids = ids.filter { set.contains($0) }
        }
        return ids.compactMap { id in first.outputs.first { $0.id == id } }
    }

    func applyToAll(_ format: OutputFormat) {
        for j in jobs where j.outputs.contains(format) { j.format = format }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choisir"
        if panel.runModal() == .OK { outputFolder = panel.url }
    }

    func openFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Ajouter"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        task = Task { [weak self] in
            guard let self else { return }
            var lastOutput: URL?
            for job in self.jobs {
                if Task.isCancelled { break }
                switch job.status { case .waiting, .failed, .cancelled: break; default: continue }
                guard let format = job.format else { continue }
                job.status = .running(0)
                do {
                    let out = try await Converter.run(job: job, format: format, quality: self.quality, options: self.video, folder: self.outputFolder)
                    job.status = .done(out)
                    lastOutput = out
                } catch is CancellationError {
                    job.status = .cancelled
                } catch {
                    job.status = .failed(error.localizedDescription)
                }
            }
            self.isRunning = false
            if self.revealWhenDone, let lastOutput, !Task.isCancelled {
                NSWorkspace.shared.activateFileViewerSelecting([lastOutput])
            }
        }
    }

    func stop() { task?.cancel() }
}

/// Aiguillage : nature du fichier + moteur du format -> bon moteur.
enum Converter {
    @MainActor
    static func run(job: Job, format: OutputFormat, quality: Quality, options: VideoOptions = VideoOptions(), folder: URL?) async throws -> URL {
        let input = job.url
        let destFolder = folder ?? input.deletingLastPathComponent()
        let output = Paths.uniqueOutput(for: input, ext: format.ext, in: destFolder)
        let progress: @Sendable (Double) -> Void = { p in
            Task { @MainActor in
                if case .running = job.status { job.status = .running(p) }
            }
        }

        // Sécurité : jamais d'écriture partielle laissée derrière en cas d'échec.
        do {
            switch (job.kind, format.engine) {
            case (_, "arc"):
                try await ArchiveEngine.convert(input, kind: job.kind, to: output, ext: format.ext)
            case (.pdf, "img"):
                let ext = format.ext
                return try await Task.detached {
                    try ImageEngine.renderPDF(input, to: output, ext: ext, quality: quality, progress: progress)
                }.value
            case (.pdf, "doc"), (.document, "doc"), (.pdf, "pan"), (.document, "pan"):
                try await convertDocument(input, to: output, format: format)
            case (.presentation, "lo"), (.spreadsheet, "lo"), (.data, "lo"):
                try await OfficeEngine.convert(input, to: output, ext: format.ext)
            case (.presentation, "slide"):
                let tmp = try Paths.tempDir()
                defer { try? FileManager.default.removeItem(at: tmp) }
                let pdf = try await OfficeEngine.convert(input, filter: "pdf", ext: "pdf", in: tmp)
                if format.ext == "txt" {
                    try DocumentEngine.convert(pdf, to: output, ext: "txt")
                } else {
                    let ext = format.ext
                    return try await Task.detached {
                        try ImageEngine.renderPDF(pdf, to: output, ext: ext, quality: quality, progress: progress)
                    }.value
                }
            case (.spreadsheet, "data"):
                // Tableur LibreOffice -> CSV intermédiaire -> JSON, YAML…
                let tmp = try Paths.tempDir()
                defer { try? FileManager.default.removeItem(at: tmp) }
                let csv = try await OfficeEngine.convert(input, filter: OfficeEngine.filter(for: "csv"), ext: "csv", in: tmp)
                let ext = format.ext
                try await Task.detached { try DataEngine.convert(csv, to: output, ext: ext) }.value
            case (.image, "img"), (.animatedGIF, "img"):
                let ext = format.ext
                try await Task.detached { try ImageEngine.convert(input, to: output, ext: ext, quality: quality) }.value
            case (_, "ocr"):
                try await Task.detached { try ImageEngine.recognizeText(in: input, to: output) }.value
            case (.data, "data"):
                let ext = format.ext
                try await Task.detached { try DataEngine.convert(input, to: output, ext: ext) }.value
            case (_, "vid"), (_, "aud"), (_, "frame"), (_, "sub"):
                try await MediaEngine.convert(input, to: output, format: format, quality: quality, options: options, progress: progress)
            default:
                throw ConversionError("Conversion \(job.kind.rawValue) vers \(format.label) non prise en charge")
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return output
    }

    /// Documents : natif macOS, pandoc pour les formats « texte riche » et LibreOffice pour la fidélité Word -> PDF.
    @MainActor
    static func convertDocument(_ input: URL, to output: URL, format: OutputFormat) async throws {
        let tmp = try Paths.tempDir()
        defer { try? FileManager.default.removeItem(at: tmp) }
        var src = input
        let inExt = input.pathExtension.lowercased()
        let target = format.ext

        // Pages : ouvert par LibreOffice puis traité comme un Word.
        if inExt == "pages" {
            src = try await OfficeEngine.convert(input, filter: "docx", ext: "docx", in: tmp)
        }
        let srcExt = src.pathExtension.lowercased()

        if format.engine == "pan" {
            // pandoc ne lit pas tout : on passe d'abord par un DOCX natif.
            if !PandocEngine.canRead(src) {
                let docx = tmp.appendingPathComponent("source.docx")
                try DocumentEngine.convert(src, to: docx, ext: "docx")
                src = docx
            }
            try await PandocEngine.convert(src, to: output, ext: target)
            return
        }

        let pandocOnly = PandocEngine.pandocOnly.contains(srcExt)
        let markdown = ["md", "markdown"].contains(srcExt) && Formats.hasPandoc
        if pandocOnly || markdown {
            if ["docx", "odt", "html", "rtf", "md", "txt"].contains(target) {
                try await PandocEngine.convert(src, to: output, ext: target)
            } else {
                // PDF, DOC, RTFD, Archive Web : pandoc -> HTML autonome -> moteur natif.
                let html = tmp.appendingPathComponent("source.html")
                try await PandocEngine.convert(src, to: html, ext: "html")
                try DocumentEngine.convert(html, to: output, ext: target)
            }
            return
        }

        if target == "pdf", ["doc", "docx", "odt", "rtf", "wordml"].contains(srcExt), Formats.hasOffice {
            try await OfficeEngine.convert(src, to: output, ext: "pdf")
            return
        }
        try DocumentEngine.convert(src, to: output, ext: target)
    }
}
