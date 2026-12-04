import Foundation
import UIKit

/// 设备身份：登录网关要求带设备号与 App 版本，否则返回 400「非法请求」。
///
/// - `deviceId`：首次启动生成 UUID 并写入 KeyChain，卸载重装保持不变；
/// - `appVersion`：**必须上报官方版本号**（1.67），不能用自己的 0.1.0，
///   否则网关会判定「版本过低」；
/// - `deviceModel`：`UIDevice.current.model`，如 `iPhone`。
enum DeviceIdentity {

    /// 与官方 App 对齐的版本号，用于通过网关版本校验。
    static let gatewayAppVersion = "1.67"

    private static let key = "device.id"

    static var deviceId: String {
        if let existing = Keychain.get(key), !existing.isEmpty {
            return existing
        }
        let value = UUID().uuidString.uppercased()
        Keychain.set(value, for: key)
        return value
    }

    static var deviceModel: String {
        UIDevice.current.model
    }

    static var appVersion: String {
        gatewayAppVersion
    }
}
