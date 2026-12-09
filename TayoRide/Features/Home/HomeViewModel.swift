import Foundation
import Combine
import WidgetKit
import TayoCore

@MainActor
final class HomeViewModel: ObservableObject {

    @Published private(set) var snapshot: HomeSnapshot = .empty
    @Published private(set) var menu = VehicleMenuFlags()
    @Published private(set) var rides: [RideTrack] = []
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?

    /// 有意义的骑行段：至少两个点且里程不为 0（过滤停车后的单点心跳）。
    private var meaningfulRides: [RideTrack] {
        rides.filter { $0.points.count >= 2 && $0.distanceKm > 0.05 }
    }

    var latestRide: RideTrack? {
        let pool = meaningfulRides.isEmpty ? rides : meaningfulRides
        return pool.max { $0.startTime < $1.startTime }
    }

    var todayRides: [RideTrack] {
        let pool = meaningfulRides.isEmpty ? rides : meaningfulRides
        return pool.filter { Calendar.current.isDateInToday($0.startTime) }
    }

    var todayDistanceKm: Double {
        todayRides.reduce(0) { $0 + $1.distanceKm }
    }

    func load(api: APIService, session: SessionStore) async {
        isLoading = true
        lastError = nil
        defer { isLoading = false }
        do {
            if session.vehicles.isEmpty {
                try await api.loadVehicles()
            }
            async let home = api.loadHomeSnapshot(pkeCode: session.currentVehicle?.pkeCode)
            async let menu = api.loadMenu()
            async let paths = api.loadFilePaths()
            async let service = api.loadDataService()
            let (snapshot, flags, _, detail) = try await (home, menu, paths, service)
            var merged = snapshot
            merged.telemetry = Self.merge(snapshot.telemetry, detail)
            self.snapshot = merged
            self.menu = flags
            saveWidgetSnapshot(vehicle: session.currentVehicle, telemetry: merged.telemetry)
            await loadRides(api: api, pkeCode: session.currentVehicle?.pkeCode)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// 只刷新轨迹（最近骑行 / 今日里程），不动首页其它数据。
    func refreshRides(api: APIService, session: SessionStore) async {
        await loadRides(api: api, pkeCode: session.currentVehicle?.pkeCode)
    }

    /// 最近骑行 / 今日里程：取最近 7 天轨迹，失败不影响首页其它数据。
    private func loadRides(api: APIService, pkeCode: String?) async {
        guard let pkeCode, !pkeCode.isEmpty else {
            rides = []
            return
        }
        rides = (try? await api.loadTracks(pkeCode: pkeCode, days: 7)) ?? []
    }

    /// 把首页车况同步给桌面/锁屏小组件。
    private func saveWidgetSnapshot(vehicle: Vehicle?, telemetry: VehicleTelemetry) {
        let snapshot = WidgetSnapshot(
            vehicleName: vehicle?.displayName ?? "我的摩托车",
            isLocked: telemetry.isLocked,
            rangeKm: telemetry.rangeKm,
            fuelPercent: telemetry.fuelPercent,
            voltage: telemetry.voltage,
            odometer: telemetry.odometer
        )
        WidgetSharedStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// `getHomeData` 不含最高时速等字段，用 `getDataService` 补齐。
    static func merge(_ base: VehicleTelemetry, _ detail: VehicleTelemetry) -> VehicleTelemetry {
        var result = base
        if result.maxSpeed == nil { result.maxSpeed = detail.maxSpeed }
        if result.rideTimes == nil { result.rideTimes = detail.rideTimes }
        if result.averageSpeed == nil { result.averageSpeed = detail.averageSpeed }
        if result.averageFuel == nil { result.averageFuel = detail.averageFuel }
        if result.tripMileage == nil { result.tripMileage = detail.tripMileage }
        if result.odometer == nil { result.odometer = detail.odometer }
        if result.voltage == nil { result.voltage = detail.voltage }
        if result.waterTemp == nil { result.waterTemp = detail.waterTemp }
        if result.pressureFront == nil { result.pressureFront = detail.pressureFront }
        if result.pressureRear == nil { result.pressureRear = detail.pressureRear }
        if result.satelliteCount == nil { result.satelliteCount = detail.satelliteCount }
        if result.gsmSignal == nil { result.gsmSignal = detail.gsmSignal }
        if result.rangeKm == nil { result.rangeKm = detail.rangeKm }
        if result.fuelPercent == nil { result.fuelPercent = detail.fuelPercent }
        if result.maintenanceMileage == nil { result.maintenanceMileage = detail.maintenanceMileage }
        if result.faultCode == nil { result.faultCode = detail.faultCode }
        if result.isOnline == nil { result.isOnline = detail.isOnline }
        if result.isPowerOn == nil { result.isPowerOn = detail.isPowerOn }
        return result
    }
}
