import Foundation

/// 服务网点（来源：`/ma/sh/DRPShopComments/nearestShops/{page}/{size}`）。
public struct ServiceShop: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let address: String
    public let phone: String?
    public let hours: String?
    public let star: Double?
    public let longitude: Double?
    public let latitude: Double?
    public let city: String?
    public let distance: Double?

    public init(
        id: String,
        name: String,
        address: String,
        phone: String? = nil,
        hours: String? = nil,
        star: Double? = nil,
        longitude: Double? = nil,
        latitude: Double? = nil,
        city: String? = nil,
        distance: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.phone = phone
        self.hours = hours
        self.star = star
        self.longitude = longitude
        self.latitude = latitude
        self.city = city
        self.distance = distance
    }

    public var coordinate: (latitude: Double, longitude: Double)? {
        guard let latitude, let longitude else { return nil }
        return (latitude, longitude)
    }

    public var displayHours: String? {
        guard let hours, !hours.isEmpty else { return nil }
        // 云端可能返回 `8:30-19:00;8:30-19:00`，去重后展示。
        let parts = hours.split(separator: ";").map(String.init).filter { !$0.isEmpty }
        var unique: [String] = []
        for part in parts where !unique.contains(part) {
            unique.append(part)
        }
        return unique.joined(separator: " / ")
    }
}

public enum ServiceShopParser {
    public static func parse(_ items: [JSONObject]) -> [ServiceShop] {
        items.compactMap { item in
            let name = item.string("shopName", "shortName", "name") ?? ""
            guard !name.isEmpty else { return nil }
            let address = item.string("shopAddress", "receiveAddress", "address") ?? ""
            return ServiceShop(
                id: item.string("id", "code") ?? name,
                name: name,
                address: address,
                phone: item.string("linkManMobile", "serverLinePhone", "phone"),
                hours: item.string("hours"),
                star: item.double("starValue"),
                longitude: item.double("gdCoordinateX", "serveGdCoordinateX"),
                latitude: item.double("gdCoordinateY", "serveGdCoordinateY"),
                city: item.string("gdCity", "city"),
                distance: item.double("distance")
            )
        }
    }
}
