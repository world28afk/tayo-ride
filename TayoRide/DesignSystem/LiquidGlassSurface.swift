import SwiftUI
import UIKit
import LiquidGlassKit

/// Apple Liquid Glass 的 iOS 17+ 回退实现。
///
/// 使用 `LiquidGlassKit` 的 Metal 着色器：真实背景采样、折射、色散、
/// Fresnel 边缘高光与交互按压。iOS 26+ 会自动使用系统 `UIGlassEffect`。
struct LiquidGlassSurface: UIViewRepresentable {
    var cornerRadius: CGFloat = Theme.Radius.md
    var style: LiquidGlassEffect.Style = .regular
    var tintColor: UIColor?
    var interactive: Bool = false

    func makeUIView(context: Context) -> LiquidGlassEffectView {
        let effect = LiquidGlassEffect(style: style, isNative: true)
        effect.isInteractive = interactive
        effect.tintColor = tintColor
        let view = LiquidGlassEffectView(effect: effect)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = interactive
        view.layer.cornerRadius = cornerRadius
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ view: LiquidGlassEffectView, context: Context) {
        view.layer.cornerRadius = cornerRadius
        if let effect = view.effect as? LiquidGlassEffect {
            effect.isInteractive = interactive
            effect.tintColor = tintColor
        }
        view.isUserInteractionEnabled = interactive
    }
}

extension View {
    /// 在内容背后铺一层 Liquid Glass。`tint` 用于给玻璃着色，不遮挡背景。
    func liquidGlassBackground(
        cornerRadius: CGFloat = Theme.Radius.md,
        tint: UIColor? = nil,
        interactive: Bool = false
    ) -> some View {
        background {
            LiquidGlassSurface(
                cornerRadius: cornerRadius,
                tintColor: tint,
                interactive: interactive
            )
        }
    }
}
