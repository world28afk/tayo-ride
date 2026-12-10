import SwiftUI
import MapKit
import UIKit
import CoreLocation
import TayoCore

/// 服务网点：内置列表，不再跳转网页。
///
/// 云端接口在商城域名下：
/// `POST /ma/sh/DRPShopComments/nearestShops/{page}/{size}`
/// body 需要当前经纬度。
struct ServiceStoresView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var locator = StoreLocator()

    @State private var shops: [ServiceShop] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var selected: ServiceShop?
    @State private var cityFallback = ""
    @State private var navDestination: NavigationDestination?

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                locationCard
                if let errorText {
                    Card {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
                if isLoading {
                    ProgressView().padding(.top, 30)
                } else if shops.isEmpty {
                    Card {
                        EmptyStateView(
                            systemImage: "building.2",
                            title: "没有找到附近网点",
                            message: "允许定位后会自动查询最近的门店；也可以手动刷新。"
                        )
                    }
                } else {
                    mapCard
                    ForEach(shops) { shop in
                        shopCard(shop)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("服务网点")
        .navigationBarTitleDisplayMode(.inline)
        .navigationAppChooser(destination: $navDestination)
        .refreshable { await load() }
        .task {
            locator.request()
            await locator.waitForLocation()
            await load()
        }
    }

    private var locationCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("当前位置", subtitle: locator.statusText)
                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("重新定位", systemImage: "location.fill") {
                        Task {
                            locator.request()
                            await locator.waitForLocation()
                            await load()
                        }
                    }
                    SecondaryButton("刷新", systemImage: "arrow.clockwise") {
                        Task { await load() }
                    }
                }
                TextField("定位不可用时手动输入城市（如 临沂）", text: $cityFallback)
                    .font(Theme.Font.caption)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(8)
                    .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
            }
        }
    }

    /// 手机位置（GCJ-02）：国内地图与云端门店用的是同一套坐标。
    private var currentOnMap: Coordinate? {
        guard let coordinate = locator.coordinate else { return nil }
        return ChinaCoordinate.mapCoordinate(Coordinate(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        ))
    }

    private var mapCard: some View {
        Card(padding: 0) {
            Group {
                if #available(iOS 17.0, *) {
                    Map(initialPosition: .region(region)) {
                        ForEach(shops) { shop in
                            if let coordinate = shop.coordinate {
                                Marker(shop.name, coordinate: CLLocationCoordinate2D(
                                    latitude: coordinate.latitude,
                                    longitude: coordinate.longitude
                                ))
                            }
                        }
                        if let current = currentOnMap {
                            Marker("我", systemImage: "location.fill", coordinate: CLLocationCoordinate2D(
                                latitude: current.latitude,
                                longitude: current.longitude
                            ))
                            .tint(Theme.Palette.accent)
                        }
                    }
                } else {
                    Map(coordinateRegion: .constant(region), annotationItems: mapPoints) { point in
                        MapMarker(
                            coordinate: point.coordinate,
                            tint: point.isCurrent ? Theme.Palette.accent : nil
                        )
                    }
                }
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
    }

    /// iOS 16 地图回落：网点 + 当前位置。
    private var mapPoints: [StoreMapPoint] {
        var points = shops.compactMap { shop -> StoreMapPoint? in
            guard let coordinate = shop.coordinate else { return nil }
            return StoreMapPoint(
                id: shop.id,
                coordinate: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
                isCurrent: false
            )
        }
        if let current = currentOnMap {
            points.append(StoreMapPoint(
                id: "me",
                coordinate: CLLocationCoordinate2D(latitude: current.latitude, longitude: current.longitude),
                isCurrent: true
            ))
        }
        return points
    }

    private var region: MKCoordinateRegion {
        let points = shops.compactMap(\.coordinate)
        if let first = points.first {
            let lats = points.map(\.latitude)
            let lons = points.map(\.longitude)
            let center = CLLocationCoordinate2D(
                latitude: (lats.min()! + lats.max()!) / 2,
                longitude: (lons.min()! + lons.max()!) / 2
            )
            let span = MKCoordinateSpan(
                latitudeDelta: max(0.02, (lats.max()! - lats.min()!) * 1.4),
                longitudeDelta: max(0.02, (lons.max()! - lons.min()!) * 1.4)
            )
            return MKCoordinateRegion(center: center, span: span)
        }
        if let current = currentOnMap {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: current.latitude, longitude: current.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            )
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 35.104, longitude: 118.356),
            span: MKCoordinateSpan(latitudeDelta: 0.2, longitudeDelta: 0.2)
        )
    }

    private func shopCard(_ shop: ServiceShop) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(shop.name)
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Spacer()
                    if let star = shop.star, star > 0 {
                        Label(String(format: "%.1f", star), systemImage: "star.fill")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.warning)
                    }
                }
                if !shop.address.isEmpty {
                    Text(shop.address)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                if let hours = shop.displayHours {
                    Text("营业时间 \(hours)")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                HStack(spacing: Theme.Spacing.sm) {
                    if let phone = shop.phone, !phone.isEmpty {
                        Button {
                            if let url = URL(string: "tel://\(phone)") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("电话", systemImage: "phone.fill")
                                .font(Theme.Font.caption)
                        }
                        .buttonStyle(.bordered)
                    }
                    Button {
                        UIPasteboard.general.string = shop.address
                        env.toast = "地址已复制"
                    } label: {
                        Label("复制地址", systemImage: "doc.on.doc")
                            .font(Theme.Font.caption)
                    }
                    .buttonStyle(.bordered)
                    if let coordinate = shop.coordinate {
                        Button {
                            navDestination = NavigationDestination(
                                latitude: coordinate.latitude,
                                longitude: coordinate.longitude,
                                name: shop.name
                            )
                        } label: {
                            Label("导航", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(Theme.Font.caption)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        guard let coordinate = currentOnMap else {
            errorText = "还没有拿到定位，请允许定位权限后重试。"
            return
        }
        do {
            shops = try await env.api.loadNearestShops(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            if shops.isEmpty {
                errorText = "附近没有返回门店，可尝试扩大范围或联系客服。"
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// 轻量定位封装：只取一次当前位置。
@MainActor
final class StoreLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var coordinate: CLLocationCoordinate2D?
    @Published private(set) var statusText = "未定位"

    private let manager = CLLocationManager()
    private var continuations: [CheckedContinuation<Void, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
            statusText = "定位中…"
        default:
            statusText = "定位权限未开启"
        }
    }

    func waitForLocation() async {
        if coordinate != nil { return }
        await withCheckedContinuation { continuation in
            continuations.append(continuation)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                self.flush()
            }
        }
    }

    private func flush() {
        let pending = continuations
        continuations.removeAll()
        pending.forEach { $0.resume() }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
                self.statusText = "定位中…"
            } else if status == .denied {
                self.statusText = "定位权限未开启"
                self.flush()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coordinate = location.coordinate
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.coordinate = coordinate
            self.statusText = String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude)
            self.flush()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.statusText = "定位失败"
            self?.flush()
        }
    }
}

/// iOS 16 地图回落用的网点坐标点。
private struct StoreMapPoint: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let isCurrent: Bool
}
