import SwiftUI
import UIKit

/// 滑动开机。
///
/// 参考 Apple HIG 的触控建议做的细节：
/// - 滑块 44pt，满足最小触控区域，整条轨道都可拖动；
/// - 拖动时有按压缩放 + 阴影变化（可见的 press state）；
/// - 越过 85% 进入待释放状态：轨道描边与光晕变成主色，文案切成「松手开机」；
/// - 进入待释放与松手成功时用 UIKit 触感反馈（兼容 iOS 16）；
/// - 未到阈值用弹簧回弹；触发后滑块停在终点再归位。
struct PowerSlider: View {
    var title: String = "滑动开机"
    var onComplete: () -> Void

    @State private var offset: CGFloat = 0
    @State private var isDragging = false
    @State private var armed = false
    @State private var hintNudge = false

    private let knobSize: CGFloat = 44
    private let trackHeight: CGFloat = 56
    private let armRatio: CGFloat = 0.85

    var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.width - knobSize - 12)
            let progress = min(1, max(0, offset / travel))

            ZStack(alignment: .leading) {
                track
                fill(progress: progress)
                hint(progress: progress)
                knob
                    .offset(x: 6 + offset)
                    .gesture(drag(travel: travel))
            }
        }
        .frame(height: trackHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("向右拖动到底即可开机")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onComplete() }
    }

    // MARK: - 轨道

    private var track: some View {
        Capsule(style: .continuous)
            .fill(Theme.Palette.surfaceSecondary)
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        armed ? Theme.Palette.accent.opacity(0.55) : Theme.Palette.separator.opacity(0.9),
                        lineWidth: armed ? 1 : 0.6
                    )
            )
            .shadow(color: Theme.Palette.accent.opacity(armed ? 0.22 : 0), radius: 10)
            .animation(.easeOut(duration: 0.18), value: armed)
    }

    private func fill(progress: CGFloat) -> some View {
        Capsule(style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Theme.Palette.accent.opacity(0.22),
                        Theme.Palette.accent.opacity(0.55)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 6 + knobSize + offset)
            .opacity(progress > 0.02 ? 1 : 0)
            .animation(.easeOut(duration: 0.14), value: progress > 0.02)
    }

    private func hint(progress: CGFloat) -> some View {
        HStack(spacing: 5) {
            Text(armed ? "松手开机" : title)
                .font(.system(size: 11, weight: .semibold))
            Image(systemName: "chevron.right.2")
                .font(.system(size: 9, weight: .bold))
                .offset(x: hintNudge ? 1.5 : -1.5)
                .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: hintNudge)
                .onAppear { hintNudge = true }
        }
        .foregroundStyle(armed ? Theme.Palette.accent : Theme.Palette.textSecondary)
        .frame(maxWidth: .infinity)
        .offset(x: knobSize / 2)
        .opacity(armed ? 1 : max(0, 1 - progress * 1.5))
        .animation(.easeOut(duration: 0.15), value: armed)
        .allowsHitTesting(false)
    }

    private var knob: some View {
        ZStack {
            Circle()
                .fill(Color.white)
            Circle()
                .strokeBorder(Theme.Palette.separator.opacity(0.7), lineWidth: 0.6)
            Image(systemName: "power")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.Palette.accent)
        }
        .frame(width: knobSize, height: knobSize)
        .shadow(
            color: .black.opacity(isDragging ? 0.18 : 0.10),
            radius: isDragging ? 8 : 4,
            x: 0,
            y: isDragging ? 4 : 2
        )
        .scaleEffect(isDragging ? 1.06 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: isDragging)
    }

    // MARK: - 手势

    private func drag(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDragging {
                    withAnimation(.easeOut(duration: 0.15)) { isDragging = true }
                }
                offset = min(max(0, value.translation.width), travel)

                let shouldArm = offset >= travel * armRatio
                if shouldArm != armed {
                    armed = shouldArm
                    if shouldArm {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                }
            }
            .onEnded { _ in
                isDragging = false
                if armed {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
                        offset = travel
                    }
                    onComplete()
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 420_000_000)
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                            offset = 0
                            armed = false
                        }
                    }
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                        offset = 0
                        armed = false
                    }
                }
            }
    }
}
