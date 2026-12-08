import SwiftUI

/// 向右滑动解锁。对齐原版控车页的滑动条：
/// 拖到 70% 以上松手触发，未到阈值自动回弹。
struct SlideToUnlock: View {
    var title: String = "向右滑动解锁"
    var onUnlock: () -> Void

    @State private var dragOffset: CGFloat = 0
    @GestureState private var isDragging = false

    private let knobSize: CGFloat = 48
    private let trackHeight: CGFloat = 56

    var body: some View {
        GeometryReader { geo in
            let maxOffset = max(0, geo.size.width - knobSize - 12)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    .fill(Theme.Palette.surfaceSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                            .stroke(Theme.Palette.separator, lineWidth: 1)
                    )

                // 进度填充
                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    .fill(Theme.Palette.success.opacity(0.22))
                    .frame(width: dragOffset + knobSize + 6)

                HStack {
                    Spacer()
                    Text(title)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .opacity(dragOffset > 8 ? 0 : 1)
                    Spacer()
                }

                RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    .fill(Theme.Palette.surface)
                    .frame(width: knobSize, height: trackHeight - 8)
                    .overlay(
                        Image(systemName: "lock.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.Palette.accent)
                    )
                    .offset(x: 6 + dragOffset)
                    .gesture(
                        DragGesture()
                            .updating($isDragging) { _, state, _ in state = true }
                            .onChanged { value in
                                dragOffset = min(max(0, value.translation.width), maxOffset)
                            }
                            .onEnded { _ in
                                if dragOffset >= maxOffset * 0.7 {
                                    onUnlock()
                                }
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                    dragOffset = 0
                                }
                            }
                    )
            }
        }
        .frame(height: trackHeight)
    }
}
