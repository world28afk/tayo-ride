import Foundation
import Combine
import TayoCore

@MainActor
final class FirmwareViewModel: ObservableObject {

    @Published private(set) var groups: [FirmwareGroup] = []
    @Published private(set) var historyGroups: [FirmwareGroup] = []
    /// 未经 `nonEmpty` 过滤的原始分组：仪表「初始版本」需要保留空列表分组。
    private var rawGroups: [FirmwareGroup] = []
    private var rawHistoryGroups: [FirmwareGroup] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    /// 可升级固件 + 历史固件。
    ///
    /// 官方 1.67 的接口是路径参数：
    /// - `/version/getFirmWareList/redis/{pkeCode}`
    /// - `/version/getFirmWareHistory/{pkeCode}`
    func load(api: APIService, pkeCode: String) async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            async let list = api.loadFirmwareGroups(pkeCode: pkeCode)
            async let history = api.loadFirmwareHistoryGroups(pkeCode: pkeCode)
            let (listGroups, historyGroups) = try await (list, history)
            self.rawGroups = listGroups
            self.rawHistoryGroups = historyGroups
            self.groups = FirmwareCatalog.nonEmpty(listGroups)
            self.historyGroups = FirmwareCatalog.nonEmpty(historyGroups)
            if self.groups.isEmpty && self.historyGroups.isEmpty {
                self.errorText = "该车型暂未发布固件"
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// 历史页按模式筛选。
    func history(for mode: FirmwareHistoryView.Mode) -> [FirmwareGroup] {
        let source: [FirmwareGroup]
        switch mode {
        case .dashboardOnly:
            let dash = FirmwareCatalog.instrumentGroups(rawHistoryGroups)
            source = dash.isEmpty
                ? FirmwareCatalog.instrumentGroups(rawGroups)
                : dash
        case .all:
            source = rawHistoryGroups.isEmpty ? rawGroups : rawHistoryGroups
        }
        // 仪表分组「有当前版本号、无下载列表」时补一条「初始版本」。
        return FirmwareCatalog.nonEmpty(
            FirmwareCatalog.withFactoryInstrumentVersion(source)
        )
    }
}
