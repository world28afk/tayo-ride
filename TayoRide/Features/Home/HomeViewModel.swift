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
            async let home = api.loadHomeSnapshot()
            async let menu = api.loadMenu()
            async let paths = api.loadFilePaths()
            let (snapshot, flags, _) = try await (home, menu, paths)
            self.snapshot = snapshot
            self.menu = flags
        } catch {
            lastError = error.localizedDescription
        }
    }
}
