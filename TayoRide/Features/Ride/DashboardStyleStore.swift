import SwiftUI
import UIKit
import TayoCore

/// 自定义仪表主题。
///
/// 对应 ShiRide 1.3.30 的「骑仕仪表 / 运动仪表 / 潮流主题 / 极简」：
/// - 同一套数据，四套视觉；
/// - 支持自定义背景图（相册选图），实时预览；
/// - 左右滑动切换表盘。
enum DashboardTheme: String, CaseIterable, Identifiable, Sendable {
    case classic
    case sport
    case trend
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return "骑仕经典"
        case .sport: return "运动仪表"
        case .trend: return "潮流主题"
        case .minimal: return "极简夜色"
        }
    }

    var subtitle: String {
        switch self {
        case .classic: return "红黑仪表，信息最全"
        case .sport: return "高对比速度环，偏运动"
        case .trend: return "渐变氛围，适合自定义背景"
        case .minimal: return "黑底白字，最省电"
        }
    }

    var accent: Color {
        switch self {
        case .classic: return Color(red: 0.92, green: 0.20, blue: 0.16)
        case .sport: return Color(red: 0.20, green: 0.85, blue: 1.00)
        case .trend: return Color(red: 0.95, green: 0.45, blue: 0.85)
        case .minimal: return Color(red: 0.92, green: 0.94, blue: 0.98)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .classic: return Color(red: 1.00, green: 0.62, blue: 0.20)
        case .sport: return Color(red: 0.98, green: 0.86, blue: 0.22)
        case .trend: return Color(red: 0.45, green: 0.55, blue: 1.00)
        case .minimal: return Color(red: 0.60, green: 0.64, blue: 0.72)
        }
    }

    var backgroundColors: [Color] {
        switch self {
        case .classic:
            return [Color(red: 0.05, green: 0.05, blue: 0.07),
                    Color(red: 0.16, green: 0.03, blue: 0.03)]
        case .sport:
            return [Color(red: 0.02, green: 0.06, blue: 0.13),
                    Color(red: 0.01, green: 0.16, blue: 0.26)]
        case .trend:
            return [Color(red: 0.10, green: 0.03, blue: 0.18),
                    Color(red: 0.26, green: 0.04, blue: 0.20)]
        case .minimal:
            return [Color(red: 0.03, green: 0.03, blue: 0.04),
                    Color(red: 0.08, green: 0.08, blue: 0.10)]
        }
    }
}

/// 仪表样式持久化。背景图放 App Group，主 App 与广播扩展都能读。
final class DashboardStyleStore: ObservableObject {
    static let shared = DashboardStyleStore()

    @Published var theme: DashboardTheme {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }
    @Published var backgroundImage: UIImage?
    @Published var backgroundOpacity: Double {
        didSet { defaults.set(backgroundOpacity, forKey: Keys.opacity) }
    }
    @Published var backgroundBlur: Double {
        didSet { defaults.set(backgroundBlur, forKey: Keys.blur) }
    }

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let theme = "dashboard.theme"
        static let opacity = "dashboard.background.opacity"
        static let blur = "dashboard.background.blur"
    }

    private var backgroundURL: URL? {
        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: MirrorFrameStore.appGroup
        ) ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return container?.appendingPathComponent("custom-dashboard-bg.jpg")
    }

    private init() {
        let raw = defaults.string(forKey: Keys.theme) ?? DashboardTheme.classic.rawValue
        theme = DashboardTheme(rawValue: raw) ?? .classic
        backgroundOpacity = defaults.object(forKey: Keys.opacity) as? Double ?? 0.55
        backgroundBlur = defaults.object(forKey: Keys.blur) as? Double ?? 2
        if let url = backgroundURL, let data = try? Data(contentsOf: url) {
            backgroundImage = UIImage(data: data)
        }
    }

    var hasCustomBackground: Bool { backgroundImage != nil }

    func setBackground(_ image: UIImage) {
        guard let url = backgroundURL else { return }
        let scaled = image.scaled(maxDimension: 1600)
        guard let data = scaled.jpegData(compressionQuality: 0.82) else { return }
        try? data.write(to: url, options: .atomic)
        backgroundImage = scaled
    }

    func resetBackground() {
        if let url = backgroundURL {
            try? FileManager.default.removeItem(at: url)
        }
        backgroundImage = nil
    }

    func resetAll() {
        resetBackground()
        theme = .classic
        backgroundOpacity = 0.55
        backgroundBlur = 2
    }

    func cycle(by delta: Int) {
        let all = DashboardTheme.allCases
        guard let index = all.firstIndex(of: theme) else { return }
        let next = (index + delta + all.count) % all.count
        theme = all[next]
    }
}

private extension UIImage {
    func scaled(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// 指南针。仪表顶部的方向读数用。
final class HeadingReader: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var heading: Double = 0

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 3
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        heading = max(0, value)
    }

    func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }
}
