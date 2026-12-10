import SwiftUI
import WidgetKit
import TayoCore

/// 小组件与 Apple Watch 预览。
///
/// iOS 小组件已经落到真实的 `TayoWidgets` WidgetKit 扩展；
/// 下面的卡片用于预览样式，数据来自 App Group 的 `WidgetSharedStore`。
struct WidgetGalleryView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }
    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                hero
                widgetTipCard

                section("iOS 小组件", subtitle: "主屏幕 / 锁屏")

                HStack(alignment: .top, spacing: Theme.Spacing.md) {
                    smallWidget
                    circularWidget
                }
                .frame(maxWidth: .infinity)

                inlineWidget

                mediumWidget
                largeWidget

                section("Apple Watch", subtitle: "抬手查看当前车况")
                watchPreview
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("小组件与手表")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(api: env.api, session: env.session) }
    }

    private var hero: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "rectangle.3.group.fill")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.Palette.accent)
                .frame(width: 64, height: 64)
                .background(Theme.Palette.accent.opacity(0.10), in: Circle())
            Text(vehicle?.displayName ?? "我的摩托车")
                .font(Theme.Font.headline)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text("把车况放到桌面和手腕上")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.sm)
    }

    private var widgetTipCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("添加小组件", subtitle: "真实 WidgetKit")
                Text("长按桌面空白处 → 左上角「+」→ 搜索「仕途」→ 选择小号 / 中号 / 大号。锁屏小组件在编辑锁屏时添加。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                PrimaryButton("刷新小组件数据", systemImage: "arrow.clockwise") {
                    WidgetCenter.shared.reloadAllTimelines()
                    env.toast = "已请求刷新小组件"
                }
            }
        }
    }

    private func section(_ title: String, subtitle: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(Theme.Font.headline)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(subtitle)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var lockText: String {
        guard let locked = telemetry.isLocked else { return "状态未知" }
        return locked ? "已上锁" : "已解锁"
    }

    private var smallWidget: some View {
        VStack(spacing: Theme.Spacing.xs) {
            widgetCard {
                VStack(alignment: .leading, spacing: 4) {
                    Text("仕途")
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
                .frame(width: 132, height: 132, alignment: .leading)
            }
            Text("小号")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var circularWidget: some View {
        VStack(spacing: Theme.Spacing.xs) {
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
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("%")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                .frame(width: 132, height: 132)
            }
            Text("圆形")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var inlineWidget: some View {
        VStack(spacing: Theme.Spacing.xs) {
            widgetCard {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("剩余续航")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Text("\(number(telemetry.rangeKm)) km")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Palette.textPrimary)
                    }
                    Spacer()
                    Text(lockText)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.accent)
                }
                .frame(maxWidth: .infinity)
            }
            Text("行内 / 锁屏")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var mediumWidget: some View {
        VStack(spacing: Theme.Spacing.xs) {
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
                    Text("中号：车况一屏看完")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("中号")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var largeWidget: some View {
        VStack(spacing: Theme.Spacing.xs) {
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
                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        spacing: Theme.Spacing.sm
                    ) {
                        metric("总里程", number(telemetry.odometer), "km")
                        metric("小计里程", number(telemetry.tripMileage), "km")
                        metric("前胎压", TirePressure.text(fromRaw: telemetry.pressureFront), "bar")
                        metric("后胎压", TirePressure.text(fromRaw: telemetry.pressureRear), "bar")
                    }
                }
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("大号")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var watchPreview: some View {
        VStack(spacing: Theme.Spacing.sm) {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.Palette.surface, Theme.Palette.surfaceSecondary],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 190, height: 230)
                .overlay {
                    VStack(spacing: 8) {
                        Text(lockText)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("\(number(telemetry.rangeKm)) km")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Palette.accent)
                        Text("剩余续航")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Button {
                            env.toast = "手表控制请在 Watch App 内操作"
                        } label: {
                            Label("解锁", systemImage: "lock.open.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Theme.Palette.accent, in: Capsule())
                                .foregroundStyle(Theme.Palette.onAccent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .strokeBorder(Theme.Palette.separator.opacity(0.5), lineWidth: 1)
                )
            Text("手表与 iPhone 同步当前车况")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private func widgetCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(Theme.Spacing.sm)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .strokeBorder(Theme.Palette.separator.opacity(0.5), lineWidth: 0.5)
            )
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
        .frame(maxWidth: .infinity, alignment: .leading)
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
