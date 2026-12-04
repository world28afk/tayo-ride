import Foundation
import UIKit

/// 导航指令类型。
public enum Maneuver: String, CaseIterable, Sendable {
    case depart
    case straight
    case turnLeft
    case turnRight
    case slightLeft
    case slightRight
    case uTurn
    case roundabout
    case arrive

    public var symbolName: String {
        switch self {
        case .depart, .straight: return "arrow.up"
        case .turnLeft: return "arrow.turn.up.left"
        case .turnRight: return "arrow.turn.up.right"
        case .slightLeft: return "arrow.up.left"
        case .slightRight: return "arrow.up.right"
        case .uTurn: return "arrow.uturn.down"
        case .roundabout: return "arrow.triangle.turn.up.right.circle"
        case .arrive: return "mappin.circle"
        }
    }

    public var text: String {
        switch self {
        case .depart: return "出发"
        case .straight: return "直行"
        case .turnLeft: return "左转"
        case .turnRight: return "右转"
        case .slightLeft: return "向左前方"
        case .slightRight: return "向右前方"
        case .uTurn: return "掉头"
        case .roundabout: return "环岛"
        case .arrive: return "到达终点"
        }
    }
}

/// 一帧导航信息。
public struct NavigationUpdate: Equatable, Sendable {
    public var maneuver: Maneuver
    public var distanceToManeuver: Double
    public var roadName: String
    public var remainingDistance: Double
    public var remainingMinutes: Int
    public var speedKmh: Double?
    public var isOffRoute: Bool

    public init(
        maneuver: Maneuver = .depart,
        distanceToManeuver: Double = 0,
        roadName: String = "",
        remainingDistance: Double = 0,
        remainingMinutes: Int = 0,
        speedKmh: Double? = nil,
        isOffRoute: Bool = false
    ) {
        self.maneuver = maneuver
        self.distanceToManeuver = distanceToManeuver
        self.roadName = roadName
        self.remainingDistance = remainingDistance
        self.remainingMinutes = remainingMinutes
        self.speedKmh = speedKmh
        self.isOffRoute = isOffRoute
    }
}

public struct ProjectionFrame {
    public let image: CGImage
    public let timestamp: Date

    public init(image: CGImage, timestamp: Date = Date()) {
        self.image = image
        self.timestamp = timestamp
    }
}

/// 把导航信息渲染成仪表投屏帧。
///
/// 关键点：不是截屏，而是自己绘制一张位图。这样即使手机锁屏、屏幕关闭，
/// 渲染管线依旧可以运行（原版用 ReplayKit 截屏，息屏后就没有画面了）。
public enum ProjectionRenderer {

    public static let defaultSize = CGSize(width: 480, height: 320)

    public static func render(
        _ update: NavigationUpdate,
        size: CGSize = defaultSize
    ) -> ProjectionFrame? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let image = renderer.image { context in
            let cg = context.cgContext
            drawBackground(cg, size: size, offRoute: update.isOffRoute)
            drawManeuver(update, cg: cg, size: size)
            drawDistance(update, cg: cg, size: size)
            drawFooter(update, cg: cg, size: size)
        }
        guard let cgImage = image.cgImage else { return nil }
        return ProjectionFrame(image: cgImage)
    }

    // MARK: - 绘制

    private static func drawBackground(_ cg: CGContext, size: CGSize, offRoute: Bool) {
        let colors: [CGColor] = offRoute
            ? [UIColor(red: 0.45, green: 0.12, blue: 0.10, alpha: 1).cgColor,
               UIColor(red: 0.12, green: 0.05, blue: 0.05, alpha: 1).cgColor]
            : [UIColor(red: 0.07, green: 0.09, blue: 0.12, alpha: 1).cgColor,
               UIColor(red: 0.02, green: 0.03, blue: 0.04, alpha: 1).cgColor]
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors as CFArray,
            locations: [0, 1]
        ) else { return }
        cg.drawLinearGradient(
            gradient,
            start: .zero,
            end: CGPoint(x: 0, y: size.height),
            options: []
        )
    }

    private static func drawManeuver(_ update: NavigationUpdate, cg: CGContext, size: CGSize) {
        let symbolSize: CGFloat = 150
        let config = UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .bold)
        guard let symbol = UIImage(systemName: update.maneuver.symbolName, withConfiguration: config)?
            .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }

        let rect = CGRect(
            x: 32,
            y: (size.height - symbolSize) / 2 - 24,
            width: symbolSize,
            height: symbolSize
        )
        cg.saveGState()
        symbol.draw(in: rect)
        cg.restoreGState()
    }

    private static func drawDistance(_ update: NavigationUpdate, cg: CGContext, size: CGSize) {
        let text = distanceText(update.distanceToManeuver)
        let font = UIFont.systemFont(ofSize: 86, weight: .heavy)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.white
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let bounding = string.boundingRect(
            with: CGSize(width: size.width, height: 200),
            options: [.usesLineFragmentOrigin],
            context: nil
        )
        string.draw(at: CGPoint(x: 210, y: 54))

        let subtitle = update.maneuver.text + (update.roadName.isEmpty ? "" : " · \(update.roadName)")
        let subtitleAttributed = NSAttributedString(
            string: subtitle,
            attributes: [
                .font: UIFont.systemFont(ofSize: 26, weight: .medium),
                .foregroundColor: UIColor(white: 0.78, alpha: 1)
            ]
        )
        subtitleAttributed.draw(
            with: CGRect(x: 214, y: 54 + bounding.height + 4, width: size.width - 240, height: 60),
            options: [.usesLineFragmentOrigin],
            context: nil
        )
    }

    private static func drawFooter(_ update: NavigationUpdate, cg: CGContext, size: CGSize) {
        let barRect = CGRect(x: 0, y: size.height - 66, width: size.width, height: 66)
        cg.setFillColor(UIColor(white: 1, alpha: 0.06).cgColor)
        cg.fill(barRect)

        let remaining = String(
            format: "剩余 %.1f km · 约 %d 分钟",
            update.remainingDistance / 1000,
            update.remainingMinutes
        )
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .semibold),
            .foregroundColor: UIColor(white: 0.92, alpha: 1)
        ]
        NSAttributedString(string: remaining, attributes: attributes)
            .draw(at: CGPoint(x: 24, y: size.height - 48))

        if let speed = update.speedKmh {
            let speedText = String(format: "%d", Int(speed.rounded()))
            let speedAttributed = NSAttributedString(
                string: speedText,
                attributes: [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 40, weight: .bold),
                    .foregroundColor: UIColor(red: 0.89, green: 0.23, blue: 0.18, alpha: 1)
                ]
            )
            let width = speedAttributed.size().width
            speedAttributed.draw(at: CGPoint(x: size.width - width - 32, y: size.height - 54))
        }
    }

    private static func distanceText(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f", meters / 1000)
        }
        if meters >= 100 {
            return String(format: "%.0f", meters)
        }
        return String(format: "%.0f", max(0, (meters / 10).rounded() * 10))
    }
}
