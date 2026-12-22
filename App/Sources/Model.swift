import SwiftUI
import Photos
import ImageIO
import UniformTypeIdentifiers

struct Item: Identifiable {
    let id = UUID()
    let name: String
    let data: Data
    let w: Int
    let h: Int
    let thumb: UIImage
}

struct Crop {
    var l: CGFloat = 0, t: CGFloat = 0, r: CGFloat = 1, b: CGFloat = 1
    func pixels(_ w: Int, _ h: Int) -> CGRect {
        let x = min(max((l * CGFloat(w)).rounded(), 0), CGFloat(w - 1))
        let y = min(max((t * CGFloat(h)).rounded(), 0), CGFloat(h - 1))
        return CGRect(x: x, y: y,
                      width: min(max(((r - l) * CGFloat(w)).rounded(), 1), CGFloat(w) - x),
                      height: min(max(((b - t) * CGFloat(h)).rounded(), 1), CGFloat(h) - y))
    }
}

// EXIFの向きを反映してデコード
func decode(_ data: Data, max side: Int) -> CGImage? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                 kCGImageSourceCreateThumbnailWithTransform: true,
                                 kCGImageSourceThumbnailMaxPixelSize: side]
    return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
}

func makeItem(name: String, data: Data) -> Item? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
          let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
          let w = p[kCGImagePropertyPixelWidth] as? Int,
          let h = p[kCGImagePropertyPixelHeight] as? Int,
          let th = decode(data, max: 128) else { return nil }
    let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
    return Item(name: name, data: data, w: turned ? h : w, h: turned ? w : h, thumb: UIImage(cgImage: th))
}

@MainActor final class Model: ObservableObject {
    @Published var items: [Item] = []
    @Published var active = 0
    @Published var preview: UIImage?
    @Published var crop = Crop()
    @Published var quality: Double
    @Published var folderName: String?
    @Published var progress: Double?
    @Published var album = UserDefaults.standard.string(forKey: "album") ?? "RalphaDroid"
    var label: String { folderName ?? (album == "RalphaDroid" ? "Pictures/RalphaDroid" : "写真/\(album)") }
    @Published var toast: String?
    private let d = UserDefaults.standard

    init() {
        quality = d.object(forKey: "quality") as? Double ?? 85
        folderName = d.string(forKey: "folderName")
        if let a = d.array(forKey: "crop") as? [Double], a.count == 4 {
            crop = Crop(l: a[0], t: a[1], r: a[2], b: a[3])
        }
    }
    func savePrefs() {
        d.set(quality, forKey: "quality")
        d.set([crop.l, crop.t, crop.r, crop.b].map { Double($0) }, forKey: "crop")
    }
    func add(_ new: [Item]) {
        let wasEmpty = items.isEmpty
        for n in new where !items.contains(where: { $0.name == n.name && $0.data == n.data }) { items.append(n) }
        if wasEmpty { select(0) }
    }
    func select(_ i: Int) {
        guard items.indices.contains(i) else { preview = nil; active = 0; return }
        active = i
        preview = decode(items[i].data, max: 2048).map { UIImage(cgImage: $0) }
    }
    func remove(_ i: Int) {
        items.remove(at: i)
        if i < active { active -= 1 } else if i == active { select(min(i, items.count - 1)) }
    }
    func clear() { items = []; select(0) }

    func setFolder(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let bm = try? url.bookmarkData() else { show("フォルダの選択に失敗しました"); return }
        d.set(bm, forKey: "bookmark")
        d.set(url.lastPathComponent, forKey: "folderName")
        folderName = url.lastPathComponent
        show("保存先を「\(url.lastPathComponent)」に設定しました")
    }
    func setAlbum(_ name: String) {
        d.removeObject(forKey: "bookmark"); d.removeObject(forKey: "folderName")
        d.set(name, forKey: "album")
        folderName = nil
        album = name
        show("保存先を「\(label)」に設定しました")
    }
    func show(_ s: String) {
        toast = s
        Task { try? await Task.sleep(nanoseconds: 4_000_000_000); if toast == s { toast = nil } }
    }

    func run() async {
        savePrefs()
        var folder: URL?
        var scoped = false
        var target: PHAssetCollection?
        if folderName != nil {
            var stale = false
            guard let bm = d.data(forKey: "bookmark"),
                  let u = try? URL(resolvingBookmarkData: bm, bookmarkDataIsStale: &stale) else {
                show("保存先を開けません。選び直してください"); return
            }
            scoped = u.startAccessingSecurityScopedResource()
            if stale, let n = try? u.bookmarkData() { d.set(n, forKey: "bookmark") }
            folder = u
        } else {
            guard await PHPhotoLibrary.requestAuthorization(for: .readWrite) == .authorized else {
                show("設定アプリで写真へのフルアクセスを許可してください"); return
            }
            target = findAlbum()
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = f.string(from: Date())
        let list = items, c = crop, q = quality / 100
        let dir = folder, al = target
        var ok = 0
        progress = 0
        for (i, item) in list.enumerated() {
            let base = (item.name as NSString).deletingPathExtension
            let done = await Task.detached { () -> Bool in
                guard let full = decode(item.data, max: max(item.w, item.h)),
                      let cut = full.cropping(to: c.pixels(full.width, full.height)),
                      let jpg = UIImage(cgImage: cut).jpegData(compressionQuality: q) else { return false }
                do {
                    if let dir {
                        var out = dir.appendingPathComponent("\(base)_\(stamp).jpg")
                        if FileManager.default.fileExists(atPath: out.path) {
                            out = dir.appendingPathComponent("\(base)_\(stamp)_\(i + 1).jpg")
                        }
                        try jpg.write(to: out, options: .atomic)
                    } else {
                        try PHPhotoLibrary.shared().performChangesAndWait {
                            let req = PHAssetCreationRequest.forAsset()
                            let o = PHAssetResourceCreationOptions(); o.originalFilename = "\(base)_\(stamp).jpg"
                            req.addResource(with: .photo, data: jpg, options: o)
                            if let al, let ph = req.placeholderForCreatedAsset {
                                PHAssetCollectionChangeRequest(for: al)?.addAssets([ph] as NSArray)
                            }
                        }
                    }
                    return true
                } catch { return false }
            }.value
            if done { ok += 1 }
            progress = Double(i + 1) / Double(list.count)
        }
        if scoped { folder?.stopAccessingSecurityScopedResource() }
        progress = nil
        // 失敗があれば一覧を残す
        if ok == list.count { clear() }
        show("完了: \(ok)/\(list.count)枚を \(label) に保存しました")
    }

    private func findAlbum() -> PHAssetCollection? {
        let name = album
        let o = PHFetchOptions(); o.predicate = NSPredicate(format: "title = %@", name)
        if let a = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: o).firstObject { return a }
        var id = ""
        try? PHPhotoLibrary.shared().performChangesAndWait {
            id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
                .placeholderForCreatedAssetCollection.localIdentifier
        }
        return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }
}
