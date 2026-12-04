import Foundation
import UIKit

/// 设备身份：登录网关要求带设备号与 App 版本，否则返回 400「非法请求」。
///
/// - `deviceId`：与官方 App 一致，取 **IDFV**（`identifierForVendor`）并持久化。
///   官方实现见 `+[UUIDManager getUUDID]`：KeyChain 缓存，缺失时回落到 IDFV。
///   IDFV 按 vendor 生成，`com.tayo.*` 两个 App 取值相同，因此能复用官方 App 已登记的设备身份。
/// - `appVersion`：**必须上报官方版本号**（1.67），不能用自己的 0.1.0。
/// - `deviceModel`：`UIDevice.current.model`，如 `iPhone`。
enum DeviceIdentity {

    /// 与官方 App 对齐的版本号，用于通过网关版本校验。
    static let gatewayAppVersion = "1.67"

    /// 换过 key：0.1.1 之前写入的是随机 UUID，这里改用 IDFV 重新生成。
    private static let key = "device.idfv"

    static var deviceId: String {
        if let existing = Keychain.get(key), !existing.isEmpty {
            return existing
        }
        let value = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString.uppercased()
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
