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

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if #available(iOS 17.0, *) {
                    VehicleMap17(coordinate: current, name: vehicleName)
                } else {
                    VehicleMap16(coordinate: current, name: vehicleName)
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
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current == nil ? "暂无定位" : "最近定位")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text(coordinateText)
                            .font(Theme.Font.mono)
                            .foregroundStyle(Theme.Palette.textSecondary)
                        if let updatedAt {
                            Text("更新于 \(updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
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
    }

    private var coordinateText: String {
        guard let current else { return "--" }
        return String(format: "%.6f, %.6f", current.latitude, current.longitude)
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
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .onAppear { focus(coordinate) }
        .onChange(of: coordinate) { _, value in focus(value) }
    }

    private func focus(_ coordinate: Coordinate?) {
        guard let coordinate else { return }
        position = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
        ))
    }
}

/// iOS 16 地图回落（SwiftUI 旧 Map 接口）。
private struct VehicleMap16: View {
    let coordinate: Coordinate?
    let name: String

    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 35.0, longitude: 118.0),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
    )

    var body: some View {
        Map(coordinateRegion: $region, annotationItems: points) { point in
            MapMarker(coordinate: point.coordinate, tint: UIColor(Theme.Palette.accent))
        }
        .onAppear { focus(coordinate) }
        .onChange(of: coordinate) { value in focus(value) }
    }

    private var points: [VehicleMapPoint] {
        guard let coordinate else { return [] }
        return [VehicleMapPoint(
            coordinate: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            title: name
        )]
    }

    private func focus(_ coordinate: Coordinate?) {
        guard let coordinate else { return }
        region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
        )
    }
}

private struct VehicleMapPoint: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    let title: String
}
