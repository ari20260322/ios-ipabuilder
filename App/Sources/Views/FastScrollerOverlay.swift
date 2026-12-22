import SwiftUI

struct FastScrollerOverlay: View {
    let itemCount: Int
    let contentHeight: CGFloat
    let viewportHeight: CGFloat
    let scrollOffset: CGFloat
    let onScrubRatio: (CGFloat) -> Void

    @State private var isVisible = false
    @State private var isDragging = false
    @State private var dragRatio: CGFloat = 0
    @State private var hideTask: Task<Void, Never>?

    private var canScroll: Bool {
        itemCount > 1 && (contentHeight - viewportHeight) > 10
    }

    private var currentRatio: CGFloat {
        if isDragging { return dragRatio }
        let maxScroll = max(1, contentHeight - viewportHeight)
        return min(1, max(0, scrollOffset / maxScroll))
    }

    var body: some View {
        GeometryReader { geo in
            let trackHeight = geo.size.height
            let thumbHeight = max(44, min(trackHeight, (viewportHeight / max(1, contentHeight)) * trackHeight))
            let maxTop = max(0, trackHeight - thumbHeight)
            let topOffset = currentRatio * maxTop

            if canScroll {
                ZStack(alignment: .topTrailing) {
                    Color.clear
                    Capsule()
                        .fill(isDragging ? Theme.brownDark : Theme.brownPrimary.opacity(0.62))
                        .frame(width: isDragging ? 9 : 6, height: thumbHeight)
                        .padding(.trailing, 3)
                        .offset(y: topOffset)
                        .animation(.easeOut(duration: 0.12), value: isDragging)
                }
                .frame(width: 28, height: trackHeight)
                .contentShape(Rectangle())
                .opacity((isVisible || isDragging) ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: isVisible || isDragging)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                                hideTask?.cancel()
                            }
                            let rel = min(maxTop, max(0, value.location.y - thumbHeight / 2))
                            let ratio = maxTop > 0 ? rel / maxTop : 0
                            dragRatio = ratio
                            onScrubRatio(ratio)
                        }
                        .onEnded { _ in
                            isDragging = false
                            scheduleHide()
                        }
                )
            }
        }
        .frame(width: 28)
        .onChange(of: scrollOffset) { _ in
            guard canScroll else { return }
            isVisible = true
            scheduleHide()
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            if !isDragging {
                isVisible = false
            }
        }
    }
}
