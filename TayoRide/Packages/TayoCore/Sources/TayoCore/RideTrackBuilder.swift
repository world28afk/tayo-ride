import Foundation
import CoreLocation

/// 轨迹 → 骑行段。
///
/// 放在 TayoCore 里，App 与单测共用同一套切段 / 里程规则。
public enum RideTrackBuilder {

    /// 把轨迹接口返回的 JSON 切成多段骑行。
    ///
    /// 相邻两点间隔超过 15 分钟视为新的一段；单段里程优先用
    /// `oDOMileages`（实测为 0.1 km 单位），量级对不上时回退经纬度累加。
    public static func buildTracks(_ json: JSONObject) -> [RideTrack] {
        let points = json.array("data", "list", "rows").compactMap(mapTrackPoint)
        guard !points.isEmpty else { return [] }

        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        let gap: TimeInterval = 15 * 60
        var groups: [[TrackPoint]] = []
        var current: [TrackPoint] = []
        for point in sorted {
            if let last = current.last, point.timestamp.timeIntervalSince(last.timestamp) > gap {
                groups.append(current)
                current = [point]
            } else {
                current.append(point)
            }
        }
        if !current.isEmpty { groups.append(current) }

        return groups.compactMap { group in
            guard let first = group.first, let last = group.last else { return nil }
            return RideTrack(
                id: "\(first.timestamp.timeIntervalSince1970)",
                startTime: first.timestamp,
                endTime: last.timestamp,
                distanceKm: rideDistance(group),
                points: group
            )
        }
    }

    /// 单段骑行里程。
    ///
    /// 轨迹点的 `oDOMileages` 与 `getHomeData` 的单位不同（实测为 0.1 km），
    /// 先用经纬度算出量级，再用它校验「总里程差值 × 1 / 0.1 / 0.01」哪个量级对得上；
    /// 对得上就采用总里程差值（更准），否则退回经纬度累加。
    public static func rideDistance(_ points: [TrackPoint]) -> Double {
        guard points.count >= 2 else { return 0 }

        var haversineKm: Double = 0
        for i in 1..<points.count {
            let a = CLLocationCoordinate2D(latitude: points[i - 1].coordinate.latitude,
                                           longitude: points[i - 1].coordinate.longitude)
            let b = CLLocationCoordinate2D(latitude: points[i].coordinate.latitude,
                                           longitude: points[i].coordinate.longitude)
            haversineKm += haversine(a, b)
        }

        if let startOdometer = points.first?.odometerKm,
           let endOdometer = points.last?.odometerKm,
           endOdometer > startOdometer {
            let raw = endOdometer - startOdometer
            let tolerance = max(0.3, haversineKm * 0.25)
            for scale in [1.0, 0.1, 0.01] {
                let candidate = raw * scale
                if abs(candidate - haversineKm) <= tolerance {
                    return candidate
                }
            }
        }
        return haversineKm
    }

    static func mapTrackPoint(_ json: JSONObject) -> TrackPoint? {
        guard let lat = json.double("latitude", "lat"),
              let lon = json.double("longitude", "lng", "lon") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let time = json.string("time", "createTime", "gpsTime")
            .flatMap { ISO8601.date(from: $0) ?? formatter.date(from: $0) } ?? Date()
        return TrackPoint(
            timestamp: time,
            coordinate: Coordinate(latitude: lat, longitude: lon),
            speedKmh: json.double("speed"),
            odometerKm: json.double("oDOMileages", "odomileages", "oDOMileage"),
            courseDegrees: json.double("course", "heading", "direction")
        )
    }

    /// 两点球面距离（km）。
    public static func haversine(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let r = 6371.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    // MARK: - 倾角估算

    /// 由轨迹点估算本段最大压弯倾角（度）。
    ///
    /// 云端轨迹没有车身 IMU 的实测倾角；这里按 ShiRide 同类做法，
    /// 用「航向角变化率 × 车速」估算侧向加速度：
    ///
    ///     lean = atan(v * ω / g)
    ///
    /// - `v`：当前点速度（m/s），缺失时用相邻点距离 / 时间回退；
    /// - `ω`：航向角变化率（rad/s），优先用 `course`，缺失时用相邻点方位角；
    /// - 只接受 1~30 秒的采样间隔，过滤 GPS 漂移和长时间断点；
    /// - 结果上限 55°，避免异常点把估算值拉飞。
    ///
    /// 因此这是**估算值**，不是车身倾角实测值；没有足够好的采样时返回 nil。
    public static func estimatedMaxLeanAngle(_ points: [TrackPoint]) -> Double? {
        guard points.count >= 3 else { return nil }
        let gravity = 9.80665
        var maxLean: Double?
        var didEvaluate = false

        for index in 1..<(points.count - 1) {
            let prev = points[index - 1]
            let current = points[index]
            let next = points[index + 1]

            let dt = current.timestamp.timeIntervalSince(prev.timestamp)
            guard dt >= 1, dt <= 30 else { continue }

            let previousCourse = validCourse(prev.courseDegrees)
                ?? bearing(prev.coordinate, current.coordinate)
            let currentCourse = validCourse(current.courseDegrees)
                ?? bearing(current.coordinate, next.coordinate)
            var delta = abs(normalize(previousCourse) - normalize(currentCourse))
            if delta > 180 { delta = 360 - delta }

            let distanceKm = haversine(
                CLLocationCoordinate2D(
                    latitude: prev.coordinate.latitude,
                    longitude: prev.coordinate.longitude
                ),
                CLLocationCoordinate2D(
                    latitude: current.coordinate.latitude,
                    longitude: current.coordinate.longitude
                )
            )
            let fallbackSpeed = dt > 0 ? distanceKm / (dt / 3600) : 0
            let speedKmh = max(current.speedKmh ?? 0, fallbackSpeed)
            guard speedKmh > 10 else { continue }
            didEvaluate = true
            guard delta > 0.2, delta < 60 else { continue }

            let speed = speedKmh / 3.6
            let omega = delta * .pi / 180 / dt
            let lean = atan(speed * omega / gravity) * 180 / .pi
            guard lean.isFinite else { continue }
            maxLean = max(maxLean ?? 0, min(lean, 55))
        }

        return maxLean ?? (didEvaluate ? 0 : nil)
    }

    /// 只接受常见的 0...360 度航向；其它量级一律回退到方位角计算。
    private static func validCourse(_ course: Double?) -> Double? {
        guard let course, abs(course) <= 360 else { return nil }
        return course
    }

    private static func normalize(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }

    private static func bearing(_ a: Coordinate, _ b: Coordinate) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return atan2(y, x) * 180 / .pi
    }
}
