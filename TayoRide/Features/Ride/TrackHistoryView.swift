import SwiftUI
import MapKit
import TayoCore

/// 历史轨迹：地图 + 按天分段列表。
struct TrackHistoryView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var days = 1
    @State private var tracks: [RideTrack] = []
    @State private var segments: [DaySegment] = []
    @State private var selected: DaySegment?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var position: MapCameraPosition = .automatic
    /// 预先降采样好的折线，避免每次 body 重新计算上千个点。
    @State private var routeCoords: [CLLocationCoordinate2D] = []
    /// 按天缓存，切换时间段时不重复请求。
    @State private var cache: [Int: [DaySegment]] = [:]
    /// 轨迹回放：当前点下标与计时器。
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

    private var shownPoints: [CLLocationCoordinate2D] { routeCoords }

    /// 轨迹点可能上千个，绘制前降采样，避免地图卡顿。
    static func sampled(_ coords: [CLLocationCoordinate2D], limit: Int = 80) -> [CLLocationCoordinate2D] {
        guard coords.count > limit, limit > 1 else { return coords }
        let step = Double(coords.count - 1) / Double(limit - 1)
        return (0..<limit).map { coords[Int((Double($0) * step).rounded())] }
    }

    /// 只在地图需要时更新折线。
    private func updateRoute(_ points: [TrackPoint]) {
        stopReplay()
        let coords = points.map {
            CLLocationCoordinate2D(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        routeCoords = Self.sampled(coords)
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
                if shownPoints.count >= 2 {
                    MapPolyline(coordinates: shownPoints)
                        .stroke(Theme.Palette.accent, lineWidth: 4)
                }
                if let first = shownPoints.first {
                    Marker("起点", coordinate: first).tint(Theme.Palette.success)
                }
                if let last = shownPoints.last {
                    Marker("终点", coordinate: last).tint(Theme.Palette.danger)
                }
                if isReplaying, let coord = replayCoordinate {
                    Annotation("回放", coordinate: coord) {
                        Circle()
                            .fill(Theme.Palette.accent)
                            .frame(width: 16, height: 16)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .shadow(radius: 3)
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false))
            .frame(height: 260)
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
                if isLoading && tracks.isEmpty {
                    ProgressView()
                }
                if !isLoading && shownPoints.isEmpty {
                    Text(errorText ?? "该时间段没有轨迹")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }

            List {
                if !segments.isEmpty {
                    Section("轨迹列表") {
                        ForEach(segments) { segment in
                            Button {
                                selected = segment
                                updateRoute(segment.points)
                                focus(segment)
                            } label: {
                                segmentRow(segment)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(
                                selected?.id == segment.id ? Theme.Palette.surfaceSecondary : Theme.Palette.surface
                            )
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.Palette.background)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("历史轨迹")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { stopReplay() }
    }

    private func segmentRow(_ segment: DaySegment) -> some View {
        VStack(alignment: .leading, spacing: 4) {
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
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Text("· \(segment.durationMinutes) 分钟")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text("· \(segment.points.count) 个点")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func focus(_ segment: DaySegment) {
        let points = Self.sampled(segment.points.map {
            CLLocationCoordinate2D(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        })
        guard !points.isEmpty else { return }
        let lats = points.map(\.latitude)
        let lons = points.map(\.longitude)
        let center = CLLocationCoordinate2D(
            latitude: (lats.min()! + lats.max()!) / 2,
            longitude: (lons.min()! + lons.max()!) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.008, (lats.max()! - lats.min()!) * 1.5),
            longitudeDelta: max(0.008, (lons.max()! - lons.min()!) * 1.5)
        )
        position = .region(MKCoordinateRegion(center: center, span: span))
    }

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
        replayTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { _ in
            Task { @MainActor in
                guard isReplaying else { return }
                if replayIndex + 1 < routeCoords.count {
                    replayIndex += 1
                } else {
                    stopReplay()
                }
            }
        }
    }

    private func stopReplay() {
        replayTimer?.invalidate()
        replayTimer = nil
        isReplaying = false
        replayIndex = 0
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
            // 分组与里程计算放到后台，避免上千个点阻塞主线程。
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
        updateRoute(grouped.first?.points ?? [])
        if let first = grouped.first {
            focus(first)
        }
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
