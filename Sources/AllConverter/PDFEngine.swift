import Foundation
import PDFKit

/// Fusion et découpe de PDF (PDFKit, natif). Les originaux ne sont jamais modifiés.
enum PDFEngine {
    static func open(_ url: URL) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url) else { throw ConversionError("PDF illisible") }
        if doc.isLocked { throw ConversionError("PDF protégé par mot de passe") }
        guard doc.pageCount > 0 else { throw ConversionError("PDF vide") }
        return doc
    }

    /// Ajoute les pages de chaque document à la suite, dans l'ordre reçu.
    static func merge(_ docs: [PDFDocument], to output: URL) throws {
        let result = PDFDocument()
        for doc in docs {
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i)?.copy() as? PDFPage else { throw ConversionError("Page \(i + 1) illisible") }
                result.insert(page, at: result.pageCount)
            }
        }
        guard result.write(to: output) else {
            try? FileManager.default.removeItem(at: output)
            throw ConversionError("Écriture du PDF impossible")
        }
    }

    /// Un PDF par page, dans un dossier neuf au nom du document. Renvoie ce dossier.
    static func split(_ input: URL, in parent: URL, progress: (Double) -> Void) throws -> URL {
        let doc = try open(input)
        guard doc.pageCount > 1 else { throw ConversionError("Ce PDF n'a qu'une page : rien à découper") }
        let folder = try Paths.newFolder(parent.appendingPathComponent(input.deletingPathExtension().lastPathComponent))
        do {
            for i in 0..<doc.pageCount {
                try Task.checkCancellation()
                guard let page = doc.page(at: i)?.copy() as? PDFPage else { throw ConversionError("Page \(i + 1) illisible") }
                let one = PDFDocument()
                one.insert(page, at: 0)
                guard one.write(to: folder.appendingPathComponent(String(format: "page-%03d.pdf", i + 1))) else {
                    throw ConversionError("Écriture de la page \(i + 1) impossible")
                }
                progress(Double(i + 1) / Double(doc.pageCount))
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return folder
    }
}
