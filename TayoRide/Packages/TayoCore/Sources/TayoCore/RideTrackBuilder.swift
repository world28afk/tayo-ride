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
            odometerKm: json.double("oDOMileages", "odomileages", "oDOMileage")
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

}
