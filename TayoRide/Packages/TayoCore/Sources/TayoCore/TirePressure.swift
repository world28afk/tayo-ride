import Foundation

/// 胎压单位换算。
///
/// 云端 `pressureFront` / `pressureRear` 的原始值 1 单位 = 0.5 kPa：
/// 官方 App 与 ShiRide 都先 ×2 还原成 kPa 再显示。
///
/// 实测对得上云端给的额定区间：
/// 原始 100 / 114 → 200 / 228 kPa，落在
/// `ratedFrontRangeLow...ratedFrontRangeHeight`（155~230）与
/// `ratedRearRangeLow...ratedRearRangeHeight`（190~290）之内。
///
/// `ratedFrontPressure` / `ratedRearPressure`（195 / 230）本身就是 kPa，直接 ÷100 得 bar。
public enum TirePressure {
    /// 1 kPa 对应的云端原始单位数。
    public static let rawPerKPa: Double = 0.5

    /// 云端原始值 → kPa。
    public static func kPa(fromRaw raw: Double?) -> Double? {
        guard let raw else { return nil }
        return raw / rawPerKPa
    }

    /// 云端原始值 → bar。
    public static func bar(fromRaw raw: Double?) -> Double? {
        kPa(fromRaw: raw).map { $0 / 100 }
    }

    /// kPa → bar。
    public static func bar(fromKPa kPa: Double?) -> Double? {
        guard let kPa else { return nil }
        return kPa / 100
    }

    /// 云端原始值 → 展示文本（bar，保留 1 位小数）；无值返回 `--`。
    public static func text(fromRaw raw: Double?) -> String {
        guard let bar = bar(fromRaw: raw) else { return "--" }
        return String(format: "%.1f", bar)
    }
}
