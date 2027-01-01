import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// One session per host. Files may deliver its choice before or after its
/// dismissal. Never show the review sheet over a disappearing picker.
struct ReadingPickerGate {
    private(set) var received = false
    private(set) var closed = false
    private(set) var delivered = false
    mutating func receive() -> Bool {
        guard !received else { return false }
        received = true
        return true
    }
    mutating func close() { closed = true }
    mutating func consume() -> Bool {
        guard received, closed, !delivered else { return false }
        delivered = true
        return true
    }
}

extension View {
    /// Use the actual owning window, not a global key window or a lazily recycled List row.
    @MainActor
    func readingFileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType],
                             onCompletion: @escaping @MainActor (Result<URL, Error>) async -> Void) -> some View {
        background {
            ReadingFileAnchor(isPresented: isPresented, types: allowedContentTypes, onCompletion: onCompletion)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

private struct ReadingFileAnchor: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let types: [UTType]
    let onCompletion: @MainActor (Result<URL, Error>) async -> Void

    @MainActor final class Anchor: UIViewController {
        var attached: (() -> Void)?
        override func loadView() {
            let anchor = WindowProbe()
            anchor.onWindow = { [weak self] in self?.attached?() }
            anchor.isUserInteractionEnabled = false
            anchor.backgroundColor = .clear
            view = anchor
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attached?()
        }
    }
    @MainActor final class WindowProbe: UIView {
        var onWindow: (() -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); onWindow?() }
    }
    func makeCoordinator() -> Owner { Owner(self) }
    func makeUIViewController(context: Context) -> Anchor {
        let anchor = Anchor()
        context.coordinator.anchor = anchor
        anchor.attached = { [weak owner = context.coordinator] in owner?.schedule() }
        return anchor
    }
    func updateUIViewController(_ anchor: Anchor, context: Context) {
        context.coordinator.request = self
        // Read the binding during SwiftUI's update (not just later on the
        // dispatch queue). Otherwise a binding-only change can go unobserved.
        if isPresented || context.coordinator.hasSession {
            context.coordinator.schedule()
        }
    }
    static func dismantleUIViewController(_ anchor: Anchor, coordinator: Owner) {
        anchor.attached = nil
        coordinator.invalidate()
    }

    @MainActor final class Owner: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        var request: ReadingFileAnchor
        weak var anchor: Anchor?
        private var current: ReadingFileAnchor?
        private var picker: UIDocumentPickerViewController?
        var hasSession: Bool { picker != nil }
        private var gate = ReadingPickerGate()
        private var choice: Result<URL, Error>?
        private var scopedURL: URL?
        private var scheduled = false
        private var waiting = false
        private var shown = false
        private var invalid = false
        private var finishing = false
        init(_ request: ReadingFileAnchor) { self.request = request }

        func schedule() {
            guard !invalid, !scheduled, !waiting else { return }
            scheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scheduled = false
                self.presentIfReady()
            }
        }
        private func presentIfReady() {
            guard !invalid, !waiting else { return }
            guard request.isPresented else {
                if picker != nil, !gate.received { cancel() }
                return
            }
            guard picker == nil, let anchor, let window = anchor.viewIfLoaded?.window,
                  var host = window.rootViewController else { return }
            while let child = host.presentedViewController, let view = child.viewIfLoaded,
                  anchor.view.isDescendant(of: view) { host = child }
            if let transition = host.presentedViewController?.transitionCoordinator ?? host.transitionCoordinator {
                waiting = true
                if transition.animate(alongsideTransition: nil, completion: { [weak self] _ in
                    self?.waiting = false
                    self?.schedule()
                }) { return }
                waiting = false
            }
            guard host.viewIfLoaded?.window === window, host.presentedViewController == nil,
                  !host.isBeingDismissed, !request.types.isEmpty else {
                let snapshot = request
                snapshot.isPresented = false
                Task { @MainActor in await snapshot.onCompletion(.failure(CocoaError(.fileReadUnknown))) }
                return
            }
            gate = ReadingPickerGate()
            current = request
            let files = UIDocumentPickerViewController(forOpeningContentTypes: request.types, asCopy: true)
            files.allowsMultipleSelection = false
            files.shouldShowFileExtensions = true
            files.modalPresentationStyle = .overFullScreen
            files.isModalInPresentation = true
            files.delegate = self
            picker = files
            host.present(files, animated: true) { [self] in
                guard picker === files else { return }
                shown = true
                files.presentationController?.delegate = self
                if invalid || gate.received { finishDismissal() }
            }
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !invalid, controller === picker, gate.receive() else { return }
            if urls.count == 1, let url = urls.first, url.isFileURL {
                // Even a copy can carry a scope. Take it now, not in a later Task.
                if url.startAccessingSecurityScopedResource() { scopedURL = url }
                choice = .success(url)
            } else {
                choice = .failure(CocoaError(.fileReadUnknown))
            }
            finishDismissal()
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            if picker === controller { cancel() }
        }
        private func cancel() {
            guard gate.receive() else { return }
            finishDismissal()
        }
        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            guard let picker, presentationController.presentedViewController === picker else { return }
            closed(picker)
        }
        private func finishDismissal() {
            guard let files = picker else { return }
            if gate.closed { deliver(); return }
            guard shown, !finishing else { return }
            finishing = true
            if files.isBeingDismissed {
                if let transition = files.transitionCoordinator,
                   transition.animate(alongsideTransition: nil, completion: { [weak self] _ in self?.closed(files) }) {
                    return
                }
                // A non-animated finish has no coordinator. Do not dismiss its parent.
                DispatchQueue.main.async { [weak self] in self?.closed(files) }
            } else if files.presentingViewController == nil {
                closed(files)
            } else {
                files.dismiss(animated: !invalid) { [weak self] in self?.closed(files) }
            }
        }
        private func closed(_ files: UIDocumentPickerViewController) {
            guard files === picker else { return }
            gate.close()
            deliver()
        }
        private func deliver() {
            guard gate.consume(), let snapshot = current else { return }
            let result = choice, lease = scopedURL
            picker?.delegate = nil
            picker = nil; current = nil; choice = nil; scopedURL = nil
            shown = false; finishing = false
            guard !invalid else { lease?.stopAccessingSecurityScopedResource(); return }
            snapshot.isPresented = false
            guard let result else { lease?.stopAccessingSecurityScopedResource(); return }
            Task { @MainActor [weak self] in
                defer { lease?.stopAccessingSecurityScopedResource() }
                // The owner can be removed between dismissal and this turn.
                guard let self, !self.invalid else { return }
                await snapshot.onCompletion(result)
            }
        }
        func invalidate() {
            invalid = true
            scopedURL?.stopAccessingSecurityScopedResource(); scopedURL = nil
            picker?.delegate = nil
            choice = nil
            cancel()
        }
    }
}
