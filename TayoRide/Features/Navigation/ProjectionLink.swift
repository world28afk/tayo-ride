import Foundation
import Combine
import NetworkExtension

/// 仪表投屏连接状态，投屏导航与投屏手机画面共用。
@MainActor
final class ProjectionLink: ObservableObject {
    @Published private(set) var ssid = ""
    @Published private(set) var machineType = ""
    @Published private(set) var isConnected = false
    @Published private(set) var lastError: String?

    /// EasyConnect 默认地址；扫码后可在页面里改。
    @Published var host = "192.168.3.1"
    @Published var port = "8082"

    func adopt(ssid: String, machineType: String) {
        self.ssid = ssid
        self.machineType = machineType
        self.isConnected = true
        self.lastError = nil
    }

    func fail(_ message: String) {
        isConnected = false
        lastError = message
    }

    func reset() {
        ssid = ""
        machineType = ""
        isConnected = false
        lastError = nil
    }
}

/// 连接仪表 WiFi。iOS 不允许直接读取/切换 WiFi，只能通过 NEHotspotConfiguration 申请加入。
enum InstrumentWiFi {
    static func join(ssid: String, password: String, completion: @escaping (Error?) -> Void) {
        let configuration: NEHotspotConfiguration
        if password.isEmpty {
            configuration = NEHotspotConfiguration(ssid: ssid)
        } else {
            configuration = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
        }
        configuration.joinOnce = false
        NEHotspotConfigurationManager.shared.apply(configuration) { error in
            if let error = error as NSError?,
               error.domain == NEHotspotConfigurationErrorDomain,
               error.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
                completion(nil)
                return
            }
            completion(error)
        }
    }
}
