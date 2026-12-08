import SwiftUI
import TayoCore

/// 首页。结构对齐九号出行：
/// 顶部车辆选择 → 车辆图片 → 关键指标 → 操作区 → 固件提示 → 导航/轨迹 → 常用功能。
struct HomeView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    @State private var showVehicles = false
    @State private var showConnection = false
    @State private var showAuth = false
    @State private var showLocation = false
    @State private var showFirmware = false
    @State private var showSettings = false
    @State private var showFaults = false
    @State private var showTracks = false
    @State private var showVehicleInfo = false
    @State private var showCommLog = false
    @State private var showDigitalKey = false

    private var vehicle: Vehicle? { env.session.currentVehicle }
    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    topBar
                    vehicleHero
                    metricRow
                    actionRow
                    tireVoltageCard
                    vehicleModules
                    if model.menu.ota { firmwareBanner }
                    twoTiles
                    moreGrid
                    if let error = model.lastError { errorCard(error) }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .refreshable { await model.load(api: env.api, session: env.session) }
            .task { await model.load(api: env.api, session: env.session) }
            .navigationBarHidden(true)
            .sheet(isPresented: $showConnection) { BLEDeviceListView().environmentObject(env) }
            .sheet(isPresented: $showAuth) { AuthorizationListView() }
            .sheet(isPresented: $showSettings) { VehicleSettingsView().environmentObject(env) }
            .sheet(isPresented: $showVehicleInfo) {
                VehicleInfoSheet()
                    .environmentObject(env)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showCommLog) {
                CommLogSheet()
                    .environmentObject(env)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showDigitalKey) {
                NavigationStack {
                    DigitalKeyView().environmentObject(env)
                }
            }
            .navigationDestination(isPresented: $showLocation) {
                VehicleLocationView(location: model.snapshot.location, vehicleName: vehicle?.displayName ?? "我的摩托车")
                    .environmentObject(env)
            }
            .navigationDestination(isPresented: $showFirmware) {
                FirmwareCenterView().environmentObject(env)
            }
            .navigationDestination(isPresented: $showFaults) {
                FaultCodeView().environmentObject(env)
            }
            .navigationDestination(isPresented: $showTracks) {
                TrackHistoryView().environmentObject(env)
            }
        }
    }

    // MARK: - 顶部

    private var topBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Menu {
                ForEach(allVehicles) { item in
                    Button {
                        env.session.currentVehicleID = item.id
                        env.syncBLECredentials()
                        Task { await model.load(api: env.api, session: env.session) }
                    } label: {
                        if item.id == vehicle?.id {
                            Label(item.displayName, systemImage: "checkmark")
                        } else {
                            Text(item.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(vehicle?.displayName ?? "选择车辆")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        Text(vehicle?.modelName ?? "未绑定")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            }

            Spacer()

            NavigationLink {
                MessageCenterView().environmentObject(env)
            } label: {
                Image(systemName: "bell")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .frame(width: 34, height: 34)
                    .background(Theme.Palette.surface, in: Circle())
            }
            .buttonStyle(.plain)

            Button {
                showConnection = true
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(connectionColor)
                        .frame(width: 7, height: 7)
                    Text(env.ble.state.isConnected ? "已连接" : "未连接")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.Palette.surface, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.xs)
    }

    private var connectionColor: Color {
        env.ble.state.isReady ? Theme.Palette.success :
            (env.ble.state.isConnected ? Theme.Palette.warning : Theme.Palette.textSecondary.opacity(0.4))
    }

    // MARK: - 车辆图片

    private var allVehicles: [Vehicle] {
        env.session.vehicles + env.session.localVehicles
    }

    /// 每辆车按云端 `indexImg` / `smallImg` 取图，绝对不用固定图。
    /// 图片基址来自 `/pkeapp/file/baseUrl` 的 `imagePath`。
    private var vehicleImageURL: URL? {
        if let name = vehicle?.imageName, !name.isEmpty {
            if name.hasPrefix("http") { return URL(string: name) }
            if let base = env.api.filePaths?.imagePath, !base.isEmpty {
                return URL(string: base + name)
            }
            return URL(string: name)
        }
        return vehicle?.imageURL
    }

    private var vehicleHero: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.Palette.surfaceSecondary, Theme.Palette.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("zontes")
                .font(Theme.Font.brand(108))
                .foregroundStyle(Theme.Palette.textPrimary.opacity(0.075))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity)
                .offset(y: 68)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(percentText(telemetry.fuelPercent))
                        .font(.system(size: 58, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .contentTransition(.numericText())
                    Text("%")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.Palette.textSecondary.opacity(0.6))
                        .padding(.leading, 2)
                }
                ProgressView(value: min(1, max(0, (telemetry.fuelPercent ?? 0) / 100)))
                    .tint(Theme.Palette.accent)
                    .frame(width: 168)
                    .scaleEffect(y: 1.7, anchor: .center)
                Text("续航 \(numberText(telemetry.rangeKm)) km")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            VStack {
                Spacer(minLength: 0)
                AsyncImage(url: vehicleImageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 235)
                    default:
                        Image(systemName: "motorcycle")
                            .font(.system(size: 76, weight: .ultraLight))
                            .foregroundStyle(Theme.Palette.textSecondary.opacity(0.5))
                            .frame(maxWidth: .infinity, maxHeight: 235)
                    }
                }
                .id(vehicle?.pkeCode ?? "none")
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 6)
                .offset(y: 10)
            }

            VStack {
                HStack(spacing: 6) {
                    Spacer()
                    StatusPill(lockText, color: lockColor)
                    StatusPill(networkText, color: networkColor)
                }
                Spacer()
            }
            .padding(Theme.Spacing.md)
        }
        .frame(height: 356)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.7), lineWidth: 0.6)
        )
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
    }

    // MARK: - 胎压 / 电压（官方 getHomeData 字段）

    /// 首页恢复原布局后保留的实时车况：前/后胎压 + 电瓶电压。
    private var tireVoltageCard: some View {
        Card {
            HStack(spacing: 0) {
                liveMetric(
                    "前轮胎压",
                    value: telemetry.pressureFront.map { String(format: "%.0f", $0) } ?? "--",
                    unit: "kPa",
                    status: tireStatus(telemetry.pressureFront, rated: vehicle?.ratedFrontPressure, fallback: 195)
                )
                Divider().frame(height: 44)
                liveMetric(
                    "后轮胎压",
                    value: telemetry.pressureRear.map { String(format: "%.0f", $0) } ?? "--",
                    unit: "kPa",
                    status: tireStatus(telemetry.pressureRear, rated: vehicle?.ratedRearPressure, fallback: 230)
                )
                Divider().frame(height: 44)
                liveMetric(
                    "电瓶电压",
                    value: voltageText,
                    unit: "V",
                    status: (text: telemetry.voltage == nil ? "--" : "实时", color: Theme.Palette.textSecondary)
                )
            }
        }
    }

    private func liveMetric(
        _ title: String,
        value: String,
        unit: String,
        status: (text: String, color: Color)
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer(minLength: 2)
                Text(status.text)
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(status.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(status.color)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(Theme.Font.metric)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .contentTransition(.numericText())
                Text(unit)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.sm)
    }

    private func tireStatus(_ value: Double?, rated: Double?, fallback: Double) -> (text: String, color: Color) {
        guard let value else { return ("--", Theme.Palette.textSecondary) }
        let target = rated ?? fallback
        let delta = value - target
        if abs(delta) <= target * 0.08 {
            return ("正常", Theme.Palette.success)
        }
        return (delta > 0 ? "偏高" : "偏低", Theme.Palette.warning)
    }

    // MARK: - 网络状态

    /// `getHomeData.istate`：1 = 车辆在线，0 = 离线。
    private var networkText: String {
        guard let online = telemetry.isOnline ?? telemetry.isPowerOn else { return "网络未知" }
        return online ? "网络在线" : "网络离线"
    }

    private var networkColor: Color {
        guard let online = telemetry.isOnline ?? telemetry.isPowerOn else { return Theme.Palette.textSecondary }
        return online ? Theme.Palette.success : Theme.Palette.warning
    }

    /// 锁状态以云端 `lock` 为准；BLE / 4G 回包只作为补充。
    private var effectiveLocked: Bool? {
        telemetry.isLocked ?? env.ble.lockState ?? env.carSocket.remoteLocked
    }

    private var lockText: String {
        guard let locked = effectiveLocked else { return "状态未知" }
        return locked ? "已上锁" : "已解锁"
    }

    private var lockColor: Color {
        guard let locked = effectiveLocked else { return Theme.Palette.textSecondary }
        return locked ? Theme.Palette.success : Theme.Palette.warning
    }

    private var voltageText: String {
        guard let v = telemetry.voltage else { return "--" }
        return String(format: "%.1f", v)
    }

    private func heroMetric(_ title: String, value: String, unit: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(Theme.Font.metric)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .contentTransition(.numericText())
                Text(unit)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            Text(title)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 指标

    private var metricRow: some View {
        Card {
            HStack {
                StatTile("总里程", value: numberText(telemetry.odometer), unit: "km", systemImage: "gauge.with.dots.needle.bottom.50percent")
                Divider().frame(height: 44)
                StatTile("小计里程", value: numberText(telemetry.tripMileage), unit: "km", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                Divider().frame(height: 44)
                StatTile("平均油耗", value: numberText(telemetry.averageFuel), unit: "L/100km", systemImage: "fuelpump")
            }
        }
    }

    // MARK: - 操作区

    private var actionRow: some View {
        Card {
            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                spacing: Theme.Spacing.md
            ) {
                actionButton("解锁", "lock.open.fill") { perform(.unlock) }
                actionButton("上锁", "lock.fill") { perform(.lock) }
                actionButton("寻车", "location.fill") { showLocation = true }
                actionButton("座桶", "suitcase.fill") { perform(.seat) }
                actionButton("油箱盖", "fuelpump.fill") { perform(.fuelTank) }
                actionButton("授权管理", "person.badge.key.fill") { showAuth = true }
            }
        }
    }

    /// 控制指令：优先 BLE，未连接时锁车/解锁走 4G 远控。
    private func perform(_ mark: BikeMark) {
        guard env.ble.state == .ready || mark == .lock || mark == .unlock else {
            env.toast = "座桶/油箱盖需要先连接蓝牙"
            showConnection = true
            return
        }
        Task {
            do {
                env.toast = "正在发送\(mark.displayName)…"
                try await env.sendControl(mark)
                env.toast = "\(mark.displayName)指令已发送"
                NotificationManager.shared.controlResult(mark.displayName, success: true)
            } catch {
                env.toast = error.localizedDescription
                NotificationManager.shared.controlResult(
                    mark.displayName,
                    success: false,
                    detail: error.localizedDescription
                )
            }
        }
    }

    /// 车辆信息 / 数字钥匙 / 通信日志：原来车辆页的内容压缩成首页小模块。
    private var vehicleModules: some View {
        HStack(spacing: Theme.Spacing.sm) {
            moduleTile(
                title: "车辆信息",
                value: vehicle?.displayName ?? "--",
                subtitle: masked(vehicle?.pkeCode),
                icon: "motorcycle"
            ) { showVehicleInfo = true }

            moduleTile(
                title: "数字钥匙",
                value: "\(vehicle?.keysCount ?? 0) 把",
                subtitle: "查看已配对钥匙",
                icon: "key.fill"
            ) { showDigitalKey = true }

            moduleTile(
                title: "通信日志",
                value: "\(env.ble.frameLog.count) 条",
                subtitle: env.ble.state.isConnected ? "蓝牙已连接" : "蓝牙未连接",
                icon: "antenna.radiowaves.left.and.right"
            ) { showCommLog = true }
        }
    }

    private func moduleTile(
        title: String,
        value: String,
        subtitle: String?,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.Palette.accent)
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text(value)
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
            .padding(Theme.Spacing.sm)
            .background(Theme.Palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func masked(_ value: String?) -> String {
        guard let value, value.count > 8 else { return value ?? "--" }
        return String(value.prefix(4)) + "…" + String(value.suffix(4))
    }

    private func actionButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.Palette.accent.opacity(0.10), in: Circle())
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 固件

    private var firmwareBanner: some View {
        Button {
            showFirmware = true
        } label: {
            Card {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Theme.Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("固件升级")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("仪表 / ECU / PKE 固件与历史版本")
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
        .buttonStyle(.plain)
    }

    // MARK: - 导航 / 轨迹

    private var twoTiles: some View {
        HStack(spacing: Theme.Spacing.sm) {
            NavigationLink {
                NavigationScreen().environmentObject(env)
            } label: {
                tile("导航", "息屏投屏", "location.north.fill")
            }
            .buttonStyle(.plain)

            NavigationLink {
                TrackHistoryView().environmentObject(env)
            } label: {
                tile("历史轨迹", "近 7 天", "map.fill")
            }
            .buttonStyle(.plain)
        }
    }

    private func tile(_ title: String, _ subtitle: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.Palette.accent)
            Spacer(minLength: 0)
            Text(title)
                .font(Theme.Font.headline)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(subtitle)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        .background(Theme.Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }

    // MARK: - 常用功能

    private var moreGrid: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("常用功能")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.sm) {
                gridItem("车辆定位", "mappin.and.ellipse") { showLocation = true }
                gridItem("车辆设置", "slider.horizontal.3") { showSettings = true }
                gridItem("固件中心", "shippingbox") { showFirmware = true }
                gridItem("授权管理", "person.badge.key") { showAuth = true }
                gridItem("骑行轨迹", "chart.bar.xaxis") { showTracks = true }
                gridItem("故障诊断", "stethoscope") { showFaults = true }
            }
        }
    }

    private func gridItem(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.md)
            .background(Theme.Palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func errorCard(_ text: String) -> some View {
        Card {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.Palette.warning)
                Text(text)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    // MARK: - 格式化

    private func numberText(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.0f", value)
    }

    private func percentText(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.0f", value)
    }
}

/// 车辆切换。
struct VehiclePickerView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    private var allVehicles: [Vehicle] {
        env.session.vehicles + env.session.localVehicles
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(allVehicles) { vehicle in
                    Button {
                        env.session.currentVehicleID = vehicle.id
                        env.syncBLECredentials()
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vehicle.displayName)
                                    .font(Theme.Font.headline)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Text(vehicle.modelName)
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            if env.session.currentVehicleID == vehicle.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.Palette.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("选择车辆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
