import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            if model.missingFFmpeg {
                Label("ffmpeg introuvable : vidéo et audio désactivés. Terminal : brew install ffmpeg", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(.orange.opacity(0.18))
            }
            if model.jobs.isEmpty {
                DropZone(isTargeted: isTargeted)
            } else {
                if model.jobs.count > 1 {
                    BulkBar()
                    Divider()
                }
                List {
                    ForEach(model.jobs) { job in
                        JobRow(job: job)
                    }
                    .onMove { model.move(from: $0, to: $1) }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 3).padding(6)
                    }
                }
            }
            if model.hasVideo {
                Divider()
                VideoOptionsBar()
            }
            Divider()
            BottomBar()
        }
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            // Un par un : la liste garde l'ordre des fichiers déposés (il compte pour la fusion de PDF).
            Task { @MainActor in
                for p in providers {
                    let url: URL? = await withCheckedContinuation { c in
                        _ = p.loadObject(ofClass: URL.self) { url, _ in c.resume(returning: url) }
                    }
                    if let url { model.add([url]) }
                }
            }
            return true
        }
        .toolbar {
            ToolbarItemGroup {
                Button { model.openFiles() } label: { Label("Ajouter", systemImage: "plus") }
                    .help("Ajouter des fichiers ou dossiers")
                Menu {
                    Button("Fusionner les PDF de la liste en un seul") { model.mergePDFs() }
                        .disabled(model.isRunning || model.pdfJobs.count < 2)
                    Divider()
                    Button("Nettoyer : retirer les conversions terminées") { model.clearFinished() }
                        .disabled(model.isRunning)
                    Button("Tout retirer") { model.jobs.removeAll() }
                        .disabled(model.isRunning || model.jobs.isEmpty)
                } label: {
                    Label("Plus", systemImage: "ellipsis.circle")
                }
                .help("Fusionner des PDF, nettoyer la liste ou tout retirer")
            }
        }
        .frame(minWidth: 760, minHeight: 480)
    }
}

struct DropZone: View {
    let isTargeted: Bool
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "arrow.triangle.2.circlepath.doc.on.clipboard")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            Text("Dépose tes fichiers ici")
                .font(.title2.weight(.semibold))
            Text("Vidéo, audio, image, RAW, PDF, Word, texte, Markdown, Excel, CSV, JSON, sous-titres, archives…")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            Button("Choisir des fichiers…") { model.openFiles() }
                .controlSize(.large)
                .keyboardShortcut("o")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.35))
                .padding(20)
        )
    }
}

struct FormatMenu: View {
    let formats: [OutputFormat]
    @Binding var selection: OutputFormat?

    var body: some View {
        Picker("", selection: $selection) {
            if selection == nil { Text("Choisir un format…").tag(OutputFormat?.none) }
            ForEach(FormatGroup.allCases, id: \.self) { group in
                let items = formats.filter { $0.group == group }
                if !items.isEmpty {
                    Section(group.rawValue) {
                        ForEach(items) { f in Text(f.label).tag(Optional(f)) }
                    }
                }
            }
        }
        .labelsHidden()
        .frame(width: 210)
    }
}

struct JobRow: View {
    @ObservedObject var job: Job
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: job.url.path))
                .resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    Label(job.kind.rawValue, systemImage: job.kind.symbol)
                    if !job.sizeText.isEmpty { Text("· \(job.sizeText)") }
                }
                .font(.caption).foregroundStyle(.secondary)
                StatusView(status: job.status, originalSize: job.merged ? 0 : job.byteSize)
            }
            Spacer()
            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
            FormatMenu(formats: job.outputs, selection: $job.format)
                .disabled(model.isRunning)
            Button { model.remove(job) } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .disabled(model.isRunning)
        }
        .padding(.vertical, 4)
        .contextMenu {
            if case let .done(url) = job.status {
                Button("Afficher dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Ouvrir") { NSWorkspace.shared.open(url) }
            }
            Button("Afficher l'original") { NSWorkspace.shared.activateFileViewerSelecting([job.url]) }
        }
    }
}

struct StatusView: View {
    let status: JobStatus
    var originalSize: Int64 = 0

    private func sizeInfo(_ url: URL) -> String {
        let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard size > 0 else { return "" }
        var text = " · " + ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        if originalSize > 0 {
            let delta = Int((Double(size) / Double(originalSize) - 1) * 100)
            text += delta <= 0 ? " (\(delta) %)" : " (+\(delta) %)"
        }
        return text
    }

    var body: some View {
        switch status {
        case .waiting:
            EmptyView()
        case let .running(p):
            if p > 0 {
                ProgressView(value: p).frame(maxWidth: 260)
            } else {
                ProgressView().controlSize(.small)
            }
        case let .done(url):
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                Label(url.lastPathComponent + sizeInfo(url), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            .buttonStyle(.link)
            .font(.caption)
        case let .failed(msg):
            Label(msg, systemImage: "exclamationmark.octagon.fill")
                .font(.caption).foregroundStyle(.red).lineLimit(3)
                .textSelection(.enabled)
        case .cancelled:
            Label("Annulé", systemImage: "stop.circle").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Format commun à toute la liste, affiché au-dessus des fichiers quand il y en a plus d'un.
struct BulkBar: View {
    @EnvironmentObject var model: AppModel
    @State private var bulk: OutputFormat? = nil

    var body: some View {
        HStack(spacing: 12) {
            Text("Tout en").font(.callout)
            FormatMenu(formats: model.commonFormats, selection: $bulk)
                .onChange(of: bulk) { _, f in if let f { model.applyToAll(f) } }
                .disabled(model.isRunning)
            Spacer()
        }
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

struct BottomBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            Button {
                model.chooseFolder()
            } label: {
                Label(model.outputFolder?.lastPathComponent ?? "À côté de l'original", systemImage: "folder")
                    .lineLimit(1)
            }
            .help("Dossier de sortie")
            if model.outputFolder != nil {
                Button { model.outputFolder = nil } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless).help("Revenir à : à côté de l'original")
            }
            Picker("Qualité", selection: $model.quality) {
                ForEach(Quality.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            .disabled(model.isRunning)
            .help("Maximale : fidèle, plus lourd. Compacte : plus léger.")
            Toggle("Ouvrir le Finder", isOn: $model.revealWhenDone).toggleStyle(.checkbox).fixedSize()
                .help("Ouvrir le Finder à la fin de la conversion")
            Spacer()
            if model.isRunning {
                Button(role: .cancel) { model.stop() } label: { Label("Arrêter", systemImage: "stop.fill") }
                    .controlSize(.large)
            } else {
                Button { model.start() } label: { Label("Convertir", systemImage: "arrow.triangle.2.circlepath") }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.jobs.isEmpty)
            }
        }
        .padding(12)
    }
}

/// Compression vidéo : résolution, poids visé, cadence, son, encodeur matériel.
struct VideoOptionsBar: View {
    @EnvironmentObject var model: AppModel
    @State private var targetText = ""

    var body: some View {
        // Une ligne si la fenêtre est assez large, deux sinon : aucun libellé ne se casse.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { title; sizeControls; toggles }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) { title; toggles }
                HStack(spacing: 14) { sizeControls }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: targetText) { _, t in
            model.video.targetMB = Double(t.replacingOccurrences(of: ",", with: "."))
        }
        .disabled(model.isRunning)
        .controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var title: some View {
        Label("Compression vidéo", systemImage: "film.stack").font(.callout.weight(.semibold)).fixedSize()
    }

    @ViewBuilder private var sizeControls: some View {
        Picker("Résolution", selection: $model.video.maxHeight) {
            Text("Originale").tag(Int?.none)
            ForEach([2160, 1440, 1080, 720, 540, 480, 360], id: \.self) { Text("\($0)p").tag(Int?.some($0)) }
        }
        .frame(width: 170)
        Picker("Images/s", selection: $model.video.fps) {
            Text("Origine").tag(Int?.none)
            ForEach([60, 30, 25, 24, 15], id: \.self) { Text("\($0)").tag(Int?.some($0)) }
        }
        .frame(width: 130)
        HStack(spacing: 4) {
            Text("Poids visé")
            TextField("auto", text: $targetText)
                .frame(width: 56)
                .multilineTextAlignment(.trailing)
            Text("Mo")
        }
        .fixedSize()
        .help("Vide : qualité constante. Un nombre : la vidéo vise ce poids (deux passes en H.264).")
    }

    @ViewBuilder private var toggles: some View {
        Toggle("Sans le son", isOn: $model.video.removeAudio).toggleStyle(.checkbox).fixedSize()
        Toggle("Rapide (puce Apple)", isOn: $model.video.hardware).toggleStyle(.checkbox).fixedSize()
            .help("Encodage matériel VideoToolbox : 5 à 10 fois plus rapide, fichier un peu plus lourd.")
    }
}
