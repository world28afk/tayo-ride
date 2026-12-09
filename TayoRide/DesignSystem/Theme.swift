import SwiftUI
import CoreText

/// 设计令牌。
///
/// 视觉方向：九号那种「大留白 + 单一强调色 + 大号数字」的卡片式布局，
/// 但强调色换成升仕的品牌红，弱化装饰、强化信息层级。
public enum Theme {

    // MARK: - 颜色

    public enum Palette {
        /// 品牌主色（升仕红）
        public static let accent = Color(light: 0xE23A2E, dark: 0xFF5A4E)
        /// 主色上的文字
        public static let onAccent = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
        /// 页面背景
        public static let background = Color(light: 0xF4F5F7, dark: 0x0E0F12)
        /// 卡片背景
        public static let surface = Color(light: 0xFFFFFF, dark: 0x1A1C21)
        /// 次级卡片 / 内嵌块
        public static let surfaceSecondary = Color(light: 0xEFF1F4, dark: 0x24272E)
        /// 主文字
        public static let textPrimary = Color(light: 0x121417, dark: 0xF5F6F8)
        /// 次文字
        public static let textSecondary = Color(light: 0x6B7280, dark: 0x9CA3AF)
        /// 分割线
        public static let separator = Color(light: 0xE5E7EB, dark: 0x2E323A)
        /// 成功
        public static let success = Color(light: 0x1FA971, dark: 0x34D399)
        /// 警告
        public static let warning = Color(light: 0xF59E0B, dark: 0xFBBF24)
        /// 危险
        public static let danger = Color(light: 0xDC2626, dark: 0xF87171)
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

        /// 品牌/展示字体：Michroma（`Resources/Michroma-Regular.ttf`）。
        /// 字体缺失时 `Font.custom` 会自动回退到系统字体，不会崩。
        public static func brand(_ size: CGFloat) -> SwiftUI.Font {
            BrandFontRegistry.registerIfNeeded()
            return .custom("Michroma-Regular", size: size)
        }
    }
}

/// 运行时再注册一次字体：`Info.plist` 的 `UIAppFonts` 是主通道，
/// 这里兜底防止 XcodeGen 改了资源打包路径导致字体没进 bundle 根目录。
private enum BrandFontRegistry {
    static let registered: Bool = {
        guard let url = Bundle.main.url(forResource: "Michroma-Regular", withExtension: "ttf") else {
            return false
        }
        var error: Unmanaged<CFError>?
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
    }()

    static func registerIfNeeded() {
        _ = registered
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
