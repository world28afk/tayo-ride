import SwiftUI
import UIKit

/// 品牌背景字：Michroma + 描边加粗（faux-bold）+ 负字距。
///
/// SwiftUI 的 `Text` 不能直接描边，用 `UILabel` + `NSAttributedString`：
/// - `strokeWidth` 为负值表示「填充 + 描边」，单位是字号的百分比；
/// - `kern` 为负值收紧字距。
struct BrandWordmark: UIViewRepresentable {
    var text: String
    var size: CGFloat
    var color: Color
    /// 负值 = 填充 + 描边；`-6` 约等于 108pt 字号下 6px 描边。
    var strokePercent: CGFloat = -6
    /// 字距（em），负值收紧。
    var trackingEm: CGFloat = -0.04

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.backgroundColor = .clear
        label.textAlignment = .center
        label.numberOfLines = 1
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.35
        label.lineBreakMode = .byClipping
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        _ = Theme.Font.brand(size)   // 触发 CTFontManager 兜底注册

        let font = UIFont(name: "Michroma-Regular", size: size)
            ?? UIFont.systemFont(ofSize: size, weight: .black)
        let resolved = UIColor(color)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byClipping

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: resolved,
            .strokeColor: resolved,
            .strokeWidth: strokePercent,
            .kern: trackingEm * size,
            .paragraphStyle: paragraph
        ]
        label.attributedText = NSAttributedString(string: text, attributes: attributes)
    }
}
