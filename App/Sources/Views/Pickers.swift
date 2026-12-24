import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct DocumentPickerView: UIViewControllerRepresentable {
    let onPicked: ([PendingLocalFile]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPicked: ([PendingLocalFile]) -> Void
        private var didFinish = false

        init(onPicked: @escaping ([PendingLocalFile]) -> Void) {
            self.onPicked = onPicked
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !didFinish else { return }
            didFinish = true

            // The provider URLs may be security-scoped and coordinated. Copy each
            // selected item into our own temporary directory before returning.
            let fm = FileManager.default
            let batchDir = fm.temporaryDirectory
                .appendingPathComponent("smb_documents_\(UUID().uuidString)", isDirectory: true)
            do {
                try fm.createDirectory(at: batchDir, withIntermediateDirectories: true)
            } catch {
                onPicked([])
                return
            }

            var files: [PendingLocalFile] = []
            for (index, sourceURL) in urls.enumerated() {
                let accessed = sourceURL.startAccessingSecurityScopedResource()
                defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }

                let original = sourceURL.lastPathComponent.isEmpty ? "file_\(index + 1)" : sourceURL.lastPathComponent
                let safeName = FileHelpers.sanitizeFileName(original)
                let destination = batchDir.appendingPathComponent(
                    String(format: "%03d_%@_%@", index, UUID().uuidString.prefix(6).description, safeName)
                )
                var coordinationError: NSError?
                var copyError: Error?
                let coordinator = NSFileCoordinator()
                coordinator.coordinate(readingItemAt: sourceURL, options: .withoutChanges, error: &coordinationError) { coordinatedURL in
                    do {
                        try fm.copyItem(at: coordinatedURL, to: destination)
                    } catch {
                        copyError = error
                    }
                }

                // Some third-party File Provider implementations reject coordination.
                // The security-scoped URL is still valid here, so try a direct copy once.
                if !fm.fileExists(atPath: destination.path) {
                    do {
                        try fm.copyItem(at: sourceURL, to: destination)
                        copyError = nil
                    } catch {
                        copyError = error
                    }
                }

                guard copyError == nil, fm.fileExists(atPath: destination.path) else { continue }

                let attrs = try? fm.attributesOfItem(atPath: destination.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                files.append(PendingLocalFile(
                    fileURL: destination,
                    displayName: safeName,
                    sizeBytes: size,
                    cleanupURL: batchDir
                ))
            }

            if files.isEmpty { try? fm.removeItem(at: batchDir) }
            DispatchQueue.main.async { self.onPicked(files) }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            guard !didFinish else { return }
            didFinish = true
            onPicked([])
        }
    }
}

struct PhotoVideoPickerView: UIViewControllerRepresentable {
    let onPicked: ([PendingLocalFile]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = 0
        config.filter = .any(of: [.images, .videos])
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let onPicked: ([PendingLocalFile]) -> Void
        init(onPicked: @escaping ([PendingLocalFile]) -> Void) { self.onPicked = onPicked }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else { onPicked([]); return }
            let fm = FileManager.default
            let batchDir = fm.temporaryDirectory
                .appendingPathComponent("smb_photos_\(UUID().uuidString)", isDirectory: true)
            do { try fm.createDirectory(at: batchDir, withIntermediateDirectories: true) }
            catch { onPicked([]); return }

            let group = DispatchGroup()
            let lock = NSLock()
            var staged: [(Int, PendingLocalFile)] = []

            for (index, result) in results.enumerated() {
                let provider = result.itemProvider
                let identifiers = provider.registeredTypeIdentifiers
                let typeID = identifiers.first(where: {
                    guard let type = UTType($0) else { return false }
                    return type.conforms(to: .image) || type.conforms(to: .movie)
                }) ?? identifiers.first
                guard let typeID else { continue }

                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier: typeID) { sourceURL, _ in
                    defer { group.leave() }
                    guard let sourceURL else { return }
                    let rawName = sourceURL.lastPathComponent.isEmpty ? "media_\(index + 1)" : sourceURL.lastPathComponent
                    let safeName = FileHelpers.sanitizeFileName(rawName)
                    let destination = batchDir.appendingPathComponent(
                        String(format: "%03d_%@_%@", index, UUID().uuidString.prefix(6).description, safeName)
                    )
                    do {
                        // Photos provider URLs are temporary; copy inside this callback.
                        try fm.copyItem(at: sourceURL, to: destination)
                        let attrs = try? fm.attributesOfItem(atPath: destination.path)
                        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                        let file = PendingLocalFile(
                            fileURL: destination,
                            displayName: safeName,
                            sizeBytes: size,
                            cleanupURL: batchDir
                        )
                        lock.lock()
                        staged.append((index, file))
                        lock.unlock()
                    } catch { }
                }
            }

            group.notify(queue: .main) {
                let ordered = staged.sorted { $0.0 < $1.0 }.map { $0.1 }
                if ordered.isEmpty { try? fm.removeItem(at: batchDir) }
                self.onPicked(ordered)
            }
        }
    }
}
