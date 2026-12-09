import SwiftUI
import MapKit
import TayoCore

/// 历史轨迹：按「次」列出每一次骑行，而不是把一天的点揉成一条轨迹。
///
/// `loadTracks` 返回的 `RideTrack` 已经按停车间隔切好段（见 `RideTrackBuilder`），
/// 这里直接消费这些段，不再按自然日二次分组。
struct TrackHistoryView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var days = 1
    @State private var rides: [RideTrack] = []
    @State private var selected: RideTrack?
    @State private var isLoading = false
    @State private var errorText: String?
    /// 全量折线坐标；不做降采样，保证弯道顺滑。
    @State private var routeCoords: [CLLocationCoordinate2D] = []
    /// 每次换线递增，驱动地图重建。
    @State private var routeRevision = 0
    /// 按时间段缓存，切换时不重复请求。
    @State private var cache: [Int: [RideTrack]] = [:]

    @State private var replayIndex = 0
    @State private var isReplaying = false
    @State private var replayTimer: Timer?

    var body: some View {
        VStack(spacing: 0) {
            Picker("范围", selection: $days) {
                Text("今天").tag(1)
                Text("近 3 天").tag(3)
                Text("近 7 天").tag(7)
            }
            .pickerStyle(.segmented)
            .padding(Theme.Spacing.md)
            .onChange(of: days) { _ in Task { await load() } }

            routeMap

            ScrollView {
                LazyVStack(spacing: Theme.Spacing.sm) {
                    if !rides.isEmpty {
                        HStack {
                            Text("骑行记录")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                            Spacer()
                            Text("\(rides.count) 次")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        .padding(.horizontal, Theme.Spacing.md)

                        ForEach(Array(rides.enumerated()), id: \.element.id) { index, ride in
                            Button {
                                select(ride)
                            } label: {
                                rideCard(ride, index: index)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, Theme.Spacing.md)
                        }
                    }
                }
                .padding(.vertical, Theme.Spacing.sm)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .refreshable {
                cache[days] = nil
                await load()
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
            if isLoading && rides.isEmpty {
                ProgressView()
            } else if !isLoading && routeCoords.isEmpty {
                Text(errorText ?? "该时间段没有轨迹")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    // MARK: - 列表

    private func rideCard(_ ride: RideTrack, index: Int) -> some View {
        let isSelected = selected?.id == ride.id
        let duration = max(0, Int(ride.endTime.timeIntervalSince(ride.startTime) / 60))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(ride.startTime.formatted(date: .abbreviated, time: .shortened))
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text("第 \(rides.count - index) 次")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer()
                Text(String(format: "%.1f km", ride.distanceKm))
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.accent)
            }
            HStack(spacing: Theme.Spacing.sm) {
                Text("\(ride.startTime.formatted(date: .omitted, time: .shortened)) - \(ride.endTime.formatted(date: .omitted, time: .shortened))")
                Text("· \(duration) 分钟")
                Text("· \(ride.points.count) 点")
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

    private func select(_ ride: RideTrack) {
        selected = ride
        stopReplay()
        applyRoute(ride.points)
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
            // 是一次骑行，就必须至少有两个点和一点位移；过滤停车后的单点心跳。
            let meaningful = loaded
                .filter { $0.points.count >= 2 && $0.distanceKm > 0 }
                .sorted { $0.startTime > $1.startTime }
            cache[days] = meaningful
            apply(meaningful)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func apply(_ list: [RideTrack]) {
        rides = list
        selected = list.first
        stopReplay()
        applyRoute(list.first?.points ?? [])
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
