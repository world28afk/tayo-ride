import SwiftUI

/// 设计令牌。
///
/// 视觉方向：九号那种「大留白 + 单一强调色 + 大号数字」的卡片式布局，
/// 但强调色换成升仕的品牌红，弱化装饰、强化信息层级。
public enum Theme {

    // MARK: - 颜色

    public enum Palette {
        /// 主强调色（九号式蓝）
        public static let accent = Color(light: 0x2F6BFF, dark: 0x5B8CFF)
        /// 品牌红，仅用于品牌标识/危险强调
        public static let brand = Color(light: 0xE23A2E, dark: 0xFF5A4E)
        /// 主色上的文字
        public static let onAccent = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// 页面背景（极浅蓝灰）
        public static let background = Color(light: 0xF3F6FB, dark: 0x0B0F18)
        /// 卡片背景
        public static let surface = Color(light: 0xFFFFFF, dark: 0x151A24)
        /// 次级卡片 / 内嵌块
        public static let surfaceSecondary = Color(light: 0xEDF2FA, dark: 0x1E2532)
        /// 主文字（深海军蓝）
        public static let textPrimary = Color(light: 0x111827, dark: 0xF5F7FB)
        /// 次文字
        public static let textSecondary = Color(light: 0x6B7280, dark: 0x9CA3AF)
        /// 分割线
        public static let separator = Color(light: 0xE3E9F2, dark: 0x2A3240)
        /// 成功
        public static let success = Color(light: 0x1FA971, dark: 0x34D399)
        /// 警告
        public static let warning = Color(light: 0xF59E0B, dark: 0xFBBF24)
        /// 危险
        public static let danger = Color(light: 0xDC2626, dark: 0xF87171)
        /// 辅助色：青、紫、橙、绿
        public static let cyan = Color(light: 0x06B6D4, dark: 0x22D3EE)
        public static let violet = Color(light: 0x7C5CFF, dark: 0xA78BFA)
        public static let orange = Color(light: 0xFF8A3D, dark: 0xFFA76B)
        public static let mint = Color(light: 0x10B981, dark: 0x34D399)
    }

    // MARK: - 间距

    public enum Spacing {
        public static let xxs: CGFloat = 4
        public static let xs: CGFloat = 8
        public static let sm: CGFloat = 12
        public static let md: CGFloat = 16
        public static let lg: CGFloat = 20
        public static let xl: CGFloat = 28
        public static let xxl: CGFloat = 36
    }

    // MARK: - 圆角

    public enum Radius {
        public static let sm: CGFloat = 10
        public static let md: CGFloat = 16
        public static let lg: CGFloat = 22
        public static let pill: CGFloat = 999
    }

    // MARK: - 字体

    public enum Font {
        public static let hero = SwiftUI.Font.system(size: 44, weight: .bold, design: .rounded)
        public static let metric = SwiftUI.Font.system(size: 28, weight: .semibold, design: .rounded)
        public static let title = SwiftUI.Font.system(size: 20, weight: .semibold)
        public static let headline = SwiftUI.Font.system(size: 16, weight: .semibold)
        public static let body = SwiftUI.Font.system(size: 15, weight: .regular)
        public static let caption = SwiftUI.Font.system(size: 12, weight: .medium)
        public static let mono = SwiftUI.Font.system(size: 13, weight: .regular, design: .monospaced)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light)
        })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: 1
        )
    }
}
