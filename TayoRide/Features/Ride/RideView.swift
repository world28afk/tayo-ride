import SwiftUI
import TayoCore

struct RideView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    summary
                    NavigationLink { TrackHistoryView().environmentObject(env) } label: {
                        trackCard
                    }
                    .buttonStyle(.plain)

                    NavigationLink { FuelLogView().environmentObject(env) } label: {
                        fuelCard
                    }
                    .buttonStyle(.plain)

                    NavigationLink { NavigationScreen().environmentObject(env) } label: {
                        navigationCard
                    }
                    .buttonStyle(.plain)

                    NavigationLink { CustomDashboardView().environmentObject(env) } label: {
                        dashboardCard
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Color.clear)
            .navigationTitle("骑行")
            .navigationBarTitleDisplayMode(.large)
            .task { await model.load(api: env.api, session: env.session) }
        }
    }

    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }

    private var summary: some View {
        Card {
            VStack(spacing: Theme.Spacing.sm) {
                HStack {
                    StatTile("总里程", value: number(telemetry.odometer), unit: "km", systemImage: "gauge.with.dots.needle.bottom.50percent")
                    Divider().frame(height: 44)
                    StatTile("小计里程", value: number(telemetry.tripMileage), unit: "km", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    Divider().frame(height: 44)
                    StatTile("平均油耗", value: number(telemetry.averageFuel), unit: "L/100km", systemImage: "fuelpump")
                }
                HStack {
                    StatTile("骑行时长", value: rideTimeText, unit: "", systemImage: "clock")
                    Divider().frame(height: 44)
                    StatTile("最快速度", value: number(telemetry.maxSpeed), unit: "km/h", systemImage: "bolt.fill")
                }
            }
        }
    }

    private var rideTimeText: String {
        guard let minutes = telemetry.rideTimes, minutes > 0 else { return "--" }
        return "\(minutes / 60)h\(minutes % 60)m"
    }

    private var trackCard: some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "map.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Theme.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("历史轨迹")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("按次回放每一次骑行")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var fuelCard: some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "fuelpump.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Theme.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("加油记录")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("\(env.fuel.records.count) 条记录 · 平均 \(env.fuel.stats.averageConsumption.map { String(format: "%.2f", $0) } ?? "--") L/100km")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var navigationCard: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.Palette.textPrimary, Theme.Palette.textPrimary.opacity(0.78)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("投屏")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.Palette.background)
                    Text("CarPlay 投屏 + 手机投屏")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.background.opacity(0.7))
                }
                Spacer()
                Image(systemName: "car.side.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Theme.Palette.accent)
            }
            .padding(Theme.Spacing.lg)
        }
        .frame(height: 110)
    }

    private var dashboardCard: some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "speedometer")
                    .font(.system(size: 24))
                    .foregroundStyle(Theme.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("自定义仪表")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("表盘主题 · 相册背景 · 沉浸预览")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private func number(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.0f", value)
    }
}
