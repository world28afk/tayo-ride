import SwiftUI
import MapKit
import UIKit
import TayoCore

/// 车辆定位。
struct VehicleLocationView: View {
    @EnvironmentObject private var env: AppEnvironment
    let location: Coordinate?
    let vehicleName: String

    @State private var current: Coordinate?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var updatedAt: Date?
    @State private var navDestination: NavigationDestination?
    @StateObject private var locator = PhoneLocator()

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if #available(iOS 17.0, *) {
                    VehicleMap17(coordinate: current, phone: phoneOnMap, name: vehicleName)
                } else {
                    VehicleMap16(coordinate: current, phone: phoneOnMap, name: vehicleName)
                }

                if isLoading {
                    ProgressView()
                        .padding(Theme.Spacing.md)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.sm))
                }

                if current == nil && !isLoading {
                    VStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: "location.slash")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Text(errorText ?? "车辆未上报定位")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button("重新获取") { Task { await refresh() } }
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.accent)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            VStack(spacing: Theme.Spacing.sm) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Text(current == nil ? "暂无定位" : "最近定位")
                                .font(Theme.Font.headline)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            if let distanceText {
                                Text(distanceText)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.Palette.accent.opacity(0.15), in: Capsule())
                                    .foregroundStyle(Theme.Palette.accent)
                            }
                        }
                        Text(coordinateText)
                            .font(Theme.Font.mono)
                            .foregroundStyle(Theme.Palette.textSecondary)
                        if let updatedAt {
                            Text("更新于 \(updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        HStack(spacing: Theme.Spacing.xxs) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Theme.Palette.accent)
                            Text(phoneLocationText)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .padding(.top, 2)
                    }
                    Spacer()
                }

                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("导航到车", systemImage: "arrow.triangle.turn.up.right.circle") {
                        if let current {
                            navDestination = NavigationDestination(
                                latitude: current.latitude,
                                longitude: current.longitude,
                                name: vehicleName
                            )
                        }
                    }
                    .disabled(current == nil)
                    .opacity(current == nil ? 0.5 : 1)

                    SecondaryButton("鸣笛寻车", systemImage: "speaker.wave.2.fill") {
                        findCar()
                    }

                    SecondaryButton("刷新", systemImage: "arrow.clockwise") {
                        Task { await refresh() }
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .background(Theme.Palette.background)
        }
        .navigationTitle("寻车 / 车辆定位")
        .navigationBarTitleDisplayMode(.inline)
        .navigationAppChooser(destination: $navDestination)
        .task { await refresh() }
        .onAppear { locator.start() }
        .onDisappear { locator.stop() }
    }

    private var coordinateText: String {
        guard let current else { return "--" }
        return String(format: "%.6f, %.6f", current.latitude, current.longitude)
    }

    /// 手机位置在地图上的坐标。
    ///
    /// `CLLocationManager` 给的是 WGS-84，车辆定位是云端的 GCJ-02；
    /// 国内 Apple 地图按 GCJ-02 绘制，不转就会偏 500 米左右。
    private var phoneOnMap: Coordinate? {
        locator.coordinate.map(ChinaCoordinate.mapCoordinate)
    }

    /// 手机当前定位的文字说明。
    private var phoneLocationText: String {
        if locator.denied { return "手机定位权限未开启" }
        guard let phone = phoneOnMap else { return "正在获取手机位置…" }
        return String(format: "我的位置 %.6f, %.6f", phone.latitude, phone.longitude)
    }

    /// 手机与车辆之间的直线距离，两个点都在 GCJ-02 下计算。
    private var distanceText: String? {
        guard let current, let phone = phoneOnMap else { return nil }
        let here = CLLocation(latitude: phone.latitude, longitude: phone.longitude)
        let car = CLLocation(latitude: current.latitude, longitude: current.longitude)
        let meters = here.distance(from: car)
        guard meters.isFinite else { return nil }
        if meters < 1000 { return String(format: "距我 %.0f m", meters) }
        if meters < 10_000 { return String(format: "距我 %.1f km", meters / 1000) }
        return String(format: "距我 %.0f km", meters / 1000)
    }

    private func refresh() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            let snapshot = try await env.api.loadHomeSnapshot()
            guard let loc = snapshot.location else {
                current = nil
                errorText = "车辆最近没有上报经纬度"
                return
            }
            current = loc
            updatedAt = snapshot.telemetry.updateTime
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// 鸣笛寻车：优先 BLE（`*UChase,`）；未连接时走 4G 远控（`*UF,`）。
    private func findCar() {
        Task {
            if env.ble.state.isReady {
                let vehicle = env.session.currentVehicle
                var user = vehicle?.userCode ?? ""
                if user.isEmpty,
                   let json = try? await env.api.loadUserCenter() {
                    user = json.object("data")?.object("myCarData")?.string("userCode", "userID") ?? ""
                }
                let pke = vehicle?.pkeCode ?? ""
                let ts = Int(Date().timeIntervalSince1970)
                do {
                    try env.ble.sendAT("*UChase,\(user),\(pke),\(ts)")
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
}

/// iOS 17 地图。
@available(iOS 17.0, *)
private struct VehicleMap17: View {
    let coordinate: Coordinate?
    let phone: Coordinate?
    let name: String

    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position) {
            if let coordinate {
                Marker(name, coordinate: CLLocationCoordinate2D(
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude
                ))
                .tint(Theme.Palette.accent)
            }
            if let phone {
                Marker("我的位置", systemImage: "location.fill", coordinate: CLLocationCoordinate2D(
                    latitude: phone.latitude,
                    longitude: phone.longitude
                ))
                .tint(.blue)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .onAppear { focus() }
        .onChange(of: coordinate) { _, _ in focus() }
        .onChange(of: phone) { _, _ in focus() }
    }

    private func focus() {
        guard let region = fittedRegion(vehicle: coordinate, phone: phone) else { return }
        position = .region(region)
    }
}

/// iOS 16 地图回落（SwiftUI 旧 Map 接口）。
private struct VehicleMap16: View {
    let coordinate: Coordinate?
    let phone: Coordinate?
    let name: String

    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 35.0, longitude: 118.0),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    )

    var body: some View {
        Map(coordinateRegion: $region, annotationItems: points) { point in
            MapMarker(
                coordinate: point.coordinate,
                tint: point.isPhone ? .blue : Theme.Palette.accent
            )
        }
        .onAppear { focus() }
        .onChange(of: coordinate) { _ in focus() }
        .onChange(of: phone) { _ in focus() }
    }

    private var points: [VehicleMapPoint] {
        var points: [VehicleMapPoint] = []
        if let coordinate {
            points.append(VehicleMapPoint(
                coordinate: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
                title: name,
                isPhone: false
            ))
        }
        if let phone {
            points.append(VehicleMapPoint(
                coordinate: CLLocationCoordinate2D(latitude: phone.latitude, longitude: phone.longitude),
                title: "我的位置",
                isPhone: true
            ))
        }
        return points
    }

    private func focus() {
        guard let region = fittedRegion(vehicle: coordinate, phone: phone) else { return }
        self.region = region
    }
}

/// 同时框住车辆与手机；两点都有时留 60% 边距。
private func fittedRegion(vehicle: Coordinate?, phone: Coordinate?) -> MKCoordinateRegion? {
    switch (vehicle, phone) {
    case let (vehicle?, phone?):
        let center = CLLocationCoordinate2D(
            latitude: (vehicle.latitude + phone.latitude) / 2,
            longitude: (vehicle.longitude + phone.longitude) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max(abs(vehicle.latitude - phone.latitude) * 1.6, 0.004),
            longitudeDelta: max(abs(vehicle.longitude - phone.longitude) * 1.6, 0.004)
        )
        return MKCoordinateRegion(center: center, span: span)
    case let (vehicle?, nil):
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: vehicle.latitude, longitude: vehicle.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
        )
    case let (nil, phone?):
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: phone.latitude, longitude: phone.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
        )
    default:
        return nil
    }
}

private struct VehicleMapPoint: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    let title: String
    var isPhone = false
}

/// 手机当前位置：页面显示期间持续跟随。
@MainActor
final class PhoneLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var coordinate: Coordinate?
    @Published private(set) var denied = false

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            denied = false
            manager.startUpdatingLocation()
        default:
            denied = true
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.denied = false
                manager.startUpdatingLocation()
            case .denied, .restricted:
                self.denied = true
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coordinate = Coordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        Task { @MainActor [weak self] in
            self?.coordinate = coordinate
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
