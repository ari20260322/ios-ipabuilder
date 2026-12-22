import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

extension Color {
    init(hex: UInt) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let deep = Color(hex: 0x1C1511), panel = Color(hex: 0x2B201A), header = Color(hex: 0x362820)
    static let border = Color(hex: 0x543E32), btn = Color(hex: 0x6D4C3D), caramel = Color(hex: 0xE0A96D)
    static let cream = Color(hex: 0xF5EDE6), tan = Color(hex: 0xC4B0A0)
}

struct Picked: Transferable {
    let name: String
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { r in
            Picked(name: r.file.lastPathComponent, data: try Data(contentsOf: r.file))
        }
    }
}

struct MainView: View {
    @StateObject private var m = Model()
    @State private var zoom: CGFloat = 1
    @State private var askSource = false
    @State private var askSave = false
    @State private var showPhotos = false
    @State private var showImporter = false
    @State private var pickFolder = false
    @State private var albumText = ""
    @State private var picked: [PhotosPickerItem] = []
    private var busy: Bool { m.progress != nil }
    private let shared: [NSItemProvider]
    private let close: (() -> Void)?

    init(shared: [NSItemProvider] = [], close: (() -> Void)? = nil) {
        self.shared = shared
        self.close = close
    }

    var body: some View {
        GeometryReader { g in
            let h = max(g.size.height - 180, 100)
            VStack(spacing: 6) {
                toolbar
                previewPanel.frame(height: h * 0.66)
                listPanel
                bottom
            }
        }
        .background(Color.deep.ignoresSafeArea())
        .task {
            var new: [Item] = []
            for p in shared {
                if let item = await load(p) { new.append(item) }
            }
            if !new.isEmpty { m.add(new) }
        }
        .foregroundColor(.cream)
        .disabled(busy)
        .overlay(alignment: .bottom) {
            if let t = m.toast {
                Text(t).font(.footnote).padding(12).background(Color.panel).cornerRadius(12).padding(.bottom, 70).padding(.horizontal, 16)
            }
        }
        .overlay { if askSource { sourceCard } else if askSave { saveCard } }
        .photosPicker(isPresented: $showPhotos, selection: $picked, maxSelectionCount: 100, matching: .images)
        .onChange(of: picked) { list in
            guard !list.isEmpty else { return }
            Task {
                var new: [Item] = []
                for p in list {
                    if let f = try? await p.loadTransferable(type: Picked.self),
                       let item = makeItem(name: f.name, data: f.data) { new.append(item) }
                }
                m.add(new)
                picked = []
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: pickFolder ? [.folder] : [.image],
                      allowsMultipleSelection: !pickFolder) { result in
            guard let urls = try? result.get() else { return }
            if pickFolder { if let u = urls.first { m.setFolder(u) }; return }
            m.add(urls.compactMap { u in
                let ok = u.startAccessingSecurityScopedResource()
                defer { if ok { u.stopAccessingSecurityScopedResource() } }
                return (try? Data(contentsOf: u)).flatMap { makeItem(name: u.lastPathComponent, data: $0) }
            })
        }
    }

    private func load(_ p: NSItemProvider) async -> Item? {
        await withCheckedContinuation { done in
            _ = p.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
                done.resume(returning: url.flatMap { u in
                    (try? Data(contentsOf: u)).flatMap { makeItem(name: u.lastPathComponent, data: $0) }
                })
            }
        }
    }

    private func card<C: View>(_ title: String, hide: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea().onTapGesture(perform: hide)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 15, weight: .bold)).padding(14)
                Divider()
                content()
            }
            .frame(maxWidth: 330).background(Color.panel).cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.border))
            .padding(24)
        }
    }
    private func option(_ title: String, _ sub: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13.5))
                if let sub { Text(sub).font(.system(size: 11)).foregroundColor(.tan) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
    }
    private var sourceCard: some View {
        card("画像の追加方法", hide: { askSource = false }) {
            option("フォトから選択") { askSource = false; showPhotos = true }
            Divider()
            option("ファイルから選択") { askSource = false; pickFolder = false; showImporter = true }
        }
    }
    private func folder() { askSave = false; pickFolder = true; showImporter = true }
    private var saveCard: some View {
        card("保存先の設定", hide: { askSave = false }) {
            VStack(alignment: .leading, spacing: 4) {
                Text("現在の保存先").font(.system(size: 10.5)).foregroundColor(.tan)
                Text(m.label).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundColor(.caramel)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 12).background(Color.deep)
            option("ファイルアプリからフォルダを選択", "選択したフォルダへ直接保存します", action: folder)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("保存先アルバム名を指定（写真アプリ）").font(.system(size: 10.5)).foregroundColor(.tan)
                HStack(spacing: 6) {
                    TextField("例: RalphaDroid", text: $albumText).font(.system(size: 12))
                        .padding(.horizontal, 10).frame(height: 34).background(Color.deep).cornerRadius(6)
                    chip("設定") {
                        let n = albumText.trimmingCharacters(in: .whitespaces)
                        if !n.isEmpty { m.setAlbum(n); askSave = false }
                    }
                }
                HStack(spacing: 5) {
                    ForEach(["このiPhone内", "iCloud Drive", "Download"], id: \.self) { name in
                        Button(name, action: folder).font(.system(size: 10.5)).foregroundColor(.tan)
                            .padding(.horizontal, 9).padding(.vertical, 4).background(Color.header).clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            option("デフォルトに戻す", "Pictures/RalphaDroid") { m.setAlbum("RalphaDroid"); askSave = false }
            Divider()
            HStack { Spacer(); chip("閉じる") { askSave = false } }.padding(10)
        }
    }

    private func chip(_ title: String, icon: String? = nil, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 12)).lineLimit(1).fixedSize()
            .padding(.horizontal, 10).frame(height: 34)
            .foregroundColor(on ? .caramel : .cream)
            .background(Color.btn).cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? Color.caramel : Color.border))
        }
    }
    private var toolbar: some View {
        HStack(spacing: 6) {
            Text("RalphaDroid").font(.system(size: 17, weight: .bold)).foregroundColor(.caramel).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            chip("保存先", icon: "folder", on: m.folderName != nil || m.album != "RalphaDroid") { askSave = true }
            chip("+ 画像追加") { askSource = true }
            chip("クリア") { m.clear(); zoom = 1 }
        }
        .padding(.horizontal, 10).frame(height: 50).background(Color.panel)
    }
    private func pct(_ v: CGFloat) -> Int { Int((v * 100).rounded()) }
    private var previewPanel: some View {
        VStack(spacing: 6) {
            HStack {
                Text("範囲: L\(pct(m.crop.l))% T\(pct(m.crop.t))% R\(pct(m.crop.r))% B\(pct(m.crop.b))%")
                    .font(.system(size: 11, design: .monospaced)).foregroundColor(.caramel)
                Spacer()
                Text(zoom > 1.02 ? String(format: "拡大: %.1fx (ダブルタップで戻す)", Double(zoom)) : "ピンチで拡大縮小 / 枠ドラッグ")
                    .font(.system(size: 11)).foregroundColor(.tan)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            ZStack {
                Color(hex: 0x120D0A)
                if let img = m.preview {
                    CropView(image: img, crop: $m.crop, zoom: $zoom, commit: { m.savePrefs() })
                }
            }
        }
        .padding(8).background(Color.panel).cornerRadius(8).padding(.horizontal, 8)
    }
    private var listPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("対象: \(m.items.count)枚").font(.system(size: 12, weight: .bold))
                Text("JPEG品質: \(Int(m.quality))%").font(.system(size: 12, design: .monospaced)).foregroundColor(.caramel)
                Slider(value: $m.quality, in: 10...100, step: 1) { editing in if !editing { m.savePrefs() } }.tint(.caramel)
            }
            .padding(.horizontal, 10).frame(height: 38).background(Color.header)
            ScrollView {
                if m.items.isEmpty {
                    Text("右上の「+ 画像追加」または他アプリの「共有」から\n画像を追加してください\n（行タップでプレビュー基準画像を切替）")
                        .font(.system(size: 12)).foregroundColor(.tan).multilineTextAlignment(.center).padding(.top, 16)
                }
                LazyVStack(spacing: 0) {
                    ForEach(Array(m.items.enumerated()), id: \.element.id) { i, item in row(i, item) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.panel).cornerRadius(8).padding(.horizontal, 8)
    }
    private func row(_ i: Int, _ item: Item) -> some View {
        let out = m.crop.pixels(item.w, item.h)
        return HStack(spacing: 8) {
            Image(uiImage: item.thumb).resizable().scaledToFill().frame(width: 30, height: 30).clipped()
            VStack(alignment: .leading) {
                Text(item.name).font(.system(size: 12, weight: .bold))
                Text("\(String(item.w))x\(String(item.h))  (\(String(max(item.data.count / 1024, 1))) KB)").font(.system(size: 10.5)).foregroundColor(.tan)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text("→ \(String(Int(out.width)))x\(String(Int(out.height))) .jpg").font(.system(size: 11, design: .monospaced)).foregroundColor(.caramel).fixedSize()
            Button { m.remove(i) } label: { Image(systemName: "xmark").frame(width: 28, height: 28) }.foregroundColor(.tan)
        }
        .padding(.horizontal, 10).frame(height: 44)
        .background(i == m.active ? Color(hex: 0x463328) : i % 2 == 1 ? Color(hex: 0x241B16) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { m.select(i) }
    }
    private var bottom: some View {
        VStack(spacing: 6) {
            if let p = m.progress { ProgressView(value: p).tint(.caramel) }
            Button {
                Task {
                    await m.run()
                    if let close, m.items.isEmpty {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        close()
                    }
                }
            } label: {
                Text("一括トリミング＆JPEG変換実行").font(.system(size: 14, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .foregroundColor(.deep).background(Color.caramel).cornerRadius(8)
            }
            .disabled(m.items.isEmpty).opacity(m.items.isEmpty ? 0.35 : 1)
        }
        .padding(8)
    }
}
