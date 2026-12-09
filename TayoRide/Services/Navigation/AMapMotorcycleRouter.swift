import Foundation
import CoreLocation

#if canImport(AMapNaviKit)
import AMapNaviKit
import AMapFoundationKit

/// 高德摩托车路线结果。
struct AMapMotorcycleRoute {
    struct Step {
        let coordinate: CLLocationCoordinate2D
        let instruction: String
    }

    let coordinates: [CLLocationCoordinate2D]
    let distanceMeters: Double
    let durationSeconds: Double
    let steps: [Step]
}

enum AMapRouteError: LocalizedError {
    case managerUnavailable
    case requestRejected
    case noRoute

    var errorDescription: String? {
        switch self {
        case .managerUnavailable:
            return "高德导航未初始化（请确认已同意隐私协议并配置 Key）"
        case .requestRejected:
            return "高德算路请求被拒绝（车牌/排量或坐标不合法）"
        case .noRoute:
            return "高德没有返回可用路线（摩托车算路需要在开放平台开通）"
        }
    }
}

/// 高德摩托车路径规划（AMapNavi）。
///
/// 只做「算路」：拿到 `naviRoute` 的折线、总里程、预计时间和转向引导，
/// 交给现有的 `NavigationSession` 继续做定位跟随、HUD 渲染和投屏。
@MainActor
final class AMapMotorcycleRouter: NSObject {

    static let shared = AMapMotorcycleRouter()

    private var manager: AMapNaviDriveManager?
    private var completion: ((Result<AMapMotorcycleRoute, Error>) -> Void)?

    func route(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        plate: String?,
        displacementCC: Int = 150,
        completion: @escaping (Result<AMapMotorcycleRoute, Error>) -> Void
    ) {
        AMapBootstrap.setupIfNeeded()

        self.completion = completion

        guard let manager = AMapNaviDriveManager.sharedInstance() else {
            finish(.failure(AMapRouteError.managerUnavailable))
            return
        }
        self.manager = manager
        manager.delegate = self

        // type = 11 表示摩托车（汽油），并带上排量与车牌。
        let info = AMapNaviVehicleInfo()
        info.type = 11
        info.vehicleId = (plate?.isEmpty == false ? plate! : "无牌")
        info.motorcycleCC = displacementCC
        _ = manager.setVehicleInfo(info)

        guard let strategy = AMapNaviDrivingStrategy(rawValue: 2001) else {
            finish(.failure(AMapRouteError.requestRejected))
            return
        }

        let start = AMapNaviPoint.location(withLatitude: from.latitude, longitude: from.longitude)
        let end = AMapNaviPoint.location(withLatitude: to.latitude, longitude: to.longitude)
        let accepted = manager.calculateDriveRoute(
            withStart: [start],
            end: [end],
            wayPoints: nil,
            drivingStrategy: strategy
        )
        if !accepted {
            finish(.failure(AMapRouteError.requestRejected))
        }
    }

    private func finish(_ result: Result<AMapMotorcycleRoute, Error>) {
        let callback = completion
        completion = nil
        DispatchQueue.main.async {
            callback?(result)
        }
    }
}

extension AMapMotorcycleRouter: AMapNaviDriveManagerDelegate {

    func driveManager(
        _ driveManager: AMapNaviDriveManager,
        onCalculateRouteSuccessWith type: AMapNaviRoutePlanType
    ) {
        guard let route = driveManager.naviRoute else {
            finish(.failure(AMapRouteError.noRoute))
            return
        }

        let coordinates = route.routeCoordinates.map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        guard coordinates.count >= 2 else {
            finish(.failure(AMapRouteError.noRoute))
            return
        }

        let steps: [AMapMotorcycleRoute.Step] = route.guideGroups.map { group in
            let text = group.guideSegments.first?.detailedDescription
                ?? group.groupName
                ?? "继续行驶"
            return AMapMotorcycleRoute.Step(
                coordinate: CLLocationCoordinate2D(
                    latitude: group.coordinate.latitude,
                    longitude: group.coordinate.longitude
                ),
                instruction: text
            )
        }

        finish(.success(AMapMotorcycleRoute(
            coordinates: coordinates,
            distanceMeters: Double(route.routeLength),
            durationSeconds: Double(route.routeTime),
            steps: steps
        )))
    }

    func driveManager(
        _ driveManager: AMapNaviDriveManager,
        onCalculateRouteFailure error: Error
    ) {
        finish(.failure(error))
    }
}
#endif
