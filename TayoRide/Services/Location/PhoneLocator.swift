import CoreLocation
import Foundation
import TayoCore

/// 手机当前位置。
///
/// - `start(continuous: true)`：持续跟随，页面 `onDisappear` 时 `stop()`（车辆定位页）；
/// - `start(continuous: false)`：只取一次，首页小地图这种不需要实时跟随的地方用它。
///
/// 这里发布的始终是 **WGS-84**（`CLLocationManager` 原始值）；
/// 放进国内地图、算距离之前要过一次 `ChinaCoordinate.mapCoordinate(_:)`。
@MainActor
final class PhoneLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var coordinate: Coordinate?
    @Published private(set) var denied = false

    private let manager = CLLocationManager()
    private var continuous = true

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    func start(continuous: Bool = true) {
        self.continuous = continuous
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            denied = false
            request()
        default:
            denied = true
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    private func request() {
        if continuous {
            manager.startUpdatingLocation()
        } else {
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.denied = false
                self.request()
            case .denied, .restricted:
                self.denied = true
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let coordinate = Coordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        Task { @MainActor [weak self] in
            self?.coordinate = coordinate
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
