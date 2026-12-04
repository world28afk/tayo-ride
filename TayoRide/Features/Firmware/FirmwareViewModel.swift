import Foundation
import Combine
import TayoCore

@MainActor
final class FirmwareViewModel: ObservableObject {

    @Published private(set) var latest: [FirmwareItem] = []
    @Published private(set) var history: [FirmwareItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    func load(api: APIService, pkeCode: String, modelCode: String?) async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            async let list = api.loadFirmwareList(pkeCode: pkeCode)
            async let history = api.loadFirmwareHistory(pkeCode: pkeCode)
            let (listItems, historyItems) = try await (list, history)
            let merged = Self.merge(listItems, historyItems)
            self.history = merged
            self.latest = FirmwareCatalog.latest(merged, modelCode: modelCode)
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// 列表接口与历史接口字段不完全一致，按 id 去重合并。
    private static func merge(_ lhs: [FirmwareItem], _ rhs: [FirmwareItem]) -> [FirmwareItem] {
        var result: [String: FirmwareItem] = [:]
        for item in rhs { result[item.id] = item }
        for item in lhs { result[item.id] = item }
        return Array(result.values)
    }
}
