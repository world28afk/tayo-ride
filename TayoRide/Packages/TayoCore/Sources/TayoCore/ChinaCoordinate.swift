import Foundation

/// WGS-84 / GCJ-02（火星坐标）换算。
///
/// 分工很明确：
/// - `CLLocationManager` 返回 **WGS-84**（真实 GPS）；
/// - Apple 地图在中国大陆用高德底图，标注与折线要按 **GCJ-02** 绘制，
///   系统蓝点由 Apple 自己处理，自己画的大头针必须自己转；
/// - 升仕云端的车辆定位、轨迹、门店 `gdCoordinate` 本身就是 **GCJ-02**
///   （官方 App 直接把它当 `gcj02` 交给百度/高德）。
///
/// 把 GPS 坐标直接摆到国内地图上会偏 100~700 米，所以手机位置在进地图、
/// 算距离、查附近门店之前都要先过一遍 `mapCoordinate(_:)`。
public enum ChinaCoordinate {
    /// 中国大陆范围（不含港澳台）。范围外原样返回，不做偏移。
    public static func isInMainland(_ coordinate: Coordinate) -> Bool {
        let lat = coordinate.latitude
        let lon = coordinate.longitude
        guard lat > 17.8, lat < 53.6, lon > 73.4, lon < 135.1 else { return false }
        // 台湾
        if lat > 21.5, lat < 25.5, lon > 119.5, lon < 122.2 { return false }
        // 香港
        if lat > 22.1, lat < 22.6, lon > 113.8, lon < 114.5 { return false }
        // 澳门
        if lat > 22.0, lat < 22.25, lon > 113.5, lon < 113.65 { return false }
        return true
    }

    /// GPS 坐标（WGS-84）→ 地图坐标（GCJ-02）。
    public static func mapCoordinate(_ coordinate: Coordinate) -> Coordinate {
        guard isInMainland(coordinate) else { return coordinate }
        return wgs84ToGCJ02(coordinate)
    }

    /// 地图坐标（GCJ-02）→ GPS 坐标（WGS-84），迭代求逆，误差 < 1 米。
    public static func gpsCoordinate(_ coordinate: Coordinate) -> Coordinate {
        guard isInMainland(coordinate) else { return coordinate }
        return gcj02ToWGS84(coordinate)
    }

    /// 标准 WGS-84 → GCJ-02 变换。
    public static func wgs84ToGCJ02(_ coordinate: Coordinate) -> Coordinate {
        let a = 6_378_245.0
        let ee = 0.006_693_421_622_965_943
        let x = coordinate.longitude - 105.0
        let y = coordinate.latitude - 35.0

        var dLat = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        dLat += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        dLat += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        dLat += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0

        var dLon = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        dLon += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        dLon += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        dLon += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0

        let radLat = coordinate.latitude / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)

        return Coordinate(
            latitude: coordinate.latitude + dLat,
            longitude: coordinate.longitude + dLon
        )
    }

    /// GCJ-02 → WGS-84：正变换没有解析逆，迭代几次即可收敛到 1 米内。
    public static func gcj02ToWGS84(_ coordinate: Coordinate) -> Coordinate {
        var gps = coordinate
        for _ in 0..<4 {
            let shifted = wgs84ToGCJ02(gps)
            gps = Coordinate(
                latitude: gps.latitude - (shifted.latitude - coordinate.latitude),
                longitude: gps.longitude - (shifted.longitude - coordinate.longitude)
            )
        }
        return gps
    }
}
