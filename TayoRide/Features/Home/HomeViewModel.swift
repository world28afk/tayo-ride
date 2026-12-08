import Foundation
import Combine
import TayoCore

@MainActor
final class HomeViewModel: ObservableObject {

    @Published private(set) var snapshot: HomeSnapshot = .empty
    @Published private(set) var menu = VehicleMenuFlags()
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?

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
        } catch {
            lastError = error.localizedDescription
        }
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
