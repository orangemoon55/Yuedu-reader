import Foundation
import UniformTypeIdentifiers

/// Shared Open In, appearance and reader paths use the same read-only provider
/// semantics as book sources. Parsing and confirmation remain format-specific.
enum ReadingPackageBytes {
    @MainActor static var appearanceTypes: [UTType] {
        // A provider may identify a .yuedustyle archive only as public.zip-archive
        // or public.data. Validate the chosen filename before loading its bytes.
        [.json, .yueduReaderStyle, .data] + ["qitheme", "red"].compactMap { UTType(filenameExtension: $0) }
    }
    @MainActor static var types: [UTType] {
        appearanceTypes + ["qihighlight"].compactMap { UTType(filenameExtension: $0) }
    }
    static func supports(_ url: URL) -> Bool {
        url.isFileURL && ["json", "yuedustyle", "qitheme", "qihighlight", "red"].contains(url.pathExtension.lowercased())
    }
    static func read(_ url: URL, native: Bool) throws -> Data {
        let limit = native ? ReaderStylePackage.maximumExpandedBytes : QiThemeImporter.maximumExpandedBytes
        do {
            return try BookSourceStore.boundedImportData(contentsOf: url, maxImportBytes: limit)
        } catch BookSourceStore.ImportError.tooLarge(let count) {
            if native { throw ReaderStylePackageError.expandedDataTooLarge(count) }
            throw QiThemeImportError.expandedDataTooLarge(count)
        }
    }
    @concurrent
    static func load(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        return try read(url, native: url.pathExtension.lowercased() == "yuedustyle")
    }
}
