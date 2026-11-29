import SwiftUI
import UniformTypeIdentifiers

/// Hosted on LibraryView, not the transient list row/Section.
struct CodaAudioFileImporter: ViewModifier {
    @Binding var presenting: Bool
    @State private var importing = false
    private var types: [UTType] {
        var result = CodaMediaPolicy.audioExtensions.sorted().compactMap { UTType(filenameExtension: $0) }
        result.append(.audio)
        return result
    }
    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $presenting, allowedContentTypes: types, allowsMultipleSelection: true) { result in
            guard !importing else { return }
            switch result {
            case .success(let urls):
                importing = true
                Task { @MainActor in
                    defer { importing = false }
                    var failures = 0
                    for url in urls {
                        do { try CodaDeviceMediaLibrary.shared.importAudio(url) }
                        catch { failures += 1 }
                    }
                    ToastCenter.shared.show(failures == 0 ? "本机音频已导入" : "\(failures) 个文件导入失败；现有本机库已保留")
                }
            case .failure(let error): ToastCenter.shared.show(error.localizedDescription)
            }
        }
    }
}
