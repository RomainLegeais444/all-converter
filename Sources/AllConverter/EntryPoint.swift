import AppKit

/// Point d'entrée : interface par défaut, ou mode ligne de commande pour tester / automatiser.
/// Usage : AllConverter --convert <fichier> <id-format> [dossier-sortie] [maximale|équilibrée|compacte]
///         AllConverter --merge <dossier-sortie> <pdf> <pdf>…
@main
enum EntryPoint {
    static func main() {
        let args = CommandLine.arguments
        guard args.count >= 4, args[1] == "--convert" else {
            if args.contains("--list-formats") {
                for kind in [InputKind.video, .audio, .image, .animatedGIF, .pdf, .document, .presentation, .spreadsheet, .data, .subtitle, .archive] {
                    print("\(kind.rawValue): " + Formats.outputs(for: kind).map(\.id).joined(separator: " "))
                }
                exit(0)
            }
            if args.count >= 5, args[1] == "--merge" {
                do {
                    let output = Paths.uniqueOutput(for: URL(fileURLWithPath: "PDF fusionné.pdf"), ext: "pdf", in: URL(fileURLWithPath: args[2]))
                    try PDFEngine.merge(args.dropFirst(3).map { try PDFEngine.open(URL(fileURLWithPath: $0)) }, to: output)
                    print("OK \(output.path)")
                    exit(0)
                } catch {
                    FileHandle.standardError.write(Data("ERREUR \(error.localizedDescription)\n".utf8))
                    exit(1)
                }
            }
            AllConverterApp.main()
            return
        }
        _ = NSApplication.shared
        let input = URL(fileURLWithPath: args[2])
        let formatID = args[3]
        let positional = Array(args.dropFirst(4).prefix { !$0.hasPrefix("--") })
        let folder = positional.first.map { URL(fileURLWithPath: $0) }
        let quality = positional.count > 1 ? (Quality.allCases.first { $0.rawValue.lowercased() == positional[1].lowercased() } ?? .balanced) : .balanced

        // Options vidéo : --height 720 --mb 10 --fps 30 --hw --noaudio
        var video = VideoOptions()
        func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        video.maxHeight = value("--height").flatMap(Int.init)
        video.targetMB = value("--mb").flatMap(Double.init)
        video.fps = value("--fps").flatMap(Int.init)
        video.hardware = args.contains("--hw")
        video.removeAudio = args.contains("--noaudio")

        Task { @MainActor in
            let job = Job(url: input)
            guard let format = job.outputs.first(where: { $0.id == formatID }) else {
                FileHandle.standardError.write(Data("ERREUR format \(formatID) indisponible pour \(job.kind.rawValue)\n".utf8))
                exit(2)
            }
            do {
                let out = try await Converter.run(job: job, format: format, quality: quality, options: video, folder: folder)
                print("OK \(out.path)")
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("ERREUR \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        NSApplication.shared.run() // même boucle que l'app : l'acteur principal = fil principal
    }
}
