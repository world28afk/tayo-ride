import SwiftUI
import MapKit
import UIKit
import TayoCore

/// 首页。结构对齐九号出行：
/// 顶部车辆选择 → 车辆图片 → 快捷操作（电源 / 座桶 / 油箱盖 + 钥匙 / 授权 / 闪灯鸣笛）
/// → 定位与骑行 → 胎压 / 油耗 / 电压 → 常用功能。
struct HomeView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = HomeViewModel()
    @StateObject private var locator = PhoneLocator()

    @State private var showConnection = false
    @State private var showAuth = false
    @State private var showSettings = false
    @State private var showFaults = false
    @State private var showTracks = false
    @State private var showsTodayRide = false

    private var vehicle: Vehicle? { env.session.currentVehicle }
    private var telemetry: VehicleTelemetry { model.snapshot.telemetry }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    topBar
                    vehicleHero
                    quickActions
                    locationRideRow
                    tireVoltageCard
                    if let error = model.lastError { errorCard(error) }
                    utilitySection
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .refreshable { await model.load(api: env.api, session: env.session) }
            .onAppear {
                env.startAutoConnectScanIfNeeded()
                locator.start(continuous: false)
            }
            .task {
                await model.load(api: env.api, session: env.session)
                // 最近骑行 / 今日里程：页面停留期间定时刷新，避免骑完一段还显示旧数据。
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 45_000_000_000)
                    if Task.isCancelled { break }
                    await model.refreshRides(api: env.api, session: env.session)
                }
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
                locator.start(continuous: false)
                Task { await model.refreshRides(api: env.api, session: env.session) }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showConnection) { BLEDeviceListView().environmentObject(env) }
            .sheet(isPresented: $showAuth) { AuthorizationListView() }
            .sheet(isPresented: $showSettings) { VehicleSettingsView().environmentObject(env) }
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
                    Text(connectionText)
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

    private var connectionText: String {
        switch env.ble.state {
        case .ready, .connected: return "已连接"
        case .connecting: return "连接中"
        case .scanning: return "搜索中"
        case .bluetoothOff: return "蓝牙关闭"
        case .unauthorized: return "未授权"
        default: return "未连接"
        }
    }

    private var connectionColor: Color {
        switch env.ble.state {
        case .ready, .connected: return Theme.Palette.success
        case .connecting, .scanning: return Theme.Palette.warning
        case .bluetoothOff, .unauthorized: return Theme.Palette.danger
        default: return Theme.Palette.textSecondary.opacity(0.4)
        }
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

            NavigationLink {
                FuelLogView().environmentObject(env)
            } label: {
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
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("油量与加油记录")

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

    // MARK: - 快捷操作

    /// 一个模块、上下两个区：上区座桶 / 电源 / 油箱盖，下区蓝牙钥匙 / 授权管理 / 闪灯鸣笛。
    private var quickActions: some View {
        VStack(spacing: 0) {
            powerPanel
            Rectangle()
                .fill(Theme.Palette.separator)
                .frame(height: 0.5)
            utilityBar
        }
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
        )
    }

    private var powerPanel: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.sm) {
            sideControl("座桶", icon: "suitcase.fill") { perform(.seat) }
            powerControl
                .frame(width: 148)
            sideControl("油箱盖", icon: "fuelpump.fill") { perform(.fuelTank) }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, 18)
    }

    private func sideControl(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: 52, height: 52)
                    .background(Theme.Palette.accent.opacity(0.10), in: Circle())
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var powerControl: some View {
        if isPoweredOn {
            Button {
                perform(.lock)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "power")
                        .font(.system(size: 16, weight: .bold))
                    Text("点击关机")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(Theme.Palette.onAccent)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Theme.Palette.accent, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            .buttonStyle(.plain)
        } else {
            PowerSlider(title: "滑动开机") { perform(.unlock) }
        }
    }

    private var utilityBar: some View {
        HStack(spacing: 0) {
            NavigationLink {
                BluetoothKeyView().environmentObject(env)
            } label: {
                utilityLabel("蓝牙钥匙", icon: "key.fill")
            }
            .buttonStyle(.plain)

            utilityDivider

            Button {
                showAuth = true
            } label: {
                utilityLabel("授权管理", icon: "person.badge.key.fill")
            }
            .buttonStyle(.plain)

            utilityDivider

            Button {
                flashAndHorn()
            } label: {
                utilityLabel("闪灯鸣笛", icon: "flashlight.on.fill")
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 14)
    }

    private func utilityLabel(_ title: String, icon: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(title)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private var utilityDivider: some View {
        Rectangle()
            .fill(Theme.Palette.separator)
            .frame(width: 0.5, height: 30)
    }

    // MARK: - 定位 / 骑行

    private var locationRideRow: some View {
        HStack(spacing: Theme.Spacing.sm) {
            locationCard
            rideColumn
        }
        .frame(height: 224)
    }

    private var locationCard: some View {
        NavigationLink {
            VehicleLocationView(location: model.snapshot.location, vehicleName: vehicle?.displayName ?? "我的摩托车")
                .environmentObject(env)
        } label: {
            ZStack(alignment: .bottomLeading) {
                miniMap

                LinearGradient(
                    colors: [.black.opacity(0), .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("车辆位置")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(distanceToVehicle.map { "\($0) · 点击寻车" } ?? "点击寻车")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var miniMap: some View {
        if let location = model.snapshot.location {
            let coordinate = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
            if #available(iOS 17.0, *) {
                HomeMiniMap17(vehicle: coordinate, phone: phoneOnMap)
            } else {
                Map(
                    coordinateRegion: .constant(miniMapRegion(vehicle: coordinate, phone: phoneOnMap)),
                    interactionModes: [],
                    annotationItems: miniMapPoints(vehicle: coordinate)
                ) { point in
                    MapMarker(
                        coordinate: point.coordinate,
                        tint: point.isPhone ? .blue : Theme.Palette.accent
                    )
                }
                .allowsHitTesting(false)
            }
        } else {
            ZStack {
                Theme.Palette.surfaceSecondary
                VStack(spacing: 6) {
                    Image(systemName: "location.slash")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Text("暂无定位")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
    }

    /// 手机位置（GCJ-02）：车辆定位来自云端，本来就是 GCJ-02。
    private var phoneOnMap: Coordinate? {
        locator.coordinate.map(ChinaCoordinate.mapCoordinate)
    }

    /// 手机到车辆的直线距离。
    private var distanceToVehicle: String? {
        guard let car = model.snapshot.location, let phone = phoneOnMap else { return nil }
        let meters = CLLocation(latitude: phone.latitude, longitude: phone.longitude)
            .distance(from: CLLocation(latitude: car.latitude, longitude: car.longitude))
        guard meters.isFinite else { return nil }
        if meters < 1000 { return String(format: "距我 %.0f m", meters) }
        if meters < 10_000 { return String(format: "距我 %.1f km", meters / 1000) }
        return String(format: "距我 %.0f km", meters / 1000)
    }

    private func miniMapPoints(vehicle: CLLocationCoordinate2D) -> [MiniMapPoint] {
        var points = [MiniMapPoint(coordinate: vehicle)]
        if let phone = phoneOnMap {
            points.append(MiniMapPoint(
                coordinate: CLLocationCoordinate2D(latitude: phone.latitude, longitude: phone.longitude),
                isPhone: true
            ))
        }
        return points
    }

    private var rideColumn: some View {
        VStack(spacing: 0) {
            recentRideCard
            Rectangle()
                .fill(Theme.Palette.separator)
                .frame(height: 0.5)
            totalMileageCard
                .frame(height: 66)
        }
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
        )
    }

    private var recentRideCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(showsTodayRide ? "今日里程" : "最近骑行")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer(minLength: 4)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showsTodayRide.toggle()
                    }
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.Palette.accent)
                        .frame(width: 26, height: 26)
                        .background(Theme.Palette.accent.opacity(0.10), in: Circle())
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsTodayRide ? "切换到最近骑行" : "切换到今日里程")
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(rideValue)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .contentTransition(.numericText())
                Text("km")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }

            Spacer(minLength: 0)

            Text(rideSubtitle)
                .font(.system(size: 11))
                .foregroundStyle(Theme.Palette.textSecondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var rideValue: String {
        if showsTodayRide {
            guard !model.todayRides.isEmpty else { return "--" }
            return String(format: "%.1f", model.todayDistanceKm)
        }
        guard let ride = model.latestRide else { return "--" }
        return String(format: "%.1f", ride.distanceKm)
    }

    private var rideSubtitle: String {
        if showsTodayRide {
            guard !model.todayRides.isEmpty else { return "今天还没有骑行" }
            return "\(model.todayRides.count) 段 · 今天"
        }
        guard let ride = model.latestRide else { return "暂无骑行记录" }
        let minutes = max(0, Int(ride.endTime.timeIntervalSince(ride.startTime) / 60))
        return "\(ride.startTime.formatted(date: .abbreviated, time: .shortened)) · \(minutes) 分钟"
    }

    private var totalMileageCard: some View {
        Button {
            showTracks = true
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("总里程")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(numberText(telemetry.odometer))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("km")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 胎压 / 油耗 / 电压（全部官方 `getHomeData` 字段）

    private var tireVoltageCard: some View {
        Card {
            VStack(spacing: Theme.Spacing.sm) {
                HStack(spacing: 0) {
                    liveMetric(
                        "前轮胎压",
                        value: TirePressure.text(fromRaw: telemetry.pressureFront),
                        unit: "bar",
                        status: tireStatus(telemetry.pressureFront, ratedKPa: vehicle?.ratedFrontPressure, fallbackKPa: 195)
                    )
                    Divider().frame(height: 44)
                    liveMetric(
                        "后轮胎压",
                        value: TirePressure.text(fromRaw: telemetry.pressureRear),
                        unit: "bar",
                        status: tireStatus(telemetry.pressureRear, ratedKPa: vehicle?.ratedRearPressure, fallbackKPa: 230)
                    )
                }
                Divider()
                HStack(spacing: 0) {
                    liveMetric(
                        "油耗",
                        value: telemetry.averageFuel.map { String(format: "%.1f", $0) } ?? "--",
                        unit: "L/100km",
                        status: (text: telemetry.averageFuel == nil ? "--" : "平均", color: Theme.Palette.textSecondary)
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
    }

    private func liveMetric(
        _ title: String,
        value: String,
        unit: String,
        status: (text: String, color: Color)
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 1)
                Text(status.text)
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(status.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(status.color)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.sm)
    }

    private func tireStatus(_ raw: Double?, ratedKPa: Double?, fallbackKPa: Double) -> (text: String, color: Color) {
        guard let value = TirePressure.bar(fromRaw: raw) else { return ("--", Theme.Palette.textSecondary) }
        let target = TirePressure.bar(fromKPa: ratedKPa)
            ?? TirePressure.bar(fromKPa: fallbackKPa)
            ?? value
        let delta = value - target
        if abs(delta) <= target * 0.08 {
            return ("正常", Theme.Palette.success)
        }
        return (delta > 0 ? "偏高" : "偏低", Theme.Palette.warning)
    }

    // MARK: - 网络 / 锁状态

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

    /// 开机态：BLE / 4G 的实时回包优先，其次才看云端 `lock`。
    private var isPoweredOn: Bool {
        if let live = env.ble.lockState ?? env.carSocket.remoteLocked {
            return !live
        }
        if let locked = telemetry.isLocked {
            return !locked
        }
        return false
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

    // MARK: - 指令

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

    /// 闪灯鸣笛：不是“寻车”。4G 用已实测的 `*UF,`，4G 不可用时回退 BLE。
    private func flashAndHorn() {
        Task {
            do {
                try await env.flashAndHorn()
                env.toast = "已发送闪灯鸣笛指令"
            } catch {
                env.toast = error.localizedDescription
            }
        }
    }

    // MARK: - 常用功能

    private var utilitySection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("常用功能")
            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                spacing: Theme.Spacing.sm
            ) {
                gridItem("车辆设置", "slider.horizontal.3") { showSettings = true }
                NavigationLink {
                    RideStatsView().environmentObject(env)
                } label: {
                    gridCell("骑行数据", "chart.bar.xaxis")
                }
                .buttonStyle(.plain)
                gridItem("故障诊断", "stethoscope") { showFaults = true }
            }
        }
    }

    private func gridItem(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            gridCell(title, icon)
        }
        .buttonStyle(.plain)
    }

    private func gridCell(_ title: String, _ icon: String) -> some View {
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

/// 首页小地图取景：手机与车相距 3 km 内时一起框住，否则以车为中心。
private func miniMapRegion(vehicle: CLLocationCoordinate2D, phone: Coordinate?) -> MKCoordinateRegion {
    let carOnly = MKCoordinateRegion(
        center: vehicle,
        span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)
    )
    guard let phone else { return carOnly }
    let car = CLLocation(latitude: vehicle.latitude, longitude: vehicle.longitude)
    let me = CLLocation(latitude: phone.latitude, longitude: phone.longitude)
    guard car.distance(from: me) <= 3_000 else { return carOnly }

    let center = CLLocationCoordinate2D(
        latitude: (vehicle.latitude + phone.latitude) / 2,
        longitude: (vehicle.longitude + phone.longitude) / 2
    )
    let span = MKCoordinateSpan(
        latitudeDelta: max(abs(vehicle.latitude - phone.latitude) * 1.8, 0.004),
        longitudeDelta: max(abs(vehicle.longitude - phone.longitude) * 1.8, 0.004)
    )
    return MKCoordinateRegion(center: center, span: span)
}

/// 首页小地图（iOS 17）：车 + 我的位置，手机定位后自动重新取景。
@available(iOS 17.0, *)
private struct HomeMiniMap17: View {
    let vehicle: CLLocationCoordinate2D
    let phone: Coordinate?

    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position) {
            Marker("车辆", coordinate: vehicle)
                .tint(Theme.Palette.accent)
            if let phone {
                Marker("我的位置", systemImage: "location.fill", coordinate: CLLocationCoordinate2D(
                    latitude: phone.latitude,
                    longitude: phone.longitude
                ))
                .tint(.blue)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .allowsHitTesting(false)
        .onAppear { focus() }
        .onChange(of: phone) { _, _ in focus() }
    }

    private func focus() {
        position = .region(miniMapRegion(vehicle: vehicle, phone: phone))
    }
}

/// iOS 16 地图回落用的坐标点。
private struct MiniMapPoint: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    var isPhone = false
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
