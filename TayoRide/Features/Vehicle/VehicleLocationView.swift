import SwiftUI
import MapKit
import TayoCore

/// 车辆定位。
struct VehicleLocationView: View {
    @EnvironmentObject private var env: AppEnvironment
    let location: Coordinate?
    let vehicleName: String

    @State private var position: MapCameraPosition
    @State private var current: Coordinate?

    init(location: Coordinate?, vehicleName: String) {
        self.location = location
        self.vehicleName = vehicleName
        let coord = location.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            ?? CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        _position = State(initialValue: .region(MKCoordinateRegion(
            center: coord,
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        )))
        _current = State(initialValue: location)
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $position) {
                if let current {
                    Marker(vehicleName, coordinate: CLLocationCoordinate2D(
                        latitude: current.latitude,
                        longitude: current.longitude
                    ))
                    .tint(Theme.Palette.accent)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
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
                    }
                    Spacer()
                    if let updated = env.session.currentVehicle?.firmwareVersion {
                        Text(updated)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }

                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("导航到这里", systemImage: "arrow.triangle.turn.up.right.circle") {
                        openInMaps()
                    }
                    SecondaryButton("刷新", systemImage: "arrow.clockwise") {
                        Task { await refresh() }
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .background(Theme.Palette.background)
        }
        .navigationTitle("车辆定位")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
    }

    private var coordinateText: String {
        guard let current else { return "--" }
        return String(format: "%.6f, %.6f", current.latitude, current.longitude)
    }

    private func refresh() async {
        guard let snapshot = try? await env.api.loadHomeSnapshot(), let loc = snapshot.location else { return }
        current = loc
        position = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude),
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        ))
    }

    private func openInMaps() {
        guard let current else { return }
        let placemark = MKPlacemark(coordinate: CLLocationCoordinate2D(
            latitude: current.latitude,
            longitude: current.longitude
        ))
        let item = MKMapItem(placemark: placemark)
        item.name = vehicleName
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
