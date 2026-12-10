import SwiftUI
import MapKit
import TayoCore

/// 历史轨迹：按日期查看，每一天里按「次」列出骑行。
///
/// `loadTracks` 返回的 `RideTrack` 已经按停车间隔切好段（见 `RideTrackBuilder`），
/// 这里直接消费这些段，不再按自然日二次分组。
struct TrackHistoryView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var pickerDay = Date()
    @State private var showDatePicker = false
    @State private var rides: [RideTrack] = []
    @State private var selected: RideTrack?
    @State private var isLoading = false
    @State private var errorText: String?
    /// 全量折线坐标；不做降采样，保证弯道顺滑。
    @State private var routeCoords: [CLLocationCoordinate2D] = []
    /// 每次换线递增，驱动地图重建。
    @State private var routeRevision = 0
    /// 按日期缓存，切换前后一天时不重复请求。
    @State private var cache: [Date: [RideTrack]] = [:]

    @State private var replayIndex = 0
    @State private var isReplaying = false
    @State private var replayTimer: Timer?

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 EEEE"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            dateBar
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

                        ForEach(rides) { ride in
                            Button {
                                select(ride)
                            } label: {
                                rideCard(ride)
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
                cache[calendar.startOfDay(for: selectedDay)] = nil
                await load(day: selectedDay)
            }
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("历史轨迹")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(day: selectedDay) }
        .onChange(of: selectedDay) { day in
            Task { await load(day: day) }
        }
        .onDisappear { stopReplay() }
        .sheet(isPresented: $showDatePicker) {
            datePickerSheet
        }
    }

    private var calendar: Calendar { Calendar.current }

    private var isToday: Bool {
        calendar.isDateInToday(selectedDay)
    }

    /// DatePicker 用 ClosedRange，给过去 10 年足够覆盖。
    private var earliestAllowedDay: Date {
        calendar.date(byAdding: .year, value: -10, to: Date()) ?? Date.distantPast
    }

    private var dateText: String {
        Self.dayFormatter.string(from: selectedDay)
    }

    // MARK: - 日期条

    private var dateBar: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button {
                shiftDay(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.Palette.surface, in: Circle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button {
                pickerDay = selectedDay
                showDatePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(size: 13, weight: .semibold))
                    Text(dateText)
                        .font(Theme.Font.headline)
                }
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 9)
                .background(Theme.Palette.surface, in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button {
                shiftDay(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isToday ? Theme.Palette.textSecondary.opacity(0.35) : Theme.Palette.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.Palette.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(isToday)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var datePickerSheet: some View {
        NavigationStack {
            DatePicker(
                "选择日期",
                selection: $pickerDay,
                in: earliestAllowedDay...Date(),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .padding()
            .navigationTitle("选择日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showDatePicker = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        selectedDay = calendar.startOfDay(for: pickerDay)
                        showDatePicker = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func shiftDay(_ delta: Int) {
        guard let target = calendar.date(byAdding: .day, value: delta, to: selectedDay) else { return }
        let start = calendar.startOfDay(for: target)
        if start > calendar.startOfDay(for: Date()) { return }
        selectedDay = start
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
                Text(errorText ?? "该日期没有轨迹")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    // MARK: - 列表

    /// 平均时速 = 本段里程 / 本段总时长（含停车）。
    private func averageSpeedText(_ ride: RideTrack) -> String {
        let seconds = ride.endTime.timeIntervalSince(ride.startTime)
        guard seconds > 0, ride.distanceKm > 0 else { return "--" }
        let kmh = ride.distanceKm / (seconds / 3600)
        return String(format: "%.1f", kmh)
    }

    /// 最高时速取本段所有轨迹点的最大值。
    private func maxSpeedText(_ ride: RideTrack) -> String {
        guard let maxSpeed = ride.points.compactMap(\.speedKmh).max() else { return "--" }
        return String(format: "%.1f", maxSpeed)
    }

    /// 云端轨迹没有车身 IMU 倾角；这里用 GPS 航向变化率估算。
    private func leanText(_ ride: RideTrack) -> String {
        guard let lean = RideTrackBuilder.estimatedMaxLeanAngle(ride.points) else { return "--" }
        return String(format: "%.0f°", lean)
    }

    private func rideCard(_ ride: RideTrack) -> some View {
        let isSelected = selected?.id == ride.id
        let duration = max(0, Int(ride.endTime.timeIntervalSince(ride.startTime) / 60))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(ride.startTime.formatted(date: .omitted, time: .shortened)) - \(ride.endTime.formatted(date: .omitted, time: .shortened))")
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Spacer()
                Text(String(format: "%.1f km", ride.distanceKm))
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.accent)
            }
            HStack(spacing: Theme.Spacing.sm) {
                Text("耗时 \(duration) 分钟")
                Text("· 均速 \(averageSpeedText(ride)) km/h")
            }
            .font(Theme.Font.caption)
            .foregroundStyle(Theme.Palette.textSecondary)
            HStack(spacing: Theme.Spacing.sm) {
                Text("最高 \(maxSpeedText(ride)) km/h")
                Text("· \(ride.points.count) 点")
            }
            .font(Theme.Font.caption)
            .foregroundStyle(Theme.Palette.textSecondary)
            Text("最大倾角 \(leanText(ride))（估算）")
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

    private func load(day: Date) async {
        guard let vehicle = env.session.currentVehicle else { return }
        let key = calendar.startOfDay(for: day)
        if let cached = cache[key] {
            apply(cached)
            return
        }
        isLoading = true
        errorText = nil
        // 先清空旧日期，避免加载新日期时地图还显示上一天的线。
        apply([])
        defer { isLoading = false }
        do {
            let loaded = try await env.api.loadTracks(pkeCode: vehicle.pkeCode, day: key)
            // 是一次骑行，就必须至少有两个点和一点位移；过滤停车后的单点心跳。
            let meaningful = loaded
                .filter { $0.points.count >= 2 && $0.distanceKm > 0 }
                .sorted { $0.startTime < $1.startTime }
            cache[key] = meaningful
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
