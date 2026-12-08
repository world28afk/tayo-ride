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
                VStack(spacing: 18) {
                    homeHeader
                    vehicleHero
                    actionCard
                    metricRow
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
            .background(Color.clear)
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

    private var homeHeader: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.sm) {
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
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(vehicle?.displayName ?? "选择车辆")
                            .font(.system(size: 23, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Text(vehicle?.modelName ?? "未绑定车辆")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }

            Spacer()

            Button {
                Task { await model.load(api: env.api, session: env.session) }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(networkColor)
                        .frame(width: 7, height: 7)
                    Text(networkShort)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .liquidGlassBackground(
                    cornerRadius: 999,
                    tint: UIColor(Theme.Palette.surface.opacity(0.42))
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                MessageCenterView().environmentObject(env)
            } label: {
                Image(systemName: "bell")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .frame(width: 38, height: 38)
                    .liquidGlassBackground(cornerRadius: 19)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.xs)
    }

    private var networkShort: String {
        guard let online = telemetry.isOnline else { return "未知" }
        return online ? "在线" : "离线"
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
                        colors: [
                            Color(light: 0xDCE9FF, dark: 0x111B2E),
                            Color(light: 0xEFF5FF, dark: 0x0A101D)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Text("zontes")
                .font(.system(size: 108, weight: .black, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.52))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .offset(x: 10, y: 74)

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
                HStack {
                    Spacer()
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
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.8)
        )
        .shadow(color: Theme.Palette.accent.opacity(0.10), radius: 22, x: 0, y: 14)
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
        guard let online = telemetry.isOnline else { return "网络未知" }
        return online ? "网络在线" : "网络离线"
    }

    private var networkColor: Color {
        guard let online = telemetry.isOnline else { return Theme.Palette.textSecondary }
        return online ? Theme.Palette.success : Theme.Palette.warning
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

    private var actionCard: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                actionCircle("打开座桶", "suitcase.fill", Theme.Palette.violet) {
                    perform(.seat)
                }

                VStack(spacing: 7) {
                    Button {
                        perform(telemetry.isLocked == false ? .lock : .unlock)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Theme.Palette.textPrimary, Theme.Palette.textPrimary.opacity(0.82)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 76, height: 76)
                            Image(systemName: "power")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 7)
                    }
                    .buttonStyle(.plain)

                    Text(telemetry.isLocked == false ? "点击上锁" : "开锁 / 启动")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                }
                .frame(maxWidth: .infinity)

                actionCircle("更多功能", "square.grid.2x2.fill", Theme.Palette.cyan) {
                    showSettings = true
                }
            }

            Divider().background(Theme.Palette.separator.opacity(0.7))

            HStack(spacing: 0) {
                smallAction("感应解锁", "lock.open.fill", Theme.Palette.accent) {
                    showConnection = true
                }
                smallAction("用车人", "person.2.fill", Theme.Palette.mint) {
                    showAuth = true
                }
                smallAction("闪灯鸣笛", "light.beacon.max.fill", Theme.Palette.orange) {
                    chase()
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        .liquidGlassBackground(
            cornerRadius: 26,
            tint: UIColor(Theme.Palette.surface.opacity(0.52))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.55), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.07), radius: 16, x: 0, y: 8)
    }

    private func actionCircle(
        _ title: String,
        _ icon: String,
        _ color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.14))
                        .frame(width: 62, height: 62)
                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(color)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func smallAction(
        _ title: String,
        _ icon: String,
        _ color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(color)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    /// 闪灯鸣笛：BLE 优先，未连接时走 4G `*UChase,`。
    private func chase() {
        Task {
            if env.ble.state.isReady {
                let current = env.session.currentVehicle
                var user = current?.userCode ?? ""
                if user.isEmpty, let json = try? await env.api.loadUserCenter() {
                    user = json.object("data")?.object("myCarData")?.string("userCode", "userID") ?? ""
                }
                let pke = current?.pkeCode ?? ""
                do {
                    try env.ble.sendAT("*UChase,\(user),\(pke),\(Int(Date().timeIntervalSince1970))")
                    env.toast = "寻车指令已发送"
                } catch {
                    env.toast = error.localizedDescription
                }
                return
            }
            do {
                env.toast = "正在通过 4G 发送…"
                let target = try await env.prepareSocket()
                try await env.carSocket.chase(
                    userCode: target.userCode,
                    pkeCode: target.pkeCode,
                    mcuid: target.mcuid
                )
                env.toast = "寻车指令已发送"
            } catch {
                env.toast = error.localizedDescription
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
                ZStack {
                    Circle()
                        .fill(Theme.Palette.accent.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.Palette.accent)
                }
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
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
            .padding(Theme.Spacing.sm)
            .liquidGlassBackground(
                cornerRadius: Theme.Radius.md,
                tint: UIColor(Theme.Palette.surface.opacity(0.42))
            )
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
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.Palette.accent.opacity(0.14))
                            .frame(width: 46, height: 46)
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(Theme.Palette.accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("发现新的仪表固件")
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
                tile("导航", "息屏投屏", "location.north.fill", color: Theme.Palette.accent)
            }
            .buttonStyle(.plain)

            NavigationLink {
                TrackHistoryView().environmentObject(env)
            } label: {
                tile("历史轨迹", "近 7 天", "map.fill", color: Theme.Palette.violet)
            }
            .buttonStyle(.plain)
        }
    }

    private func tile(_ title: String, _ subtitle: String, _ icon: String, color: Color = Theme.Palette.accent) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.13))
                    .frame(width: 42, height: 42)
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(color)
            }
            Spacer(minLength: 0)
            Text(title)
                .font(Theme.Font.headline)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(subtitle)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .liquidGlassBackground(
            cornerRadius: Theme.Radius.md,
            tint: UIColor(Theme.Palette.surface.opacity(0.45))
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }

    // MARK: - 常用功能

    private var moreGrid: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("常用功能")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.sm) {
                gridItem("车辆定位", "mappin.and.ellipse", color: Theme.Palette.accent) { showLocation = true }
                gridItem("车辆设置", "slider.horizontal.3", color: Theme.Palette.violet) { showSettings = true }
                gridItem("固件中心", "shippingbox", color: Theme.Palette.cyan) { showFirmware = true }
                gridItem("授权管理", "person.badge.key", color: Theme.Palette.mint) { showAuth = true }
                gridItem("骑行轨迹", "chart.bar.xaxis", color: Theme.Palette.orange) { showTracks = true }
                gridItem("故障诊断", "stethoscope", color: Theme.Palette.warning) { showFaults = true }
            }
        }
    }

    private func gridItem(
        _ title: String,
        _ icon: String,
        color: Color = Theme.Palette.accent,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(color)
                }
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .liquidGlassBackground(
                cornerRadius: Theme.Radius.md,
                tint: UIColor(Theme.Palette.surface.opacity(0.42))
            )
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
