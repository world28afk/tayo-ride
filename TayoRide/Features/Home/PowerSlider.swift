import SwiftUI

/// 滑动开机：拖到 65% 以上松手触发，未到阈值回弹。
/// 开机成功后由首页切成「点击关机」按钮。
struct PowerSlider: View {
    var title: String = "滑动开机"
    var onComplete: () -> Void

    @State private var dragOffset: CGFloat = 0

    private let knobSize: CGFloat = 42
    private let trackHeight: CGFloat = 52

    var body: some View {
        GeometryReader { geo in
            let maxOffset = max(0, geo.size.width - knobSize - 10)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: trackHeight / 2, style: .continuous)
                    .fill(Theme.Palette.surfaceSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: trackHeight / 2, style: .continuous)
                            .strokeBorder(Theme.Palette.separator, lineWidth: 0.6)
                    )

                RoundedRectangle(cornerRadius: trackHeight / 2, style: .continuous)
                    .fill(Theme.Palette.success.opacity(0.18))
                    .frame(width: dragOffset + knobSize + 6)

                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .opacity(dragOffset > 6 ? 0 : 1)
                    .animation(.easeOut(duration: 0.12), value: dragOffset > 6)

                Circle()
                    .fill(Theme.Palette.surface)
                    .frame(width: knobSize, height: knobSize)
                    .overlay(
                        Image(systemName: "power")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.Palette.accent)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 2)
                    .offset(x: 5 + dragOffset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                dragOffset = min(max(0, value.translation.width), maxOffset)
                            }
                            .onEnded { _ in
                                if dragOffset >= maxOffset * 0.65 {
                                    onComplete()
                                }
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    dragOffset = 0
                                }
                            }
                    )
            }
        }
        .frame(height: trackHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }
}
