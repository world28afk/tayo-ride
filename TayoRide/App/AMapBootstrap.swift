import Foundation

#if canImport(AMapNaviKit)
import AMapNaviKit
import AMapFoundationKit

/// 高德 SDK 初始化：Key + 隐私合规。
///
/// 高德要求在任何 manager 实例化之前完成隐私声明，否则 `AMapNaviDriveManager.sharedInstance()`
/// 会返回 nil，算路也会直接失败。
enum AMapBootstrap {
    /// iOS 平台 Key（绑定 Bundle ID com.world28.zontesapp）。
    static let apiKey = "adc9aeb2c8a72a6106e12801497aa3b7"

    private static var didSetup = false

    static func setupIfNeeded() {
        guard !didSetup else { return }
        didSetup = true
        AMapServices.shared().apiKey = apiKey
        AMapNaviManagerConfig.shared().updatePrivacyShow(.didShow, privacyInfo: .didContain)
        AMapNaviManagerConfig.shared().updatePrivacyAgree(.didAgree)
    }
}
#endif
