import SwiftUI
import CoreLocation
import TayoCore

/// 骑行数据：按时间段统计骑行次数、最高/平均速度、里程，并展示车机累计数据。
struct RideStatsView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    @State private var days = 7
    @State private var stats = PeriodStats()
    @State private var isLoadingStats = false
    @State private var statsError: String?

    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }

    struct PeriodStats: Equatable, Sendable {
        var sessions = 0
        var distanceKm = 0.0
        var maxSpeed = 0.0
        var movingMinutes = 0
        var averageSpeed = 0.0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Picker("时间段", selection: $days) {
                    Text("今日").tag(1)
                    Text("近 7 天").tag(7)
                    Text("近 30 天").tag(30)
                }
                .pickerStyle(.segmented)
                .onChange(of: days) { _, _ in Task { await loadStats() } }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("本段骑行", subtitle: isLoadingStats ? "统计中…" : "按轨迹计算")
                        HStack {
                            StatTile("骑行次数", value: "\(stats.sessions)", unit: "次", systemImage: "flag.checkered")
                            Divider().frame(height: 40)
                            StatTile("最高时速", value: stats.maxSpeed > 0 ? String(format: "%.0f", stats.maxSpeed) : "--", unit: "km/h", systemImage: "bolt.fill")
                            Divider().frame(height: 40)
                            StatTile("平均速度", value: stats.averageSpeed > 0 ? String(format: "%.0f", stats.averageSpeed) : "--", unit: "km/h", systemImage: "speedometer")
                        }
                        HStack {
                            StatTile("骑行里程", value: String(format: "%.1f", stats.distanceKm), unit: "km", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                            Divider().frame(height: 40)
                            StatTile("骑行时长", value: "\(stats.movingMinutes / 60)h\(stats.movingMinutes % 60)m", unit: "", systemImage: "clock")
                        }
                        if let statsError {
                            Text(statsError)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.danger)
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("累计")
                        HStack {
                            StatTile("总里程", value: number(telemetry.odometer, 0), unit: "km", systemImage: "gauge.with.dots.needle.bottom.50percent")
                            Divider().frame(height: 40)
                            StatTile("小计里程", value: number(telemetry.tripMileage, 1), unit: "km", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                        }
                        HStack {
                            StatTile("平均速度", value: number(telemetry.averageSpeed, 0), unit: "km/h", systemImage: "speedometer")
                            Divider().frame(height: 40)
                            StatTile("最高时速", value: number(telemetry.maxSpeed, 0), unit: "km/h", systemImage: "bolt.fill")
                            Divider().frame(height: 40)
                            StatTile("累计时长", value: rideTimeText, unit: "", systemImage: "clock.arrow.circlepath")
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
        .refreshable {
            await model.load(api: env.api, session: env.session)
            await loadStats()
        }
        .task {
            await model.load(api: env.api, session: env.session)
            await loadStats()
        }
    }

    /// `rideTimes` 是累计骑行分钟数（不是次数）。
    private var rideTimeText: String {
        guard let minutes = telemetry.rideTimes, minutes > 0 else { return "--" }
        return "\(minutes / 60)h\(minutes % 60)m"
    }

    private func loadStats() async {
        guard let vehicle = env.session.currentVehicle else { return }
        isLoadingStats = true
        statsError = nil
        defer { isLoadingStats = false }
        do {
            let tracks = try await env.api.loadTracks(pkeCode: vehicle.pkeCode, days: days)
            let points = tracks.flatMap(\.points)
            stats = await Task.detached(priority: .userInitiated) {
                Self.compute(points)
            }.value
        } catch {
            statsError = error.localizedDescription
        }
    }

    /// 按 10 分钟无点切分骑行段，统计次数/里程/速度。
    static func compute(_ points: [TrackPoint]) -> PeriodStats {
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        guard sorted.count > 1 else {
            return PeriodStats(sessions: sorted.isEmpty ? 0 : 1, maxSpeed: sorted.first?.speedKmh ?? 0)
        }
        var stats = PeriodStats()
        var previous = sorted[0]
        var distance = 0.0
        var movingSeconds = 0.0
        var maxSpeed = sorted[0].speedKmh ?? 0

        for point in sorted.dropFirst() {
            let gap = point.timestamp.timeIntervalSince(previous.timestamp)
            if gap > 600 {
                stats.sessions += 1
            } else {
                distance += APIService.haversine(
                    CLLocationCoordinate2D(latitude: previous.coordinate.latitude, longitude: previous.coordinate.longitude),
                    CLLocationCoordinate2D(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
                ) / 1000
                if gap > 0 { movingSeconds += gap }
            }
            maxSpeed = max(maxSpeed, point.speedKmh ?? 0)
            previous = point
        }
        stats.sessions += 1
        stats.distanceKm = distance
        stats.maxSpeed = maxSpeed
        stats.movingMinutes = Int(movingSeconds / 60)
        if movingSeconds > 0 {
            stats.averageSpeed = distance / (movingSeconds / 3600)
        }
        return stats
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
