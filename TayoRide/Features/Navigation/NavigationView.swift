import SwiftUI
import MapKit
import UIKit
import TayoCore

struct NavigationScreen: View {
    enum ProjectionMode: String, CaseIterable {
        case navigation = "投屏导航"
        case mirror = "投屏手机画面"
    }

    @EnvironmentObject private var env: AppEnvironment

    @State private var mode: ProjectionMode = .navigation
    @State private var query = ""
    @State private var completions: [MKLocalSearchCompletion] = []
    @State private var completer = SearchCompleter()
    @State private var isStarting = false
    @State private var errorText: String?
    @State private var showScanner = false
    @State private var connectError: String?

    private var navigation: NavigationSession { env.navigation }

    private var suggestions: [MKLocalSearchCompletion] {
        Array(completions.prefix(6))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Picker("投屏方式", selection: $mode) {
                    ForEach(ProjectionMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if mode == .navigation {
                    if !env.projection.isConnected {
                        navConnectPanel
                    } else {
                        if navigation.isActive {
                            activePanel
                        } else {
                            searchPanel
                        }
                        if let errorText {
                            Card {
                                Text(errorText)
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.danger)
                            }
                        }
                        backgroundCard
                    }
                } else {
                    ScreenMirrorPanel()
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("投屏")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            completer.onUpdate = { completions = $0 }
            navigation.onLocationUpdate = { coordinate in
                completer.updateRegion(center: coordinate)
            }
            navigation.vehiclePlate = env.session.currentVehicle?.plateNumber
            if let coordinate = navigation.currentCoordinate {
                completer.updateRegion(center: coordinate)
            }
            navigation.requestLocationPermission()
        }
        .onDisappear {
            navigation.onLocationUpdate = nil
        }
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerView(
                title: "扫描仪表投屏二维码",
                hint: "仪表打开「手机投屏」后显示的二维码",
                onCode: { code in
                    showScanner = false
                    connectInstrument(code)
                },
                onClose: { showScanner = false }
            )
        }
    }

    // MARK: - 投屏导航：先连仪表

    private var navConnectPanel: some View {
        VStack(spacing: Theme.Spacing.md) {
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    SectionHeader("先连接仪表", subtitle: "投屏导航也需要扫码")
                    Text("仪表打开「手机投屏」界面后显示二维码。扫描并连接仪表 WiFi 后，导航画面才能投到仪表。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    PrimaryButton("扫描仪表二维码", systemImage: "qrcode.viewfinder") {
                        showScanner = true
                    }
                    if let connectError {
                        Text(connectError)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
            }
        }
    }

    private func connectInstrument(_ raw: String) {
        let params = InstrumentFirmwareView.queryParameters(raw)
        guard let ssid = params["ssid"], !ssid.isEmpty else {
            connectError = "二维码里没有 ssid，请确认扫描的是仪表投屏二维码。"
            return
        }
        let password = params["pwd"] ?? ""
        let machineType = params["machinetype"] ?? ""
        InstrumentWiFi.join(ssid: ssid, password: password) { error in
            Task { @MainActor in
                if let error {
                    connectError = error.localizedDescription
                    env.projection.fail(error.localizedDescription)
                } else {
                    connectError = nil
                    env.projection.adopt(ssid: ssid, machineType: machineType)
                    env.tft.start(qr: raw)
                    env.toast = "已连接仪表，正在建立投屏通道"
                }
            }
        }
    }

    // MARK: - 搜索

    private var searchPanel: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Card {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.Palette.textSecondary)
                    TextField("搜索目的地", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: query) { newValue in
                            completer.update(query: newValue)
                        }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            completions = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
            }

            ForEach(suggestions.indices, id: \.self) { index in
                let completion = suggestions[index]
                Button {
                    Task { await start(to: completion) }
                } label: {
                    Card(padding: Theme.Spacing.sm) {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(Theme.Palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(completion.title)
                                    .font(Theme.Font.body)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                if !completion.subtitle.isEmpty {
                                    Text(completion.subtitle)
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(Theme.Palette.textSecondary)
                                }
                            }
                            Spacer()
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            if !query.trimmingCharacters(in: .whitespaces).isEmpty, NavigationApp.amap.isInstalled {
                Button {
                    openAmapSearch(query)
                } label: {
                    Card(padding: Theme.Spacing.sm) {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "location.north.circle.fill")
                                .foregroundStyle(Theme.Palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("在高德地图中搜索「\(query)」")
                                    .font(Theme.Font.body)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Text("可用高德摩托车导航")
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            if completions.isEmpty && !query.isEmpty {
                Card {
                    Text("没有匹配的地点，试试更具体的关键词。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
    }

    // MARK: - 导航中

    private var activePanel: some View {
        VStack(spacing: Theme.Spacing.md) {
            routeMapCard

            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    HStack {
                        Text(navigation.destinationName.isEmpty ? navigation.update.maneuver.text : navigation.destinationName)
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Spacer()
                        StatusPill(navigation.routeProvider, color: navigation.routeProvider.contains("高德") ? Theme.Palette.success : Theme.Palette.textSecondary)
                        StatusPill(
                            navigation.isBackgroundMode ? "后台运行中" : "前台",
                            color: navigation.isBackgroundMode ? Theme.Palette.success : Theme.Palette.textSecondary
                        )
                    }
                    if let note = navigation.routeNote {
                        Text(note)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.warning)
                    }
                    Text("\(navigation.update.maneuver.text) · \(Int(navigation.update.distanceToManeuver)) 米后")
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text(navigation.update.roadName)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(2)
                    Text("剩余 \(String(format: "%.1f", navigation.update.remainingDistance / 1000)) km · 约 \(navigation.update.remainingMinutes) 分钟")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }

            PrimaryButton("结束导航", systemImage: "xmark.circle") {
                navigation.stop()
            }

            if NavigationApp.amap.isInstalled {
                SecondaryButton("用高德导航（可在高德切摩托车）", systemImage: "location.north.circle.fill") {
                    openInAmap()
                }
            }
        }
    }

    private var routeMapCard: some View {
        let revision = "\(navigation.routeCoordinates.count)-\(navigation.destinationCoordinate?.latitude ?? 0)-\(navigation.destinationCoordinate?.longitude ?? 0)"
        return NavigationRouteMap(
            coordinates: navigation.routeCoordinates,
            destination: navigation.destinationCoordinate,
            revision: revision
        )
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .strokeBorder(Theme.Palette.separator, lineWidth: 0.5)
        )
    }

    private func openInAmap() {
        guard let coordinate = navigation.destinationCoordinate else { return }
        NavigationApp.amap.open(NavigationDestination(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            name: navigation.destinationName
        ))
    }

    private func openAmapSearch(_ keyword: String) {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "iosamap://poi?sourceApplication=shitu&keywords=\(encoded)") else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - 后台说明

    private var backgroundCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("息屏可用", subtitle: "为什么这一版锁屏后还能导航")
                Text("旧版用 ReplayKit 截屏投屏，锁屏后系统不再产生画面，投屏自然中断。\n本版改为自己绘制画面：静音音频 + 后台定位让 App 持续运行，导航帧由渲染器实时生成，因此息屏后依旧可以推送到仪表。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)

                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(
                        navigation.isBackgroundMode ? "保活已开启" : (navigation.keepAliveError == nil ? "导航未开始" : "保活失败"),
                        color: navigation.isBackgroundMode ? Theme.Palette.success :
                            (navigation.keepAliveError == nil ? Theme.Palette.textSecondary : Theme.Palette.danger)
                    )
                    if env.ble.state.isConnected {
                        StatusPill("车辆已连接", color: Theme.Palette.success)
                    }
                }

                if let error = navigation.keepAliveError {
                    Text("保活失败：\(error)")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                }
            }
        }
    }

    // MARK: - Actions

    private func start(to completion: MKLocalSearchCompletion) async {
        isStarting = true
        errorText = nil
        defer { isStarting = false }

        let request = MKLocalSearch.Request(completion: completion)
        if let coordinate = navigation.currentCoordinate {
            request.region = MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.35)
            )
        }
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard let item = response.mapItems.first else {
                errorText = "没有找到该地点"
                return
            }
            if env.tft.isRunning {
                navigation.transport = TFTFrameTransport(controller: env.tft)
            } else if env.projection.isConnected,
               let port = UInt16(env.projection.port) {
                navigation.transport = TCPFrameTransport(host: env.projection.host, port: port)
            } else if env.ble.state.isReady, let pke = env.session.currentVehicle?.pkeCode {
                navigation.transport = BLEHUDTransport(ble: env.ble, pkeCode: pke)
            } else {
                navigation.transport = LoopbackTransport()
            }
            try await navigation.start(to: item)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// MKLocalSearchCompleter 的轻量封装。
final class SearchCompleter: NSObject, MKLocalSearchCompleterDelegate {

    var onUpdate: (([MKLocalSearchCompletion]) -> Void)?

    private let completer = MKLocalSearchCompleter()
    private var lastQuery = ""

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        // 默认给全国范围，收到定位后收紧到用户附近；
        // 之前写死上海，导致外地用户搜出来的都是上海/外地结果。
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 34.0, longitude: 108.0),
            span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 30)
        )
    }

    /// 用当前位置收紧搜索范围（约 35km 见方），结果会优先本地。
    func updateRegion(center: CLLocationCoordinate2D) {
        completer.region = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.35)
        )
        if !lastQuery.isEmpty {
            completer.queryFragment = lastQuery
        }
    }

    func update(query: String) {
        lastQuery = query
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            onUpdate?([])
            return
        }
        completer.queryFragment = query
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        onUpdate?(completer.results)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        onUpdate?([])
    }
}
