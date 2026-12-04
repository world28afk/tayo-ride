import Foundation
import Combine
import TayoCore

@MainActor
final class FirmwareViewModel: ObservableObject {

    @Published private(set) var latest: [FirmwareItem] = []
    @Published private(set) var history: [FirmwareItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorText: String?

    /// 拉取可升级固件 + 三类仪表固件版本。
    ///
    /// 注意：官方 1.67 没有 `getFirmWareHistory`（会 404），历史版本来自
    /// `getInstrumentList?firmware=<1|2|3>&itemCode=...` 的 `firmwareVersionList`。
    func load(api: APIService, pkeCode: String, itemCode: String?, modelCode: String?) async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }

        var merged: [FirmwareItem] = []
        var errors: [String] = []

        do {
            merged += try await api.loadFirmwareList(pkeCode: pkeCode)
        } catch {
            errors.append(error.localizedDescription)
        }

        if let itemCode, !itemCode.isEmpty {
            for firmware in 1...3 {
                do {
                    merged += try await api.loadInstrumentFirmware(itemCode: itemCode, firmware: firmware)
                } catch {
                    errors.append(error.localizedDescription)
                }
            }
        }

        let deduped = Dictionary(grouping: merged, by: \.id).compactMap { $0.value.first }
        history = deduped
        latest = FirmwareCatalog.latest(deduped, modelCode: modelCode)
        if deduped.isEmpty {
            errorText = errors.first
        }
    }
}
