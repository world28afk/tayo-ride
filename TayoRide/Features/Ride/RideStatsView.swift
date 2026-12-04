import SwiftUI
import TayoCore

/// 骑行数据：里程、速度、油耗统计。
struct RideStatsView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("里程")
                        HStack {
                            StatTile("总里程", value: number(telemetry.odometer, 0), unit: "km", systemImage: "gauge.with.dots.needle.bottom.50percent")
                            Divider().frame(height: 40)
                            StatTile("小计里程", value: number(telemetry.tripMileage, 1), unit: "km", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("速度")
                        HStack {
                            StatTile("平均速度", value: number(telemetry.averageSpeed, 0), unit: "km/h", systemImage: "speedometer")
                            Divider().frame(height: 40)
                            StatTile("最高速度", value: number(telemetry.maxSpeed, 0), unit: "km/h", systemImage: "bolt.fill")
                            Divider().frame(height: 40)
                            StatTile("骑行次数", value: "\(telemetry.rideTimes ?? 0)", unit: "次", systemImage: "flag.checkered")
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("油耗")
                        HStack {
                            StatTile("车机平均油耗", value: number(telemetry.averageFuel, 1), unit: "L/100km", systemImage: "fuelpump")
                            Divider().frame(height: 40)
                            StatTile("手动记录油耗", value: env.fuel.stats.averageConsumption.map { String(format: "%.2f", $0) } ?? "--", unit: "L/100km", systemImage: "square.and.pencil")
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("电气")
                        HStack {
                            StatTile("电压", value: telemetry.voltage.map { String(format: "%.1f", $0) } ?? "--", unit: "V", systemImage: "battery.75")
                            Divider().frame(height: 40)
                            StatTile("卫星", value: "\(telemetry.satelliteCount ?? 0)", unit: "颗", systemImage: "location.north")
                            Divider().frame(height: 40)
                            StatTile("信号", value: "\(telemetry.gsmSignal ?? 0)", unit: "格", systemImage: "cellularbars")
                        }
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

    private var remaining: Double? {
        guard let due = telemetry.maintenanceMileage, let odo = telemetry.odometer else { return nil }
        return due - odo
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        SectionHeader("下次保养")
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
                            Text(remaining <= 0 ? "已超过建议保养里程，请尽快到店保养。" : "距离建议保养还有 \(String(format: "%.0f", remaining)) km")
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
                        InfoRow("建议保养里程", value: telemetry.maintenanceMileage.map { String(format: "%.0f km", $0) } ?? "--")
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
