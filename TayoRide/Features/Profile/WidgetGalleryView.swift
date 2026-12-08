import SwiftUI
import TayoCore

/// 小组件与 Apple Watch 预览（对齐原版「iOS 小组件预览 / Watch App 预览」）。
///
/// 这里先做应用内预览：真实 WidgetKit / watchOS target 需要 App Group 与
/// 独立签名能力，免费证书下容易装不上，所以先保证界面与数据口径一致。
struct WidgetGalleryView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }
    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                SectionHeader("iOS 小组件", subtitle: "主屏幕 / 锁定屏幕")
                smallWidget
                HStack(spacing: Theme.Spacing.sm) {
                    circularWidget
                    inlineWidget
                }
                mediumWidget
                largeWidget

                SectionHeader("Apple Watch", subtitle: "手表同步当前车辆，可直接解锁")
                watchPreview
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("小组件与手表")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(api: env.api, session: env.session) }
    }

    private var lockText: String {
        guard let locked = telemetry.isLocked else { return "状态未知" }
        return locked ? "已锁车" : "已解锁"
    }

    private var smallWidget: some View {
        HStack(spacing: Theme.Spacing.md) {
            widgetCard {
                VStack(alignment: .leading, spacing: 4) {
                    Text("小号")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Spacer()
                    Image(systemName: "motorcycle")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.Palette.accent)
                    Text(lockText)
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("续航 \(number(telemetry.rangeKm)) km")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .frame(width: 120, height: 120, alignment: .leading)
            }
            Text("小号小组件，打开控车预览。")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var circularWidget: some View {
        widgetCard {
            ZStack {
                Circle()
                    .stroke(Theme.Palette.separator, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(1, max(0, (telemetry.fuelPercent ?? 0) / 100)))
                    .stroke(Theme.Palette.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(number(telemetry.fuelPercent))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("%")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            .frame(width: 92, height: 92)
        }
    }

    private var inlineWidget: some View {
        widgetCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("行内")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer()
                Text("\(number(telemetry.rangeKm)) km")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text("剩余续航")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(width: 92, height: 92, alignment: .leading)
        }
    }

    private var mediumWidget: some View {
        widgetCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text(vehicle?.displayName ?? "我的摩托车")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Spacer()
                    Text(lockText)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.accent)
                }
                HStack(spacing: Theme.Spacing.lg) {
                    metric("续航", "\(number(telemetry.rangeKm))", "km")
                    metric("油量", "\(number(telemetry.fuelPercent))", "%")
                    metric("电压", voltageText, "V")
                }
                Text("展示上次同步的车况。点按小组件可打开控车预览。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        }
    }

    private var largeWidget: some View {
        widgetCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text(vehicle?.displayName ?? "我的摩托车")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Spacer()
                    Text("大号")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.sm) {
                    metric("总里程", number(telemetry.odometer), "km")
                    metric("小计里程", number(telemetry.tripMileage), "km")
                    metric("前胎压", number(telemetry.pressureFront), "kPa")
                    metric("后胎压", number(telemetry.pressureRear), "kPa")
                }
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        }
    }

    private var watchPreview: some View {
        HStack(spacing: Theme.Spacing.lg) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Theme.Palette.surface)
                .frame(width: 170, height: 200)
                .overlay {
                    VStack(spacing: 6) {
                        Text(lockText)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("\(number(telemetry.rangeKm)) km")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Palette.accent)
                        Text("剩余续航")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Button {
                            env.toast = "手表解锁需在 Watch App 内操作"
                        } label: {
                            Label("解锁", systemImage: "lock.open.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Theme.Palette.accent, in: Capsule())
                                .foregroundStyle(Theme.Palette.onAccent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            Text("手表与 iPhone 同步当前车辆；断连时可查看上次同步的车况。")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private func widgetCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(Theme.Spacing.sm)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }

    private func metric(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text(unit)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var voltageText: String {
        guard let v = telemetry.voltage else { return "--" }
        return String(format: "%.1f", v)
    }

    private func number(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.0f", value)
    }
}
