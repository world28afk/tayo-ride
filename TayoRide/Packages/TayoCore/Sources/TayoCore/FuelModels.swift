import Foundation

/// 一条手动加油记录。
///
/// 需求 1：每次加油手动记录「当前小计里程、加油量」，两条以上记录后计算平均油耗。
public struct FuelRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    /// 加油时间
    public var date: Date
    /// 加油时仪表上的小计里程（km）
    public var tripOdometerKm: Double
    /// 本次加油量（L）
    public var liters: Double
    /// 单价（元/L），可选
    public var pricePerLiter: Double?
    /// 是否加满（只有加满才能用「跳枪法」算准油耗）
    public var isFullTank: Bool
    /// 备注
    public var note: String
    /// 油品标号（92# / 95# / 98#），老记录可能没有
    public var fuelGrade: String?
    /// 直接录入的加油金额（元）；有它时优先于「单价 × 升数」
    public var costOverride: Double?

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        tripOdometerKm: Double,
        liters: Double,
        pricePerLiter: Double? = nil,
        isFullTank: Bool = true,
        note: String = "",
        fuelGrade: String? = nil,
        costOverride: Double? = nil
    ) {
        self.id = id
        self.date = date
        self.tripOdometerKm = tripOdometerKm
        self.liters = liters
        self.pricePerLiter = pricePerLiter
        self.isFullTank = isFullTank
        self.note = note
        self.fuelGrade = fuelGrade
        self.costOverride = costOverride
    }

    public var totalCost: Double? {
        costOverride ?? pricePerLiter.map { $0 * liters }
    }
}

/// 油耗统计结果。
public struct FuelStats: Equatable, Sendable {
    public let recordCount: Int
    /// 统计区间总里程（km）
    public let totalDistanceKm: Double
    /// 统计区间总加油量（L）
    public let totalLiters: Double
    /// 统计区间累计油费（元）
    public let totalCost: Double
    /// 平均油耗（L/100km）
    public let averageConsumption: Double?
    /// 最近一段油耗（L/100km）
    public let lastSegmentConsumption: Double?
    /// 每公里成本（元/km）
    public let costPerKm: Double?
    /// 是否已有足够数据
    public var hasEnoughData: Bool { averageConsumption != nil }

    public static let empty = FuelStats(
        recordCount: 0,
        totalDistanceKm: 0,
        totalLiters: 0,
        totalCost: 0,
        averageConsumption: nil,
        lastSegmentConsumption: nil,
        costPerKm: nil
    )
}

/// 油耗计算。
///
/// 采用「跳枪法」：相邻两次「加满」之间的里程差与加油量之差即为该段真实消耗。
/// 记录不足 2 条时返回 `averageConsumption == nil`，界面显示「需至少 2 次记录」。
public enum FuelCalculator {

    public static func stats(for records: [FuelRecord]) -> FuelStats {
        let sorted = records.sorted { $0.date < $1.date }
        guard sorted.count >= 2 else {
            return FuelStats(
                recordCount: sorted.count,
                totalDistanceKm: 0,
                totalLiters: sorted.reduce(0) { $0 + $1.liters },
                totalCost: sorted.reduce(0) { $0 + ($1.totalCost ?? 0) },
                averageConsumption: nil,
                lastSegmentConsumption: nil,
                costPerKm: nil
            )
        }

        let fullTanks = sorted.filter(\.isFullTank)
        var segments: [(distance: Double, liters: Double, cost: Double)] = []

        if fullTanks.count >= 2 {
            for index in 1..<fullTanks.count {
                let previous = fullTanks[index - 1]
                let current = fullTanks[index]
                let distance = current.tripOdometerKm - previous.tripOdometerKm
                guard distance > 0 else { continue }
                // 本段耗油 = 本次加满量（补满上一段消耗）
                let liters = current.liters
                let cost = current.totalCost ?? 0
                segments.append((distance, liters, cost))
            }
        }

        // 没有足够的「加满」记录时，退化为「相邻两次记录」估算，并标记为参考值。
        if segments.isEmpty {
            for index in 1..<sorted.count {
                let previous = sorted[index - 1]
                let current = sorted[index]
                let distance = current.tripOdometerKm - previous.tripOdometerKm
                guard distance > 0 else { continue }
                segments.append((distance, current.liters, current.totalCost ?? 0))
            }
        }

        guard !segments.isEmpty else {
            return FuelStats(
                recordCount: sorted.count,
                totalDistanceKm: 0,
                totalLiters: sorted.reduce(0) { $0 + $1.liters },
                totalCost: sorted.reduce(0) { $0 + ($1.totalCost ?? 0) },
                averageConsumption: nil,
                lastSegmentConsumption: nil,
                costPerKm: nil
            )
        }

        let totalDistance = segments.reduce(0) { $0 + $1.distance }
        let totalLiters = segments.reduce(0) { $0 + $1.liters }
        let totalCost = segments.reduce(0) { $0 + $1.cost }

        let average = totalDistance > 0 ? totalLiters / totalDistance * 100 : nil
        let last = segments.last.flatMap { $0.distance > 0 ? $0.liters / $0.distance * 100 : nil }
        let perKm = totalDistance > 0 && totalCost > 0 ? totalCost / totalDistance : nil

        return FuelStats(
            recordCount: sorted.count,
            totalDistanceKm: totalDistance,
            totalLiters: totalLiters,
            totalCost: sorted.reduce(0) { $0 + ($1.totalCost ?? 0) },
            averageConsumption: average,
            lastSegmentConsumption: last,
            costPerKm: perKm
        )
    }

    /// 单条记录的百公里油耗（相对上一条记录的总里程差）。
    public static func consumption(for record: FuelRecord, previous: FuelRecord?) -> Double? {
        guard let previous else { return nil }
        let distance = record.tripOdometerKm - previous.tripOdometerKm
        guard distance > 0 else { return nil }
        return record.liters / distance * 100
    }

    /// 根据里程表读数推算「小计里程」，用于加油时快速填写。
    public static func suggestedTripOdometer(
        records: [FuelRecord],
        currentOdometerKm: Double
    ) -> Double? {
        guard let last = records.max(by: { $0.date < $1.date }) else { return nil }
        let delta = currentOdometerKm - last.tripOdometerKm
        return delta > 0 ? delta : nil
    }
}
