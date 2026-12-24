import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct DocumentPickerView: UIViewControllerRepresentable {
    let onPicked: ([PendingLocalFile]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: onPicked)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPicked: ([PendingLocalFile]) -> Void
        init(onPicked: @escaping ([PendingLocalFile]) -> Void) {
            self.onPicked = onPicked
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let fm = FileManager.default
            let stagingDir = fm.temporaryDirectory.appendingPathComponent("smb_doc_\(UUID().uuidString)", isDirectory: true)
            try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

            var results: [PendingLocalFile] = []
            for url in urls {
                let rawName = url.lastPathComponent.isEmpty ? "file" : url.lastPathComponent
                let sanitized = FileHelpers.sanitizeFileName(rawName)
                let dst = stagingDir.appendingPathComponent("\(UUID().uuidString.prefix(4))_\(sanitized)")
                if (try? fm.copyItem(at: url, to: dst)) != nil {
                    let attrs = try? fm.attributesOfItem(atPath: dst.path)
                    let size = (attrs?[.size] as? Int64) ?? 0
                    results.append(PendingLocalFile(
                        fileURL: dst,
                        displayName: sanitized,
                        sizeBytes: size,
                        cleanupURL: stagingDir
                    ))
                }
            }
            onPicked(results)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPicked([])
        }
    }
}

struct PhotoVideoPickerView: UIViewControllerRepresentable {
    let onPicked: ([PendingLocalFile]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: onPicked)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = 0 // Multi-select unlimited
        config.filter = nil // Photos & Videos
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPicked: ([PendingLocalFile]) -> Void
        init(onPicked: @escaping ([PendingLocalFile]) -> Void) {
            self.onPicked = onPicked
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else {
                onPicked([])
                return
            }

            let fm = FileManager.default
            let stagingDir = fm.temporaryDirectory.appendingPathComponent("smb_photo_\(UUID().uuidString)", isDirectory: true)
            try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

            let group = DispatchGroup()
            let lock = NSLock()
            var stagedFiles: [(Int, PendingLocalFile)] = []

            for (index, result) in results.enumerated() {
                let provider = result.itemProvider
                guard let typeId = provider.registeredTypeIdentifiers.first else { continue }
                group.enter()
                provider.loadFileRepresentation(forTypeIdentifier: typeId) { url, _ in
                    defer { group.leave() }
                    guard let url = url else { return }
                    let rawName = url.lastPathComponent.isEmpty
                        ? "media_\(index + 1)"
                        : url.lastPathComponent
                    let sanitized = FileHelpers.sanitizeFileName(rawName)
                    let dst = stagingDir.appendingPathComponent("\(index)_\(sanitized)")
                    if (try? fm.copyItem(at: url, to: dst)) != nil {
                        let attrs = try? fm.attributesOfItem(atPath: dst.path)
                        let size = (attrs?[.size] as? Int64) ?? 0
                        let file = PendingLocalFile(
                            fileURL: dst,
                            displayName: sanitized,
                            sizeBytes: size,
                            cleanupURL: stagingDir
                        )
                        lock.lock()
                        stagedFiles.append((index, file))
                        lock.unlock()
                    }
                }
            }

            group.notify(queue: .main) {
                let ordered = stagedFiles.sorted { $0.0 < $1.0 }.map { $0.1 }
                self.onPicked(ordered)
            }
        }
    }
}
