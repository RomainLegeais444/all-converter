import Foundation
import UniformTypeIdentifiers
import ImageIO

/// Nature d'un fichier d'entrée : elle décide des formats de sortie proposés.
enum InputKind: String {
    case video = "Vidéo"
    case audio = "Audio"
    case image = "Image"
    case animatedGIF = "GIF"
    case document = "Document"
    case presentation = "Présentation"
    case spreadsheet = "Tableur"
    case pdf = "PDF"
    case data = "Données"
    case subtitle = "Sous-titres"
    case archive = "Archive"
    case folder = "Dossier"
    case other = "Fichier"

    var symbol: String {
        switch self {
        case .video: return "film"
        case .audio: return "waveform"
        case .image, .animatedGIF: return "photo"
        case .document: return "doc.text"
        case .presentation: return "play.rectangle"
        case .spreadsheet: return "tablecells.badge.ellipsis"
        case .pdf: return "doc.richtext"
        case .data: return "tablecells"
        case .subtitle: return "captions.bubble"
        case .archive: return "archivebox"
        case .folder: return "folder"
        case .other: return "doc"
        }
    }
}

enum FormatGroup: String, CaseIterable {
    case video = "Vidéo"
    case audio = "Audio"
    case image = "Image"
    case document = "Document"
    case presentation = "Présentation"
    case data = "Données"
    case subtitle = "Sous-titres"
    case archive = "Archive"
}

/// Un format de sortie. L'id porte le moteur : "vid.", "aud.", "img.", "frame.", "ocr.", "doc.", "data.", "sub.", "arc.", "page.", "vec.", "book.".
struct OutputFormat: Identifiable, Hashable {
    let id: String
    let ext: String
    let label: String
    let group: FormatGroup
    var engine: String { String(id.split(separator: ".").first ?? "") }
}

enum Formats {
    // MARK: Extensions d'entrée
    static let videoExt: Set<String> = ["mp4", "m4v", "mov", "mkv", "webm", "avi", "wmv", "flv", "mpg", "mpeg", "m2v", "ts", "mts", "m2ts", "3gp", "3g2", "ogv", "vob", "asf", "rm", "rmvb", "divx", "f4v", "mxf", "dv", "y4m", "hevc", "h264", "h265"]
    static let audioExt: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "aifc", "flac", "alac", "ogg", "oga", "opus", "wma", "ac3", "eac3", "dts", "caf", "mka", "amr", "ape", "wv", "tta", "mp2", "mpc", "au", "snd", "spx", "m4b", "m4r", "mid", "ra", "dsf", "w64"]
    static let documentExt: Set<String> = ["txt", "text", "rtf", "rtfd", "doc", "docx", "odt", "html", "htm", "xhtml", "webarchive", "md", "markdown", "wordml", "log", "pages",
                                               "tex", "latex", "rst", "org", "epub", "ipynb", "textile", "fb2", "typ", "wiki",
                                               "mobi", "azw", "azw3", "prc"]
    static let presentationExt: Set<String> = ["pptx", "ppt", "pps", "ppsx", "pot", "potx", "odp", "key"]
    static let spreadsheetExt: Set<String> = ["xls", "xlsm", "xlsb", "ods", "fods", "numbers"]
    static let dataExt: Set<String> = ["json", "plist", "csv", "tsv", "xlsx"]
    static let subtitleExt: Set<String> = ["srt", "vtt", "ass", "ssa", "sub", "sbv", "lrc"]
    static let archiveExt: Set<String> = ["zip", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "7z", "rar", "iso", "xar", "cpio", "cab", "lzh", "lha", "jar", "apk", "ipa"]

    /// Lisibles par ImageIO (inclut les RAW d'appareils photo).
    static let imageReadableExt: Set<String> = {
        var set: Set<String> = ["webp", "svg"]
        let ids = (CGImageSourceCopyTypeIdentifiers() as? [String]) ?? []
        for id in ids {
            if let t = UTType(id) {
                for e in t.tags[.filenameExtension] ?? [] { set.insert(e.lowercased()) }
            }
        }
        set.subtract(["pdf", "gif"]) // traités à part
        return set
    }()

    static func kind(of url: URL) -> InputKind {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
           !["rtfd", "app", "pages", "key", "numbers"].contains(url.pathExtension.lowercased()) {
            return .folder
        }
        let ext = url.pathExtension.lowercased()
        if ext == "gif" { return .animatedGIF }
        if ext == "pdf" { return .pdf }
        if videoExt.contains(ext) { return .video }
        if audioExt.contains(ext) { return .audio }
        if subtitleExt.contains(ext) { return .subtitle }
        if dataExt.contains(ext) { return .data }
        if presentationExt.contains(ext) { return .presentation }
        if spreadsheetExt.contains(ext) { return .spreadsheet }
        if documentExt.contains(ext) { return .document }
        if archiveExt.contains(ext) { return .archive }
        if imageReadableExt.contains(ext) { return .image }
        if let t = UTType(filenameExtension: ext) {
            if t.conforms(to: .movie) { return .video }
            if t.conforms(to: .audio) { return .audio }
            if t.conforms(to: .image) { return .image }
            if t.conforms(to: .archive) { return .archive }
            if t.conforms(to: .text) { return .document }
        }
        return .other
    }

    // MARK: Catalogue de sortie
    static let video: [OutputFormat] = [
        .init(id: "vid.mp4", ext: "mp4", label: "MP4 (H.264)", group: .video),
        .init(id: "vid.mp4-hevc", ext: "mp4", label: "MP4 (H.265 / HEVC)", group: .video),
        .init(id: "vid.mp4-av1", ext: "mp4", label: "MP4 (AV1)", group: .video),
        .init(id: "vid.mov", ext: "mov", label: "MOV (H.264)", group: .video),
        .init(id: "vid.mov-prores", ext: "mov", label: "MOV (ProRes 422 HQ)", group: .video),
        .init(id: "vid.mkv", ext: "mkv", label: "MKV", group: .video),
        .init(id: "vid.webm", ext: "webm", label: "WebM (VP9)", group: .video),
        .init(id: "vid.avi", ext: "avi", label: "AVI", group: .video),
        .init(id: "vid.wmv", ext: "wmv", label: "WMV", group: .video),
        .init(id: "vid.flv", ext: "flv", label: "FLV", group: .video),
        .init(id: "vid.m4v", ext: "m4v", label: "M4V", group: .video),
        .init(id: "vid.mpg", ext: "mpg", label: "MPEG-2", group: .video),
        .init(id: "vid.ts", ext: "ts", label: "MPEG-TS", group: .video),
        .init(id: "vid.3gp", ext: "3gp", label: "3GP", group: .video),
        .init(id: "vid.gif", ext: "gif", label: "GIF animé", group: .video),
    ]

    static let audio: [OutputFormat] = [
        .init(id: "aud.mp3", ext: "mp3", label: "MP3", group: .audio),
        .init(id: "aud.m4a", ext: "m4a", label: "M4A (AAC)", group: .audio),
        .init(id: "aud.aac", ext: "aac", label: "AAC", group: .audio),
        .init(id: "aud.m4a-alac", ext: "m4a", label: "M4A (Apple Lossless)", group: .audio),
        .init(id: "aud.wav", ext: "wav", label: "WAV", group: .audio),
        .init(id: "aud.aiff", ext: "aiff", label: "AIFF", group: .audio),
        .init(id: "aud.flac", ext: "flac", label: "FLAC", group: .audio),
        .init(id: "aud.opus", ext: "opus", label: "Opus", group: .audio),
        .init(id: "aud.ogg", ext: "ogg", label: "OGG (Vorbis)", group: .audio),
        .init(id: "aud.wma", ext: "wma", label: "WMA", group: .audio),
        .init(id: "aud.ac3", ext: "ac3", label: "AC3 (Dolby Digital)", group: .audio),
        .init(id: "aud.caf", ext: "caf", label: "CAF", group: .audio),
        .init(id: "aud.mka", ext: "mka", label: "MKA (FLAC)", group: .audio),
        .init(id: "aud.m4r", ext: "m4r", label: "Sonnerie iPhone (M4R)", group: .audio),
    ]

    /// Formats image : écrits par ImageIO (filtrés selon ce que le Mac sait écrire) + WebP via cwebp.
    static let image: [OutputFormat] = {
        let writable = Set((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
        let candidates: [(String, String, String)] = [
            ("png", "public.png", "PNG"),
            ("jpg", "public.jpeg", "JPEG"),
            ("heic", "public.heic", "HEIC"),
            ("avif", "public.avif", "AVIF"),
            ("webp", "org.webmproject.webp", "WebP"),
            ("tiff", "public.tiff", "TIFF"),
            ("gif", "com.compuserve.gif", "GIF"),
            ("bmp", "com.microsoft.bmp", "BMP"),
            ("jp2", "public.jpeg-2000", "JPEG 2000"),
            ("psd", "com.adobe.photoshop-image", "PSD (Photoshop)"),
            ("exr", "com.ilm.openexr-image", "OpenEXR"),
            ("ico", "com.microsoft.ico", "ICO (favicon)"),
            ("icns", "com.apple.icns", "ICNS (icône Mac)"),
            ("tga", "com.truevision.tga-image", "TGA"),
            ("pbm", "public.pbm", "PBM"),
            ("ktx2", "org.khronos.ktx2", "KTX2"),
            ("pdf", "com.adobe.pdf", "PDF"),
        ]
        return candidates.compactMap { ext, uti, label in
            if ext == "webp" || writable.contains(uti) {
                return OutputFormat(id: "img.\(ext)", ext: ext, label: label, group: .image)
            }
            return nil
        }
    }()

    static func imageUTI(for ext: String) -> String? {
        switch ext {
        case "jpg": return "public.jpeg"
        case "png": return "public.png"
        case "heic": return "public.heic"
        case "avif": return "public.avif"
        case "tiff": return "public.tiff"
        case "gif": return "com.compuserve.gif"
        case "bmp": return "com.microsoft.bmp"
        case "jp2": return "public.jpeg-2000"
        case "psd": return "com.adobe.photoshop-image"
        case "exr": return "com.ilm.openexr-image"
        case "ico": return "com.microsoft.ico"
        case "icns": return "com.apple.icns"
        case "tga": return "com.truevision.tga-image"
        case "pbm": return "public.pbm"
        case "dds": return "com.microsoft.dds"
        case "ktx2": return "org.khronos.ktx2"
        case "pdf": return "com.adobe.pdf"
        default: return nil
        }
    }

    static let frames: [OutputFormat] = [
        .init(id: "frame.jpg", ext: "jpg", label: "JPEG (image clé)", group: .image),
        .init(id: "frame.png", ext: "png", label: "PNG (image clé)", group: .image),
    ]

    static let documents: [OutputFormat] = [
        .init(id: "doc.pdf", ext: "pdf", label: "PDF", group: .document),
        .init(id: "doc.docx", ext: "docx", label: "Word (DOCX)", group: .document),
        .init(id: "doc.doc", ext: "doc", label: "Word 97 (DOC)", group: .document),
        .init(id: "doc.odt", ext: "odt", label: "OpenDocument (ODT)", group: .document),
        .init(id: "doc.rtf", ext: "rtf", label: "RTF", group: .document),
        .init(id: "doc.rtfd", ext: "rtfd", label: "RTFD (avec images)", group: .document),
        .init(id: "doc.html", ext: "html", label: "HTML", group: .document),
        .init(id: "doc.md", ext: "md", label: "Markdown", group: .document),
        .init(id: "doc.txt", ext: "txt", label: "Texte brut", group: .document),
        .init(id: "doc.webarchive", ext: "webarchive", label: "Archive Web", group: .document),
    ]

    /// Sorties pandoc (proposées seulement si pandoc est installé).
    static let pandocDocs: [OutputFormat] = [
        .init(id: "pan.epub", ext: "epub", label: "EPUB (livre numérique)", group: .document),
        .init(id: "pan.pptx", ext: "pptx", label: "PowerPoint (diapos par titre)", group: .presentation),
        .init(id: "pan.tex", ext: "tex", label: "LaTeX", group: .document),
        .init(id: "pan.typ", ext: "typ", label: "Typst", group: .document),
        .init(id: "pan.rst", ext: "rst", label: "reStructuredText", group: .document),
        .init(id: "pan.org", ext: "org", label: "Org-mode", group: .document),
        .init(id: "pan.adoc", ext: "adoc", label: "AsciiDoc", group: .document),
        .init(id: "pan.wiki", ext: "wiki", label: "MediaWiki", group: .document),
        .init(id: "pan.textile", ext: "textile", label: "Textile", group: .document),
        .init(id: "pan.fb2", ext: "fb2", label: "FictionBook (FB2)", group: .document),
        .init(id: "pan.ipynb", ext: "ipynb", label: "Jupyter Notebook", group: .document),
    ]

    /// Sorties LibreOffice.
    static let presentationOut: [OutputFormat] = [
        .init(id: "lo.pdf", ext: "pdf", label: "PDF", group: .document),
        .init(id: "lo.pptx", ext: "pptx", label: "PowerPoint (PPTX)", group: .presentation),
        .init(id: "lo.ppt", ext: "ppt", label: "PowerPoint 97 (PPT)", group: .presentation),
        .init(id: "lo.odp", ext: "odp", label: "OpenDocument (ODP)", group: .presentation),
        .init(id: "slide.png", ext: "png", label: "PNG (une image par diapo)", group: .image),
        .init(id: "slide.jpg", ext: "jpg", label: "JPEG (une image par diapo)", group: .image),
        .init(id: "slide.txt", ext: "txt", label: "Texte des diapos", group: .document),
    ]
    static let spreadsheetOut: [OutputFormat] = [
        .init(id: "lo.xlsx", ext: "xlsx", label: "Excel (XLSX)", group: .data),
        .init(id: "lo.xls", ext: "xls", label: "Excel 97 (XLS)", group: .data),
        .init(id: "lo.ods", ext: "ods", label: "OpenDocument (ODS)", group: .data),
        .init(id: "lo.pdf", ext: "pdf", label: "PDF", group: .document),
        .init(id: "lo.html", ext: "html", label: "HTML", group: .document),
    ]

    static let pdfPages = OutputFormat(id: "page.pdf", ext: "pdf", label: "PDF (un fichier par page)", group: .document)
    static let vector = OutputFormat(id: "vec.svg", ext: "svg", label: "SVG (logo, dessin)", group: .image)
    static let kindle: [OutputFormat] = [
        .init(id: "book.azw3", ext: "azw3", label: "Kindle (AZW3)", group: .document),
        .init(id: "book.mobi", ext: "mobi", label: "Kindle ancien (MOBI)", group: .document),
    ]

    static let hasPotrace = VectorEngine.potrace != nil
    static let hasCalibre = BookEngine.ebookConvert != nil
    static let hasPandoc = PandocEngine.pandoc != nil
    static let hasOffice = OfficeEngine.soffice != nil

    static let ocr = OutputFormat(id: "ocr.txt", ext: "txt", label: "Texte (OCR, reconnaissance)", group: .document)

    static let data: [OutputFormat] = [
        .init(id: "data.json", ext: "json", label: "JSON", group: .data),
        .init(id: "data.csv", ext: "csv", label: "CSV", group: .data),
        .init(id: "data.tsv", ext: "tsv", label: "TSV", group: .data),
        .init(id: "data.plist", ext: "plist", label: "Property List (XML)", group: .data),
        .init(id: "data.yaml", ext: "yaml", label: "YAML", group: .data),
        .init(id: "data.xlsx", ext: "xlsx", label: "Excel (XLSX)", group: .data),
    ]

    static let subtitles: [OutputFormat] = [
        .init(id: "sub.srt", ext: "srt", label: "SRT", group: .subtitle),
        .init(id: "sub.vtt", ext: "vtt", label: "WebVTT", group: .subtitle),
        .init(id: "sub.ass", ext: "ass", label: "ASS", group: .subtitle),
        .init(id: "sub.ssa", ext: "ssa", label: "SSA", group: .subtitle),
    ]

    static let archives: [OutputFormat] = [
        .init(id: "arc.zip", ext: "zip", label: "ZIP", group: .archive),
        .init(id: "arc.7z", ext: "7z", label: "7-Zip", group: .archive),
        .init(id: "arc.tar.gz", ext: "tar.gz", label: "TAR.GZ", group: .archive),
        .init(id: "arc.tar.xz", ext: "tar.xz", label: "TAR.XZ", group: .archive),
        .init(id: "arc.tar.bz2", ext: "tar.bz2", label: "TAR.BZ2", group: .archive),
        .init(id: "arc.tar", ext: "tar", label: "TAR", group: .archive),
    ]

    static func outputs(for kind: InputKind) -> [OutputFormat] {
        switch kind {
        case .video: return video + audio + frames + archives
        case .audio: return audio + archives
        case .animatedGIF: return image + (hasPotrace ? [vector] : []) + video.filter { $0.id != "vid.gif" } + [ocr] + archives
        case .image: return image + (hasPotrace ? [vector] : []) + [ocr] + archives
        case .pdf: return [pdfPages] + documents.filter { $0.id != "doc.pdf" } + (hasPandoc ? pandocDocs : []) + (hasCalibre ? kindle : []) + image.filter { $0.ext != "pdf" } + archives
        case .document: return documents + (hasPandoc ? pandocDocs : []) + (hasCalibre ? kindle : []) + archives
        case .presentation: return (hasOffice ? presentationOut : []) + archives
        case .spreadsheet: return (hasOffice ? spreadsheetOut + data.filter { $0.id != "data.xlsx" } : []) + archives
        case .data: return data + (hasOffice ? spreadsheetOut.filter { $0.id != "lo.xlsx" } : []) + archives
        case .subtitle: return subtitles + archives
        case .archive: return archives
        case .folder, .other: return archives
        }
    }

    /// Sorties d'un fichier précis : comme sa nature, moins ce que les outils présents ne savent pas faire.
    static func outputs(for url: URL) -> [OutputFormat] {
        let kind = kind(of: url), ext = url.pathExtension.lowercased()
        let list = outputs(for: kind)
        guard kind == .document, !hasPandoc else { return list }
        // Sans pandoc : un livre Kindle devient un EPUB, les autres formats « texte riche » restent fermés.
        if BookEngine.kindleExt.contains(ext) { return pandocDocs.filter { $0.id == "pan.epub" } + (hasCalibre ? kindle : []) + archives }
        if ext == "epub" || ext == "fb2" { return (hasCalibre ? kindle : []) + archives }
        return PandocEngine.pandocOnly.contains(ext) ? archives : list
    }

    static func all(id: String) -> OutputFormat? {
        (video + audio + image + frames + documents + pandocDocs + presentationOut + spreadsheetOut + [ocr, pdfPages, vector] + kindle + data + subtitles + archives).first { $0.id == id }
    }
}

enum Quality: String, CaseIterable, Identifiable {
    case high = "Maximale"
    case balanced = "Équilibrée"
    case small = "Compacte"
    var id: String { rawValue }
}
