import Foundation
import Combine
import MapKit
import AVFoundation
import UIKit

/// 导航会话：路线规划 → 定位跟随 → 语音播报 → 渲染投屏帧。
///
/// 与原版最大的区别：不依赖 ReplayKit 截屏，锁屏后依然由本会话自己绘制画面，
/// 因此息屏导航可以持续工作。
@MainActor
public final class NavigationSession: NSObject, ObservableObject {

    public enum SessionError: LocalizedError {
        case locationDenied
        case locationPending
        case routeNotFound
        case alreadyRunning

        public var errorDescription: String? {
            switch self {
            case .locationDenied: return "需要定位权限才能导航，请到设置中开启"
            case .locationPending: return "已请求定位权限，允许后请再次点击开始导航"
            case .routeNotFound: return "没有找到可用路线"
            case .alreadyRunning: return "导航已在进行中"
            }
        }
    }

    @Published public private(set) var isActive = false
    @Published public private(set) var update = NavigationUpdate()
    @Published public private(set) var destinationName = ""
    @Published public private(set) var routeDistance: Double = 0
    @Published public private(set) var routeProvider = "系统地图"
    @Published public private(set) var routeNote: String?
    @Published public private(set) var previewFrame: CGImage?
    @Published public private(set) var errorText: String?
    @Published public private(set) var isBackgroundMode = false
    @Published public private(set) var keepAliveError: String?
    /// 当前路线 / 当前位置 / 终点，供页面画地图。
    @Published public private(set) var routeCoordinates: [CLLocationCoordinate2D] = []
    @Published public private(set) var currentCoordinate: CLLocationCoordinate2D?
    @Published public private(set) var destinationCoordinate: CLLocationCoordinate2D?
    /// 定位回调：用来把搜索区域收敛到用户附近。
    public var onLocationUpdate: ((CLLocationCoordinate2D) -> Void)?

    public var transport: ProjectionTransport?
    /// 手机画面投屏的传输层（与导航投屏相互独立）。
    public var mirrorTransport: ProjectionTransport?
    /// 是否开启语音播报。
    public var voiceEnabled = true
    /// 是否在后台持续渲染（息屏导航）。
    public var backgroundProjection = true
    /// 当前车辆车牌，供高德摩托车算路使用。
    public var vehiclePlate: String?

    private let locationManager = CLLocationManager()
    private let keepAlive = BackgroundKeepAlive()
    private let speech = AVSpeechSynthesizer()

    private var route: MKRoute?
    private var routeStepEnds: [CLLocationCoordinate2D] = []
    private var stepManeuvers: [Maneuver] = []
    private var stepInstructions: [String] = []
    private var currentStepIndex = 0
    private var spokenThresholds: Set<Int> = []
    private var renderTimer: Timer?
    private var lastSpeed: Double?

    public override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
        locationManager.distanceFilter = 5
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true
    }

    // MARK: - 开始 / 结束

    /// 提前请求定位权限（进入导航页时调用）。
    public func requestLocationPermission() {
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestAlwaysAuthorization()
        } else if locationManager.authorizationStatus == .authorizedAlways
                    || locationManager.authorizationStatus == .authorizedWhenInUse {
            locationManager.requestLocation()
        }
    }

    public func start(to destination: MKMapItem) async throws {
        guard !isActive else { throw SessionError.alreadyRunning }

        switch locationManager.authorizationStatus {
        case .denied, .restricted:
            throw SessionError.locationDenied
        case .notDetermined:
            locationManager.requestAlwaysAuthorization()
            throw SessionError.locationPending
        default:
            break
        }

        destinationName = destination.name ?? "目的地"
        let destinationCoordinate = destination.placemark.coordinate
        let origin = locationManager.location?.coordinate

        var coordinates: [CLLocationCoordinate2D] = []
        var distanceMeters: Double = 0
        var durationMinutes = 1
        var stepEnds: [CLLocationCoordinate2D] = []
        var instructions: [String] = []
        var maneuvers: [Maneuver] = []
        var provider = "系统地图"
        var note: String?

        #if canImport(AMapNaviKit)
        if let origin {
            let (amapRoute, amapError) = await calculateAMapRoute(from: origin, to: destinationCoordinate)
            if let amapRoute {
                coordinates = amapRoute.coordinates
                distanceMeters = amapRoute.distanceMeters
                durationMinutes = max(1, Int(amapRoute.durationSeconds / 60))
                stepEnds = amapRoute.steps.map(\.coordinate)
                instructions = amapRoute.steps.map(\.instruction)
                maneuvers = instructions.map(Maneuver.parse)
                provider = "高德摩托车"
            } else if let amapError {
                note = "高德摩托车路线不可用：\(amapError)"
            }
        }
        #endif

        if coordinates.count < 2 {
            let request = MKDirections.Request()
            request.source = MKMapItem.forCurrentLocation()
            request.destination = destination
            request.transportType = .automobile
            request.requestsAlternateRoutes = false

            let response = try await MKDirections(request: request).calculate()
            guard let mkRoute = response.routes.first else { throw SessionError.routeNotFound }

            coordinates = mkRoute.polyline.coordinates
            distanceMeters = mkRoute.distance
            durationMinutes = max(1, Int(mkRoute.expectedTravelTime / 60))
            self.route = mkRoute
            prepareSteps(mkRoute)
            stepEnds = routeStepEnds
            instructions = stepInstructions
            maneuvers = stepManeuvers
            provider = "系统地图"
        }

        if instructions.isEmpty {
            instructions = ["沿路线行驶"]
            maneuvers = [.straight]
            if let last = coordinates.last { stepEnds = [last] }
        }

        routeCoordinates = coordinates
        routeDistance = distanceMeters
        routeStepEnds = stepEnds
        stepInstructions = instructions
        stepManeuvers = maneuvers
        routeProvider = provider
        routeNote = note
        self.destinationCoordinate = destinationCoordinate
        currentCoordinate = origin
        currentStepIndex = 0
        spokenThresholds = []
        isActive = true
        errorText = nil

        update = NavigationUpdate(
            maneuver: stepManeuvers.first ?? .depart,
            distanceToManeuver: routeStepEnds.first.map { distance(from: origin, to: $0) } ?? distanceMeters,
            roadName: stepInstructions.first ?? "",
            remainingDistance: distanceMeters,
            remainingMinutes: durationMinutes,
            speedKmh: nil
        )

        locationManager.startUpdatingLocation()
        startRenderLoop()

        if backgroundProjection {
            do {
                try keepAlive.start()
                isBackgroundMode = true
                keepAliveError = nil
            } catch {
                isBackgroundMode = false
                keepAliveError = error.localizedDescription
                errorText = error.localizedDescription
            }
        }

        try await transport?.start()
        speak("开始导航，全程 \(formattedDistance(distanceMeters))")
    }

    #if canImport(AMapNaviKit)
    /// 高德摩托车算路；失败时返回 nil + 原因，让上层回退系统地图。
    private func calculateAMapRoute(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D
    ) async -> (AMapMotorcycleRoute?, String?) {
        await withCheckedContinuation { continuation in
            AMapMotorcycleRouter.shared.route(
                from: from,
                to: to,
                plate: vehiclePlate
            ) { result in
                switch result {
                case .success(let route):
                    continuation.resume(returning: (route, nil))
                case .failure(let error):
                    continuation.resume(returning: (nil, error.localizedDescription))
                }
            }
        }
    }
    #endif


    public func stop() {
        isActive = false
        locationManager.stopUpdatingLocation()
        renderTimer?.invalidate()
        renderTimer = nil
        keepAlive.stop()
        isBackgroundMode = false
        transport?.stop()
        speech.stopSpeaking(at: .immediate)
        update = NavigationUpdate()
        route = nil
        routeCoordinates = []
        routeStepEnds = []
        stepManeuvers = []
        stepInstructions = []
    }

    // MARK: - 路线解析

    private func prepareSteps(_ route: MKRoute) {
        var ends: [CLLocationCoordinate2D] = []
        var maneuvers: [Maneuver] = []
        var instructions: [String] = []

        for step in route.steps where !step.instructions.isEmpty {
            ends.append(step.polyline.coordinates.last ?? step.polyline.coordinates.first ?? .init())
            maneuvers.append(Maneuver.parse(step.instructions))
            instructions.append(step.instructions)
        }
        if ends.isEmpty, let last = route.polyline.coordinates.last {
            ends = [last]
            maneuvers = [.arrive]
            instructions = ["到达终点"]
        }
        routeStepEnds = ends
        stepManeuvers = maneuvers
        stepInstructions = instructions
    }

    // MARK: - 渲染循环

    private func startRenderLoop() {
        renderTimer?.invalidate()
        // 5fps 足够仪表显示，且显著省电。
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    private func tick() async {
        guard isActive else { return }
        if let frame = ProjectionRenderer.render(update) {
            previewFrame = frame.image
            try? await transport?.send(frame: frame)
        }
        try? await transport?.send(update: update)
    }

    // MARK: - 位置更新

    private func handle(location: CLLocation) {
        guard isActive, !routeCoordinates.isEmpty, !routeStepEnds.isEmpty else { return }

        lastSpeed = max(0, location.speed) * 3.6
        keepAlive.renewBackgroundTask()

        // 找到最近的路线点
        guard let nearestIndex = nearestRouteIndex(to: location.coordinate) else { return }

        // 推进到下一个机动点
        while currentStepIndex < routeStepEnds.count - 1 {
            let distanceToEnd = distance(from: location.coordinate, to: routeStepEnds[currentStepIndex])
            if distanceToEnd < 25 {
                currentStepIndex += 1
                spokenThresholds = []
            } else {
                break
            }
        }

        let nextManeuverPoint = routeStepEnds[min(currentStepIndex, routeStepEnds.count - 1)]
        let distanceToManeuver = distance(from: location.coordinate, to: nextManeuverPoint)
        let remaining = remainingDistance(from: nearestIndex)

        update = NavigationUpdate(
            maneuver: stepManeuvers.indices.contains(currentStepIndex) ? stepManeuvers[currentStepIndex] : .arrive,
            distanceToManeuver: distanceToManeuver,
            roadName: stepInstructions.indices.contains(currentStepIndex) ? stepInstructions[currentStepIndex] : "",
            remainingDistance: remaining,
            remainingMinutes: max(1, Int((remaining / 1000) / max(8.0, lastSpeed ?? 30) * 60)),
            speedKmh: lastSpeed,
            isOffRoute: distance(from: location.coordinate, to: routeCoordinates[nearestIndex]) > 60
        )

        announceIfNeeded(distanceToManeuver: distanceToManeuver)

        if remaining < 30 {
            speak("已到达目的地附近")
            stop()
        }
    }

    private func announceIfNeeded(distanceToManeuver: Double) {
        guard voiceEnabled else { return }
        let thresholds: [Int] = [500, 200, 50]
        for threshold in thresholds where distanceToManeuver <= Double(threshold) && !spokenThresholds.contains(threshold) {
            spokenThresholds.insert(threshold)
            let maneuver = update.maneuver
            let text = threshold == 50
                ? "\(maneuver.text)"
                : "前方 \(threshold) 米\(maneuver.text)"
            speak(text)
            break
        }
    }

    // MARK: - 工具

    private func nearestRouteIndex(to coordinate: CLLocationCoordinate2D) -> Int? {
        guard !routeCoordinates.isEmpty else { return nil }
        var bestIndex = 0
        var bestDistance = Double.greatestFiniteMagnitude
        for (index, point) in routeCoordinates.enumerated() {
            let d = distance(from: coordinate, to: point)
            if d < bestDistance {
                bestDistance = d
                bestIndex = index
            }
        }
        return bestIndex
    }

    private func remainingDistance(from index: Int) -> Double {
        guard index < routeCoordinates.count - 1 else { return 0 }
        var total: Double = 0
        for i in index..<(routeCoordinates.count - 1) {
            total += distance(from: routeCoordinates[i], to: routeCoordinates[i + 1])
        }
        return total
    }

    private func distance(from: CLLocationCoordinate2D?, to: CLLocationCoordinate2D) -> Double {
        guard let from else { return 0 }
        return CLLocation(latitude: from.latitude, longitude: from.longitude)
            .distance(from: CLLocation(latitude: to.latitude, longitude: to.longitude))
    }

    private func formattedDistance(_ meters: Double) -> String {
        meters >= 1000 ? String(format: "%.1f 公里", meters / 1000) : String(format: "%.0f 米", meters)
    }

    private func speak(_ text: String) {
        guard voiceEnabled else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speech.speak(utterance)
    }
}

// MARK: - CLLocationManagerDelegate

extension NavigationSession: CLLocationManagerDelegate {

    public nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.currentCoordinate = location.coordinate
            self.onLocationUpdate?(location.coordinate)
            self.handle(location: location)
        }
    }

    public nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .denied {
                self.errorText = SessionError.locationDenied.localizedDescription
            } else if manager.authorizationStatus == .authorizedAlways
                        || manager.authorizationStatus == .authorizedWhenInUse {
                manager.requestLocation()
            }
        }
    }
}

// MARK: - Helpers

extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var result = [CLLocationCoordinate2D](
            repeating: kCLLocationCoordinate2DInvalid,
            count: pointCount
        )
        getCoordinates(&result, range: NSRange(location: 0, length: pointCount))
        return result
    }
}

extension Maneuver {
    /// 从 MapKit 的中文指令推断转向类型。
    public static func parse(_ instruction: String) -> Maneuver {
        let text = instruction
        if text.contains("到达") || text.contains("抵达") { return .arrive }
        if text.contains("掉头") { return .uTurn }
        if text.contains("环岛") || text.contains("盘桥") { return .roundabout }
        if text.contains("左前方") || text.contains("向左前方") { return .slightLeft }
        if text.contains("右前方") || text.contains("向右前方") { return .slightRight }
        if text.contains("左转") || text.contains("向左") { return .turnLeft }
        if text.contains("右转") || text.contains("向右") { return .turnRight }
        if text.contains("直行") || text.contains("继续") { return .straight }
        return .straight
    }
}
