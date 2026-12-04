import Foundation
import Combine
import TayoCore

/// 本地手动绑定的车辆。
///
/// 云端车辆列表依赖 App 通道令牌（mPaaS 签名），在拿不到时用户仍可手动录入
/// PKE 码完成蓝牙控制与仪表刷写。PKE 码印在钥匙/说明书上，也可在官方 App 车辆页查看。
@MainActor
public final class LocalVehicleStore: ObservableObject {

    @Published public private(set) var vehicles: [Vehicle] = []

    private let key = "local.vehicles"
    private let defaults = UserDefaults.standard

    public init() {
        load()
    }

    public func add(pkeCode: String, modelName: String, nickname: String) {
        let trimmed = pkeCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmed.isEmpty else { return }
        guard !vehicles.contains(where: { $0.pkeCode == trimmed }) else { return }
        let vehicle = Vehicle(
            id: "local-" + trimmed,
            pkeCode: trimmed,
            modelCode: nil,
            modelName: modelName.isEmpty ? "我的摩托车" : modelName,
            nickname: nickname,
            isCurrent: vehicles.isEmpty
        )
        vehicles.append(vehicle)
        save()
    }

    public func remove(id: String) {
        vehicles.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Vehicle].self, from: data) else { return }
        vehicles = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(vehicles) else { return }
        defaults.set(data, forKey: key)
    }
}
