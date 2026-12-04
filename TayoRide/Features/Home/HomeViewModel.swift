import Foundation
import Combine
import TayoCore

@MainActor
final class HomeViewModel: ObservableObject {

    @Published private(set) var snapshot: HomeSnapshot = .empty
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?

    func load(api: APIService) async {
        isLoading = true
        lastError = nil
        defer { isLoading = false }
        do {
            snapshot = try await api.loadHomeSnapshot()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
