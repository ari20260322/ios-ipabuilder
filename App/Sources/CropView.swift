import SwiftUI

struct CropView: View {
    let image: UIImage
    @Binding var crop: Crop
    @Binding var zoom: CGFloat
    let commit: () -> Void
    @State private var pan = CGSize.zero
    @State private var start: (crop: Crop, pan: CGSize, mode: Mode)?
    @State private var baseZoom: CGFloat?
    @State private var lastTap = Date.distantPast
    enum Mode { case edges(Bool, Bool, Bool, Bool), move, pan, none }

    private func imageRect(_ size: CGSize) -> CGRect {
        let s = min((size.width - 24) / image.size.width, (size.height - 24) / image.size.height) * zoom
        let w = image.size.width * s, h = image.size.height * s
        return CGRect(x: size.width / 2 + pan.width - w / 2, y: size.height / 2 + pan.height - h / 2, width: w, height: h)
    }
    private func cropRect(_ i: CGRect) -> CGRect {
        CGRect(x: i.minX + i.width * crop.l, y: i.minY + i.height * crop.t,
               width: i.width * (crop.r - crop.l), height: i.height * (crop.b - crop.t))
    }
    private func mode(_ p: CGPoint, _ c: CGRect) -> Mode {
        let s: CGFloat = 22
        if c.insetBy(dx: -s, dy: -s).contains(p) {
            var l = abs(p.x - c.minX) <= s, r = abs(p.x - c.maxX) <= s
            var t = abs(p.y - c.minY) <= s, b = abs(p.y - c.maxY) <= s
            if l && r { l = p.x < c.midX; r = !l }
            if t && b { t = p.y < c.midY; b = !t }
            if l || r || t || b { return .edges(l, t, r, b) }
            if c.contains(p) { return .move }
        }
        return zoom > 1 ? .pan : .none
    }
    private func clampPan(_ size: CGSize) {
        let i = imageRect(size)
        let x = max(0, (i.width - size.width * 0.5) / 2), y = max(0, (i.height - size.height * 0.5) / 2)
        pan = CGSize(width: min(max(pan.width, -x), x), height: min(max(pan.height, -y), y))
        if zoom <= 1.01 { zoom = 1; pan = .zero }
    }
    private func drag(_ v: DragGesture.Value, _ size: CGSize) {
        guard baseZoom == nil else { return }
        let i = imageRect(size)
        if start == nil { start = (crop, pan, mode(v.startLocation, cropRect(i))) }
        guard let s = start else { return }
        let dx = v.translation.width / i.width, dy = v.translation.height / i.height
        var c = s.crop
        switch s.mode {
        case let .edges(l, t, r, b):
            if l { c.l = min(max(c.l + dx, 0), c.r - 0.05) }
            if t { c.t = min(max(c.t + dy, 0), c.b - 0.05) }
            if r { c.r = max(min(c.r + dx, 1), c.l + 0.05) }
            if b { c.b = max(min(c.b + dy, 1), c.t + 0.05) }
        case .move:
            let x = min(max(dx, -c.l), 1 - c.r), y = min(max(dy, -c.t), 1 - c.b)
            c.l += x; c.r += x; c.t += y; c.b += y
        case .pan:
            pan = CGSize(width: s.pan.width + v.translation.width, height: s.pan.height + v.translation.height)
            clampPan(size)
        case .none: break
        }
        crop = c
    }
    private func end(_ v: DragGesture.Value, _ size: CGSize) {
        start = nil
        commit()
        guard abs(v.translation.width) + abs(v.translation.height) < 8 else { return }
        if Date().timeIntervalSince(lastTap) < 0.3 {
            if zoom > 1.05 { zoom = 1; pan = .zero }
            else {
                zoom = 2.2
                pan = CGSize(width: (size.width / 2 - v.location.x) * 1.2, height: (size.height / 2 - v.location.y) * 1.2)
                clampPan(size)
            }
            lastTap = .distantPast
        } else { lastTap = Date() }
    }

    var body: some View {
        GeometryReader { g in
            let i = imageRect(g.size), c = cropRect(i)
            Canvas { ctx, _ in
                ctx.draw(Image(uiImage: image), in: i)
                var dim = Path(i); dim.addRect(c)
                ctx.fill(dim, with: .color(.black.opacity(0.63)), style: FillStyle(eoFill: true))
                var grid = Path()
                for k in 1...2 {
                    let x = c.minX + c.width * CGFloat(k) / 3, y = c.minY + c.height * CGFloat(k) / 3
                    grid.move(to: CGPoint(x: x, y: c.minY)); grid.addLine(to: CGPoint(x: x, y: c.maxY))
                    grid.move(to: CGPoint(x: c.minX, y: y)); grid.addLine(to: CGPoint(x: c.maxX, y: y))
                }
                ctx.stroke(grid, with: .color(.cream.opacity(0.47)), lineWidth: 1)
                ctx.stroke(Path(c), with: .color(.caramel), lineWidth: 2)
                for x in [c.minX, c.maxX] {
                    for y in [c.minY, c.maxY] {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 7.5, y: y - 7.5, width: 15, height: 15)), with: .color(.caramel))
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag($0, g.size) }
                .onEnded { end($0, g.size) })
            .simultaneousGesture(MagnificationGesture()
                .onChanged { m in
                    if baseZoom == nil {
                        baseZoom = zoom
                        if let s = start { crop = s.crop }
                        start = nil
                    }
                    zoom = min(max((baseZoom ?? 1) * m, 1), 6)
                    clampPan(g.size)
                }
                .onEnded { _ in baseZoom = nil })
            .onChange(of: zoom) { z in if z == 1 { pan = .zero } }
        }
        .clipped()
    }
}
