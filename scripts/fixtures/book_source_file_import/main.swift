import Foundation

@main
private enum ReadOnlySourceFileFixtures {
    static func main() async throws {
        // Actual production state machine, extracted by the Python runner.
        for closeFirst in [false, true] {
            for _ in 0..<2 {
                var gate = ReadingPickerGate()
                if closeFirst { gate.close() }
                precondition(!gate.consume())
                precondition(gate.receive())
                precondition(!gate.receive())
                if !closeFirst {
                    precondition(!gate.consume())
                    gate.close()
                }
                precondition(gate.consume())
                gate.close()
                precondition(!gate.receive() && !gate.consume())
            }
        }
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let external = root.appendingPathComponent("Downloads", isDirectory: true)
        try manager.createDirectory(at: external, withIntermediateDirectories: true)
        defer {
            try? manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: external.path)
            try? manager.removeItem(at: root)
        }
        let file = external.appendingPathComponent("來源-😀.json")
        let bytes = Data(#"[{"bookSourceName":"Fixture","bookSourceUrl":"https://fixture.invalid"}]"#.utf8)
        try bytes.write(to: file)
        let oversized = external.appendingPathComponent("oversized.json")
        precondition(manager.createFile(atPath: oversized.path, contents: nil))
        let writer = try FileHandle(forWritingTo: oversized)
        try writer.truncate(atOffset: UInt64(BookSourceStore.maxImportBytes + 1))
        try writer.close()
        try manager.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        try manager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: external.path)
        let before = try manager.attributesOfItem(atPath: file.path)
        let read = try await BookSourceStore.readImportData(contentsOf: file)
        precondition(read == bytes)
        let sample = try BookSourceStore.importSample(contentsOf: file)
        precondition(sample == bytes)
        do {
            _ = try BookSourceStore.importData(contentsOf: oversized)
            preconditionFailure("Oversized import must fail before reading")
        } catch BookSourceStore.ImportError.tooLarge(let count) {
            precondition(count == BookSourceStore.maxImportBytes + 1)
        }
        let after = try manager.attributesOfItem(atPath: file.path)
        precondition(before[.modificationDate] as? Date == after[.modificationDate] as? Date)
        precondition(after[.posixPermissions] as? Int == 0o444)
        let files = try manager.contentsOfDirectory(atPath: external.path)
        precondition(Set(files) == [file.lastPathComponent, oversized.lastPathComponent])
        print("PASS: read-only source file fixtures")
    }
}
