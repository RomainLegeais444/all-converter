import Foundation
import SwiftUI
import AppKit
import PDFKit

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
    var merged = false   // résultat commun à plusieurs fichiers : pas de comparaison de poids

    init(url: URL) {
        self.url = url
        self.kind = Formats.kind(of: url)
        self.outputs = Formats.outputs(for: url)
        let isBook = BookEngine.kindleExt.contains(url.pathExtension.lowercased())
        self.format = (isBook ? outputs.first { $0.id == "pan.epub" } : nil) ?? Job.defaultFormat(for: kind, outputs: outputs)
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

    var pdfJobs: [Job] { jobs.filter { $0.kind == .pdf } }

    /// Réunit les PDF de la liste en un seul, dans l'ordre affiché.
    func mergePDFs() {
        let list = pdfJobs
        guard !isRunning, list.count > 1 else { return }
        isRunning = true
        for job in list { job.status = .running(0) }
        let folder = outputFolder ?? list[0].url.deletingLastPathComponent()
        let output = Paths.uniqueOutput(for: URL(fileURLWithPath: "PDF fusionné.pdf"), ext: "pdf", in: folder)
        let urls = list.map(\.url)
        task = Task { [weak self] in
            // Le premier PDF qui bloque est désigné sur sa ligne, les autres repassent en attente.
            let failure: (Int?, String)? = await Task.detached {
                var docs: [PDFDocument] = []
                for (i, url) in urls.enumerated() {
                    do { docs.append(try PDFEngine.open(url)) } catch { return (i, error.localizedDescription) }
                }
                do { try PDFEngine.merge(docs, to: output); return nil } catch { return (nil, error.localizedDescription) }
            }.value
            for (i, job) in list.enumerated() {
                if let (bad, message) = failure {
                    job.status = bad == nil || bad == i ? .failed(message) : .waiting
                } else {
                    job.merged = true
                    job.status = .done(output)
                }
            }
            guard let self else { return }
            self.isRunning = false
            if failure == nil, self.revealWhenDone { NSWorkspace.shared.activateFileViewerSelecting([output]) }
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        if !isRunning { jobs.move(fromOffsets: source, toOffset: destination) }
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
            case (.pdf, "page"):
                return try await Task.detached { try PDFEngine.split(input, in: destFolder, progress: progress) }.value
            case (_, "vec"):
                try await Task.detached { try VectorEngine.convert(input, to: output, quality: quality, progress: progress) }.value
            case (.pdf, "doc"), (.document, "doc"), (.pdf, "pan"), (.document, "pan"), (.pdf, "book"), (.document, "book"):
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
        // Kindle : déplié en EPUB, qui suit ensuite le chemin des autres livres.
        if BookEngine.kindleExt.contains(inExt) {
            src = try await BookEngine.toEPUB(input, in: tmp)
            if target == "epub" {
                try FileManager.default.moveItem(at: src, to: output)
                return
            }
        }
        let srcExt = src.pathExtension.lowercased()

        if format.engine == "book" {
            if !BookEngine.calibreReads.contains(srcExt) {
                let native = !PandocEngine.canRead(src)
                let step = tmp.appendingPathComponent(native ? "source.docx" : "source.epub")
                if native { try DocumentEngine.convert(src, to: step, ext: "docx") } else { try await PandocEngine.convert(src, to: step, ext: "epub") }
                src = step
            }
            try await BookEngine.toKindle(src, to: output)
            return
        }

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
