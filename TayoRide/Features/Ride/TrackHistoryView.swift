import SwiftUI
import MapKit
import TayoCore

/// 历史轨迹：MKMapView + 折线 + 回放 + 按天列表。
///
/// 之前用 SwiftUI `Map` + `List` 时，上千个轨迹点会让整页反复重算、滚动掉帧。
/// 这里把地图交给 UIKit 的 `MKMapView`（只在地点变化时重建一次折线），
/// 列表改成 `ScrollView + LazyVStack`，滚动与回放都保持顺滑。
struct TrackHistoryView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var days = 1
    @State private var tracks: [RideTrack] = []
    @State private var segments: [DaySegment] = []
    @State private var selected: DaySegment?
    @State private var isLoading = false
    @State private var errorText: String?
    /// 全量折线坐标；不做降采样，保证弯道顺滑。
    @State private var routeCoords: [CLLocationCoordinate2D] = []
    /// 每次换线递增，驱动地图重建。
    @State private var routeRevision = 0
    /// 按天缓存，切换时间段时不重复请求。
    @State private var cache: [Int: [DaySegment]] = [:]

    @State private var replayIndex = 0
    @State private var isReplaying = false
    @State private var replayTimer: Timer?

    struct DaySegment: Identifiable, Equatable, Sendable {
        let id: String
        let date: Date
        let points: [TrackPoint]
        let distanceKm: Double

        var startTime: Date? { points.first?.timestamp }
        var endTime: Date? { points.last?.timestamp }
        var durationMinutes: Int {
            guard let s = startTime, let e = endTime else { return 0 }
            return max(0, Int(e.timeIntervalSince(s) / 60))
        }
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

            routeMap

            ScrollView {
                LazyVStack(spacing: Theme.Spacing.sm) {
                    if !segments.isEmpty {
                        HStack {
                            Text("轨迹列表")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                            Spacer()
                            Text("\(segments.count) 天")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .padding(.horizontal, Theme.Spacing.md)

                        ForEach(segments) { segment in
                            Button {
                                select(segment)
                            } label: {
                                segmentCard(segment)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, Theme.Spacing.md)
                        }
                    }
                }
                .padding(.vertical, Theme.Spacing.sm)
                .padding(.bottom, Theme.Spacing.xxl)
            }
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("历史轨迹")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { stopReplay() }
    }

    // MARK: - 地图

    private var routeMap: some View {
        TrackRouteMap(
            coords: routeCoords,
            revision: routeRevision,
            replayCoordinate: replayCoordinate
        )
        .frame(height: 300)
        .overlay(alignment: .bottomTrailing) {
            Button {
                toggleReplay()
            } label: {
                Label(isReplaying ? "暂停回放" : "轨迹回放",
                      systemImage: isReplaying ? "pause.fill" : "play.fill")
                    .font(Theme.Font.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.Palette.accent, in: Capsule())
                    .foregroundStyle(Theme.Palette.onAccent)
            }
            .buttonStyle(.plain)
            .padding(Theme.Spacing.sm)
            .disabled(routeCoords.count < 2)
        }
        .overlay {
            if isLoading && segments.isEmpty {
                ProgressView()
            } else if !isLoading && routeCoords.isEmpty {
                Text(errorText ?? "该时间段没有轨迹")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    // MARK: - 列表

    private func segmentCard(_ segment: DaySegment) -> some View {
        let isSelected = selected?.id == segment.id
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(segment.date.formatted(date: .abbreviated, time: .omitted))
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Spacer()
                Text(String(format: "%.1f km", segment.distanceKm))
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.accent)
            }
            HStack(spacing: Theme.Spacing.sm) {
                if let start = segment.startTime, let end = segment.endTime {
                    Text("\(start.formatted(date: .omitted, time: .shortened)) - \(end.formatted(date: .omitted, time: .shortened))")
                }
                Text("· \(segment.durationMinutes) 分钟")
                Text("· \(segment.points.count) 点")
            }
            .font(Theme.Font.caption)
            .foregroundStyle(Theme.Palette.textSecondary)
        }
        .padding(Theme.Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? Theme.Palette.surfaceSecondary : Theme.Palette.surface,
            in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .stroke(isSelected ? Theme.Palette.accent.opacity(0.5) : .clear, lineWidth: 1)
        )
    }

    // MARK: - 回放

    private var replayCoordinate: CLLocationCoordinate2D? {
        guard replayIndex >= 0, replayIndex < routeCoords.count else { return nil }
        return routeCoords[replayIndex]
    }

    private func toggleReplay() {
        isReplaying ? stopReplay() : startReplay()
    }

    private func startReplay() {
        guard routeCoords.count >= 2 else { return }
        replayTimer?.invalidate()
        replayIndex = 0
        isReplaying = true
        let step = max(1, routeCoords.count / 240)
        replayTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
            Task { @MainActor in
                guard isReplaying else { return }
                if replayIndex + step < routeCoords.count {
                    replayIndex += step
                } else {
                    replayIndex = routeCoords.count - 1
                    stopReplay(keepMarker: true)
                }
            }
        }
    }

    private func stopReplay(keepMarker: Bool = false) {
        replayTimer?.invalidate()
        replayTimer = nil
        isReplaying = false
        if !keepMarker { replayIndex = 0 }
    }

    // MARK: - 数据

    private func select(_ segment: DaySegment) {
        selected = segment
        stopReplay()
        applyRoute(segment.points)
    }

    private func applyRoute(_ points: [TrackPoint]) {
        routeCoords = points.map {
            CLLocationCoordinate2D(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        routeRevision += 1
    }

    private func load() async {
        guard let vehicle = env.session.currentVehicle else { return }
        if let cached = cache[days], !cached.isEmpty {
            apply(cached)
            return
        }
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            let loaded = try await env.api.loadTracks(pkeCode: vehicle.pkeCode, days: days)
            tracks = loaded
            let all = loaded.flatMap(\.points)
            let grouped = await Task.detached(priority: .userInitiated) {
                Self.group(all)
            }.value
            cache[days] = grouped
            apply(grouped)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func apply(_ grouped: [DaySegment]) {
        segments = grouped
        selected = grouped.first
        stopReplay()
        applyRoute(grouped.first?.points ?? [])
    }

    /// 按自然日切分轨迹点，并计算每段距离。
    static func group(_ points: [TrackPoint]) -> [DaySegment] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: points) { calendar.startOfDay(for: $0.timestamp) }
        return grouped.keys.sorted(by: >).compactMap { day in
            guard let list = grouped[day]?.sorted(by: { $0.timestamp < $1.timestamp }), !list.isEmpty else {
                return nil
            }
            var distance: Double = 0
            for i in 1..<list.count {
                distance += APIService.haversine(
                    CLLocationCoordinate2D(latitude: list[i - 1].coordinate.latitude, longitude: list[i - 1].coordinate.longitude),
                    CLLocationCoordinate2D(latitude: list[i].coordinate.latitude, longitude: list[i].coordinate.longitude)
                )
            }
            return DaySegment(
                id: "\(day.timeIntervalSince1970)",
                date: day,
                points: list,
                distanceKm: distance
            )
        }
    }
}

// MARK: - MKMapView 封装

/// 只负责画一条折线 + 起终点 + 回放点。
/// 折线只在 `revision` 变化时重建，回放时只移动一个 annotation。
struct TrackRouteMap: UIViewRepresentable {
    let coords: [CLLocationCoordinate2D]
    let revision: Int
    let replayCoordinate: CLLocationCoordinate2D?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.isPitchEnabled = false
        map.isRotateEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = MKStandardMapConfiguration(
            elevationStyle: .flat,
            emphasisStyle: .default
        )
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.revision != revision {
            coordinator.revision = revision
            coordinator.rebuild(map: map, coords: coords)
        }
        coordinator.updateReplay(map: map, coordinate: replayCoordinate)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var revision = -1
        private var start: MKPointAnnotation?
        private var end: MKPointAnnotation?
        private var replay: MKPointAnnotation?

        func rebuild(map: MKMapView, coords: [CLLocationCoordinate2D]) {
            map.removeOverlays(map.overlays)
            map.removeAnnotations(map.annotations)
            start = nil
            end = nil
            replay = nil

            guard coords.count >= 2 else {
                if let only = coords.first {
                    map.setRegion(
                        MKCoordinateRegion(
                            center: only,
                            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                        ),
                        animated: false
                    )
                }
                return
            }

            let line = MKPolyline(coordinates: coords, count: coords.count)
            map.addOverlay(line)

            let s = MKPointAnnotation()
            s.coordinate = coords[0]
            s.title = "起点"
            let e = MKPointAnnotation()
            e.coordinate = coords[coords.count - 1]
            e.title = "终点"
            start = s
            end = e
            map.addAnnotations([s, e])

            map.setVisibleMapRect(
                line.boundingMapRect,
                edgePadding: UIEdgeInsets(top: 48, left: 32, bottom: 48, right: 32),
                animated: true
            )
        }

        func updateReplay(map: MKMapView, coordinate: CLLocationCoordinate2D?) {
            guard let coordinate else {
                if let replay {
                    map.removeAnnotation(replay)
                    self.replay = nil
                }
                return
            }
            if let replay {
                replay.coordinate = coordinate
            } else {
                let marker = MKPointAnnotation()
                marker.coordinate = coordinate
                marker.title = "回放"
                replay = marker
                map.addAnnotation(marker)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = UIColor(Theme.Palette.accent)
            renderer.lineWidth = 4
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard !(annotation is MKUserLocation) else { return nil }
            let identifier = "track-pin"
            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView)
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            view.annotation = annotation
            view.canShowCallout = false
            view.animatesWhenAdded = false

            if annotation === start {
                view.markerTintColor = UIColor(Theme.Palette.success)
                view.glyphImage = UIImage(systemName: "flag.fill")
            } else if annotation === end {
                view.markerTintColor = UIColor(Theme.Palette.danger)
                view.glyphImage = UIImage(systemName: "flag.checkered")
            } else {
                view.markerTintColor = UIColor(Theme.Palette.accent)
                view.glyphImage = UIImage(systemName: "location.fill")
            }
            return view
        }
    }
}
