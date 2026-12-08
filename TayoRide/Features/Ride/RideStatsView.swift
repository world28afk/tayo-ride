import SwiftUI
import TayoCore

/// 骑行数据：只展示官方接口返回的字段，不在本地自行计算。
///
/// 数据来源：
/// - `getHomeData`：`oDOMileages` / `tripMileage` / `speedAverage` /
///   `tripMaxSpeed` / `rideTimes` / `oilAuse` / `voltage` /
///   `satelliteNum` / `gSMRSSI` / `maintenanceMileage`
/// - `getDataService`：补齐首页缺失的最高时速、累计时长等
///
/// 首页展示的同一组字段就是官方口径，这里保持一致，不再用轨迹点推算。
struct RideStatsView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                if model.isLoading && telemetry == VehicleTelemetry() {
                    ProgressView().padding(.top, 40)
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("里程", subtitle: "官方车机数据")
                        HStack {
                            StatTile("总里程", value: number(telemetry.odometer, 1), unit: "km", systemImage: "gauge.with.dots.needle.bottom.50percent")
                            Divider().frame(height: 40)
                            StatTile("小计里程", value: number(telemetry.tripMileage, 1), unit: "km", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        }
                        HStack {
                            StatTile("平均速度", value: number(telemetry.averageSpeed, 0), unit: "km/h", systemImage: "speedometer")
                            Divider().frame(height: 40)
                            StatTile("最高时速", value: number(telemetry.maxSpeed, 0), unit: "km/h", systemImage: "bolt.fill")
                        }
                        HStack {
                            StatTile("累计时长", value: rideTimeText, unit: "", systemImage: "clock.arrow.circlepath")
                            Divider().frame(height: 40)
                            StatTile("车机平均油耗", value: number(telemetry.averageFuel, 1), unit: "L/100km", systemImage: "fuelpump")
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("车况")
                        HStack {
                            StatTile("电压", value: telemetry.voltage.map { String(format: "%.1f", $0) } ?? "--", unit: "V", systemImage: "battery.75")
                            Divider().frame(height: 40)
                            StatTile("卫星", value: telemetry.satelliteCount.map(String.init) ?? "--", unit: "颗", systemImage: "location.north")
                            Divider().frame(height: 40)
                            StatTile("信号", value: telemetry.gsmSignal.map(String.init) ?? "--", unit: "格", systemImage: "cellularbars")
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("保养")
                        HStack {
                            StatTile("剩余保养里程", value: number(telemetry.maintenanceMileage, 0), unit: "km", systemImage: "wrench.and.screwdriver")
                            Divider().frame(height: 40)
                            StatTile("下次保养里程", value: nextMaintenance, unit: "km", systemImage: "gauge.open.with.lines.needle.33percent")
                        }
                    }
                }

                if let error = model.lastError {
                    Card {
                        Text(error)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }

                if let update = telemetry.updateTime {
                    Text("数据更新于 \(update.formatted(date: .abbreviated, time: .shortened))")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("骑行数据")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load(api: env.api, session: env.session) }
        .task { await model.load(api: env.api, session: env.session) }
    }

    /// `rideTimes` 是车机累计骑行分钟数。
    private var rideTimeText: String {
        guard let minutes = telemetry.rideTimes, minutes > 0 else { return "--" }
        return "\(minutes / 60)h\(minutes % 60)m"
    }

    /// 下次保养里程 = 当前总里程 + 剩余保养里程（两个值都来自官方）。
    private var nextMaintenance: String {
        guard let remaining = telemetry.maintenanceMileage, let odometer = telemetry.odometer else {
            return "--"
        }
        return String(format: "%.0f", odometer + remaining)
    }

    private func number(_ value: Double?, _ digits: Int) -> String {
        guard let value else { return "--" }
        return String(format: "%.\(digits)f", value)
    }
}

/// 保养提醒：按云端保养里程计算剩余。
struct MaintenanceView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }

    private var remaining: Double? { telemetry.maintenanceMileage }

    private var nextServiceOdometer: Double? {
        guard let remaining, let odo = telemetry.odometer else { return nil }
        return odo + remaining
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        SectionHeader("剩余保养里程")
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(remaining.map { String(format: "%.0f", max(0, $0)) } ?? "--")
                                .font(Theme.Font.hero)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Text("km")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        if let remaining {
                            ProgressView(value: remaining <= 0 ? 1 : max(0, min(1, 1 - remaining / 1000)))
                                .tint(remaining <= 0 ? Theme.Palette.danger : Theme.Palette.accent)
                            Text(remaining <= 0
                                 ? "已超过保养里程，请尽快到店保养。"
                                 : "下次保养里程约 \(String(format: "%.0f", nextServiceOdometer ?? 0)) km（当前 \(String(format: "%.0f", telemetry.odometer ?? 0)) km + 剩余 \(String(format: "%.0f", remaining)) km）")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        } else {
                            Text("车机尚未上报保养里程。")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }

                Card {
                    VStack(spacing: 0) {
                        InfoRow("当前总里程", value: telemetry.odometer.map { String(format: "%.0f km", $0) } ?? "--")
                        Divider().background(Theme.Palette.separator)
                        InfoRow("剩余保养里程", value: remaining.map { String(format: "%.0f km", $0) } ?? "--")
                        Divider().background(Theme.Palette.separator)
                        InfoRow("下次保养里程", value: nextServiceOdometer.map { String(format: "%.0f km", $0) } ?? "--")
                        Divider().background(Theme.Palette.separator)
                        InfoRow("小计里程", value: telemetry.tripMileage.map { String(format: "%.1f km", $0) } ?? "--")
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("保养提醒")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load(api: env.api, session: env.session) }
        .task { await model.load(api: env.api, session: env.session) }
    }
}
