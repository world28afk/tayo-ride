import SwiftUI
import UIKit
import PhotosUI
import CoreLocation
import TayoCore

/// 自定义仪表。
///
/// 逆向 ShiRide 1.3.30 后补齐的能力：
/// - 多套表盘主题（骑仕经典 / 运动 / 潮流 / 极简）；
/// - 相册自定义背景，实时预览，可调透明度与模糊；
/// - 左右滑动切换表盘；
/// - 沉浸预览 + 一键套用到手机投屏。
struct CustomDashboardView: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject private var style = DashboardStyleStore.shared
    @StateObject private var heading = HeadingReader()

    @State private var pickedItem: PhotosPickerItem?
    @State private var isImporting = false
    @State private var importError: String?
    @State private var showImmersive = false
    @State private var immersiveChrome = true

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                previewCard
                themeCard
                backgroundCard
                actionCard
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("自定义仪表")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickedItem) { item in
            guard let item else { return }
            Task { await importBackground(item) }
        }
        .fullScreenCover(isPresented: $showImmersive) {
            immersivePreview
        }
    }

    // MARK: - 预览

    private var previewCard: some View {
        VStack(spacing: Theme.Spacing.sm) {
            DashboardCanvas(
                theme: style.theme,
                metrics: metrics,
                backgroundImage: style.backgroundImage,
                backgroundOpacity: style.backgroundOpacity,
                backgroundBlur: style.backgroundBlur
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        style.cycle(by: value.translation.width < 0 ? 1 : -1)
                    }
            )

            HStack {
                Text("左右滑动切换表盘")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer()
                StatusPill(
                    env.ble.state.isConnected ? "实时数据" : "演示数据",
                    color: env.ble.state.isConnected ? Theme.Palette.success : Theme.Palette.textSecondary
                )
            }
        }
        .padding(.top, Theme.Spacing.sm)
    }

    // MARK: - 主题

    private var themeCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("表盘主题", subtitle: style.theme.title)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(DashboardTheme.allCases) { theme in
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) { style.theme = theme }
                            } label: {
                                themeSwatch(theme)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
                Text(style.theme.subtitle)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private func themeSwatch(_ theme: DashboardTheme) -> some View {
        let selected = style.theme == theme
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: theme.backgroundColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .trim(from: 0, to: 0.72)
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(12)
                Text("88")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: 92, height: 58)
            Text(theme.title)
                .font(Theme.Font.caption)
                .foregroundStyle(selected ? Theme.Palette.accent : Theme.Palette.textPrimary)
                .lineLimit(1)
        }
        .padding(6)
        .background(
            selected ? Theme.Palette.accent.opacity(0.12) : Theme.Palette.surfaceSecondary,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(selected ? Theme.Palette.accent.opacity(0.5) : .clear, lineWidth: 1)
        )
    }

    // MARK: - 自定义背景

    private var backgroundCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("自定义背景", subtitle: style.hasCustomBackground ? "已应用相册图片" : "默认纯色渐变")
                Text("从相册选一张图，整套仪表实时生效。背景会被压暗以保证数字可读，也可以手动调整透明度和模糊。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)

                HStack(spacing: Theme.Spacing.sm) {
                    PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                        Label(style.hasCustomBackground ? "更换背景" : "从相册选择", systemImage: "photo.on.rectangle")
                            .font(Theme.Font.caption)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.Palette.accent)

                    if style.hasCustomBackground {
                        Button {
                            style.resetBackground()
                        } label: {
                            Label("恢复默认背景", systemImage: "arrow.uturn.backward")
                                .font(Theme.Font.caption)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if style.hasCustomBackground {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("背景透明度")
                            Spacer()
                            Text("\(Int(style.backgroundOpacity * 100))%")
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .font(Theme.Font.caption)
                        Slider(value: $style.backgroundOpacity, in: 0...1)
                            .tint(Theme.Palette.accent)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("背景模糊")
                            Spacer()
                            Text("\(Int(style.backgroundBlur))")
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .font(Theme.Font.caption)
                        Slider(value: $style.backgroundBlur, in: 0...20, step: 1)
                            .tint(Theme.Palette.accent)
                    }
                }

                if isImporting {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在处理图片…")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                if let importError {
                    Text(importError)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                }
            }
        }
    }

    // MARK: - 操作

    private var actionCard: some View {
        Card {
            VStack(spacing: Theme.Spacing.sm) {
                PrimaryButton("沉浸预览", systemImage: "arrow.up.left.and.arrow.down.right") {
                    immersiveChrome = true
                    showImmersive = true
                }
                SecondaryButton("应用到手机投屏", systemImage: "rectangle.on.rectangle.angled") {
                    env.toast = "已套用当前仪表样式，打开「手机投屏」即可随屏幕同步到仪表"
                }
                NavigationLink {
                    NavigationScreen(mode: .mirror)
                        .environmentObject(env)
                } label: {
                    Label("打开手机投屏", systemImage: "arrow.up.forward.app")
                        .font(Theme.Font.caption)
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    withAnimation(.easeInOut(duration: 0.2)) { style.resetAll() }
                } label: {
                    Label("恢复默认样式", systemImage: "arrow.counterclockwise")
                        .font(Theme.Font.caption)
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 沉浸预览

    private var immersivePreview: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            DashboardCanvas(
                theme: style.theme,
                metrics: metrics,
                backgroundImage: style.backgroundImage,
                backgroundOpacity: style.backgroundOpacity,
                backgroundBlur: style.backgroundBlur,
                showsChrome: immersiveChrome
            )
            .padding(.horizontal, 8)
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { immersiveChrome.toggle() }
            }

            Button {
                showImmersive = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(.black.opacity(0.45), in: Circle())
            }
            .padding(16)

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("先在「手机投屏」扫码连仪表，再点这里开始录屏")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.trailing)
                        Button {
                            env.mirror.start()
                        } label: {
                            Label("开始投屏", systemImage: "record.circle")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.black.opacity(0.55), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        if !env.mirror.supportsSystemPicker {
                            BroadcastPickerButton(extensionID: "com.world28.zontesapp.broadcast")
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(14)
                }
            }
        }
        .statusBarHidden(true)
    }

    // MARK: - 数据

    private var metrics: DashboardMetrics {
        let snapshot = env.ble.telemetry
        let speed = snapshot?.speedKmh ?? snapshot?.value("speedKmh") ?? 0
        let battery = snapshot?.batteryPercent ?? snapshot?.value("batteryPercent") ?? 0
        let range = snapshot?.rangeKm ?? snapshot?.value("range") ?? 0
        let odometer = snapshot?.odometerKm ?? snapshot?.value("odometer") ?? 0
        let trip = snapshot?.value("trip") ?? snapshot?.value("tripMileage") ?? 0
        return DashboardMetrics(
            speedKmh: max(0, speed),
            batteryPercent: min(100, max(0, battery)),
            rangeKm: max(0, range),
            odometerKm: max(0, odometer),
            tripKm: max(0, trip),
            heading: heading.heading,
            isConnected: env.ble.state.isConnected
        )
    }

    @MainActor
    private func importBackground(_ item: PhotosPickerItem) async {
        isImporting = true
        importError = nil
        defer {
            isImporting = false
            pickedItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                importError = "无法读取这张图片，请换一张试试"
                return
            }
            style.setBackground(image)
        } catch {
            importError = error.localizedDescription
        }
    }
}

// MARK: - 仪表画面

struct DashboardMetrics: Equatable {
    var speedKmh: Double
    var batteryPercent: Double
    var rangeKm: Double
    var odometerKm: Double
    var tripKm: Double
    var heading: Double
    var isConnected: Bool
}

struct DashboardCanvas: View {
    let theme: DashboardTheme
    let metrics: DashboardMetrics
    let backgroundImage: UIImage?
    let backgroundOpacity: Double
    let backgroundBlur: Double
    var showsChrome: Bool = true

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                background

                VStack(spacing: 0) {
                    if showsChrome { topBar(size: size) }
                    Spacer(minLength: 0)
                    if theme == .classic || theme == .sport {
                        ringLayout(size: size)
                    } else {
                        flatLayout(size: size)
                    }
                    Spacer(minLength: 0)
                    if showsChrome { bottomBar(size: size) }
                }
                .padding(size.width * 0.045)
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .background(Color.black)
    }

    private var background: some View {
        ZStack {
            LinearGradient(
                colors: theme.backgroundColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let backgroundImage {
                Image(uiImage: backgroundImage)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: CGFloat(backgroundBlur))
                    .opacity(backgroundOpacity)
                    .clipped()
                LinearGradient(
                    colors: [.black.opacity(0.15), .black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    private func topBar(size: CGSize) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("SHITU")
                    .font(.system(size: size.width * 0.030, weight: .black, design: .rounded))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.92))
                Text(theme.title)
                    .font(.system(size: size.width * 0.020, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.accent.opacity(0.95))
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: size.width * 0.030, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
            }
            compass(size: size)
        }
    }

    private func compass(size: CGSize) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "location.north.fill")
                .font(.system(size: size.width * 0.020, weight: .bold))
                .foregroundStyle(theme.accent)
                .rotationEffect(.degrees(metrics.heading))
            Text("\(Int(metrics.heading.rounded()))°")
                .font(.system(size: size.width * 0.020, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.white.opacity(0.08), in: Capsule())
    }

    private func ringLayout(size: CGSize) -> some View {
        HStack(spacing: size.width * 0.035) {
            sideColumn(size: size, leading: true)

            ZStack {
                Circle()
                    .stroke(.white.opacity(0.10), lineWidth: size.width * 0.016)
                Circle()
                    .trim(from: 0, to: CGFloat(min(1, metrics.speedKmh / 160)))
                    .stroke(
                        AngularGradient(
                            colors: [theme.accent, theme.secondaryAccent, theme.accent],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: size.width * 0.016, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: theme.accent.opacity(0.45), radius: 8)
                VStack(spacing: -2) {
                    Text("\(Int(metrics.speedKmh.rounded()))")
                        .font(.system(size: size.width * 0.115, weight: .black, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.5)
                    Text("km/h")
                        .font(.system(size: size.width * 0.022, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .frame(width: size.height * 0.62, height: size.height * 0.62)

            sideColumn(size: size, leading: false)
        }
        .frame(maxHeight: .infinity)
    }

    private func flatLayout(size: CGSize) -> some View {
        HStack(alignment: .center, spacing: size.width * 0.03) {
            VStack(alignment: .leading, spacing: -4) {
                Text("\(Int(metrics.speedKmh.rounded()))")
                    .font(.system(size: size.width * 0.15, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.4)
                Text("km/h")
                    .font(.system(size: size.width * 0.024, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.accent)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: size.height * 0.016) {
                metricLine(size: size, title: "续航", value: String(format: "%.0f km", metrics.rangeKm))
                metricLine(size: size, title: "小计", value: String(format: "%.1f km", metrics.tripKm))
                batteryBar(size: size)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func sideColumn(size: CGSize, leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .trailing, spacing: size.height * 0.03) {
            metricLine(size: size, title: "小计", value: String(format: "%.1f km", metrics.tripKm))
            metricLine(size: size, title: "总里程", value: String(format: "%.0f km", metrics.odometerKm))
            metricLine(size: size, title: "续航", value: String(format: "%.0f km", metrics.rangeKm))
        }
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
    }

    private func metricLine(size: CGSize, title: String, value: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(title)
                .font(.system(size: size.width * 0.018, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: size.width * 0.030, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.92))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
    }

    private func batteryBar(size: CGSize) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 2) {
                Image(systemName: metrics.batteryPercent > 20 ? "battery.75" : "battery.25")
                    .font(.system(size: size.width * 0.020, weight: .semibold))
                Text("\(Int(metrics.batteryPercent.rounded()))%")
                    .font(.system(size: size.width * 0.018, weight: .semibold, design: .rounded).monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.7))
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule()
                        .fill(LinearGradient(
                            colors: [theme.accent, theme.secondaryAccent],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .frame(width: bar.size.width * CGFloat(metrics.batteryPercent / 100))
                }
            }
            .frame(width: size.width * 0.14, height: 4)
        }
    }

    private func bottomBar(size: CGSize) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(metrics.isConnected ? theme.accent : .white.opacity(0.3))
                .frame(width: 6, height: 6)
            Text(metrics.isConnected ? "车辆已连接" : "演示模式")
                .font(.system(size: size.width * 0.018, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
            Spacer()
            Text("SHITU RIDE")
                .font(.system(size: size.width * 0.016, weight: .bold, design: .rounded))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.25))
        }
    }
}
