import SwiftUI
import MapKit
import TayoCore

/// 历史轨迹：按时间范围拉取点位，绘制路线。
struct TrackHistoryView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var days = 1
    @State private var tracks: [RideTrack] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var position: MapCameraPosition = .automatic

    private var points: [CLLocationCoordinate2D] {
        tracks.first?.points.map {
            CLLocationCoordinate2D(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        } ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("范围", selection: $days) {
                Text("今天").tag(1)
                Text("近 3 天").tag(3)
                Text("近 7 天").tag(7)
            }
            .pickerStyle(.segmented)
            .padding(Theme.Spacing.md)
            .onChange(of: days) { _, _ in Task { await load() } }

            Map(position: $position) {
                if points.count >= 2 {
                    MapPolyline(coordinates: points)
                        .stroke(Theme.Palette.accent, lineWidth: 4)
                }
                if let first = points.first {
                    Marker("起点", coordinate: first).tint(Theme.Palette.success)
                }
                if let last = points.last {
                    Marker("终点", coordinate: last).tint(Theme.Palette.danger)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(maxHeight: .infinity)
            .overlay {
                if isLoading && tracks.isEmpty {
                    ProgressView()
                }
                if !isLoading && points.isEmpty {
                    Text(errorText ?? "该时间段没有轨迹")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }

            if let track = tracks.first {
                HStack {
                    StatTile("里程", value: String(format: "%.1f", track.distanceKm), unit: "km", systemImage: "road.lanes")
                    Divider().frame(height: 40)
                    StatTile("时长", value: durationText(track), unit: "", systemImage: "clock")
                    Divider().frame(height: 40)
                    StatTile("平均速度", value: String(format: "%.0f", averageSpeed(track)), unit: "km/h", systemImage: "speedometer")
                }
                .padding(Theme.Spacing.md)
                .background(Theme.Palette.surface)
            }
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("历史轨迹")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func durationText(_ track: RideTrack) -> String {
        let minutes = max(0, Int(track.endTime.timeIntervalSince(track.startTime) / 60))
        return minutes >= 60 ? "\(minutes / 60)h\(minutes % 60)m" : "\(minutes)m"
    }

    private func averageSpeed(_ track: RideTrack) -> Double {
        let hours = track.endTime.timeIntervalSince(track.startTime) / 3600
        guard hours > 0 else { return 0 }
        return track.distanceKm / hours
    }

    private func load() async {
        guard let vehicle = env.session.currentVehicle else { return }
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            tracks = try await env.api.loadTracks(pkeCode: vehicle.pkeCode, days: days)
            if let first = points.first {
                position = .region(MKCoordinateRegion(
                    center: first,
                    span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
                ))
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}
