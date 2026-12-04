import ReplayKit
import CoreMedia
import CoreImage
import UIKit
import TayoCore

/// ReplayKit 广播扩展：采集整屏画面，压缩成 JPEG 写入 App Group 共享容器。
///
/// 主 App 的「投屏手机画面」读取 `MirrorFrameStore.latest()` 做预览与转发。
/// 官方用 EasyConnect/H.264 把帧送到车机，这里先保证采集链路可用。
final class SampleHandler: RPBroadcastSampleHandler {

    private let context = CIContext(options: [.useSoftwareRenderer: false])
    private var lastWrite = Date.distantPast
    /// 8fps 足够预览与转发，也能控制扩展内存。
    private let minInterval: TimeInterval = 0.125

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        MirrorFrameStore.clear()
    }

    override func broadcastPaused() {}

    override func broadcastResumed() {}

    override func broadcastFinished() {
        MirrorFrameStore.clear()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        let now = Date()
        guard now.timeIntervalSince(lastWrite) >= minInterval else { return }
        lastWrite = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        // 控制体积：长边缩到 720。
        let extent = image.extent
        let scale = min(1, 720 / max(extent.width, extent.height))
        let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return }
        let uiImage = UIImage(cgImage: cgImage)
        guard let jpeg = uiImage.jpegData(compressionQuality: 0.5) else { return }
        MirrorFrameStore.write(jpeg)
    }
}
