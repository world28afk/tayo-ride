import Foundation
import Combine
import CoreImage
import CoreMedia
import UIKit
import ReplayKit
import TayoCore

#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif

/// 手机画面采集。
///
/// iOS 27 起 ReplayKit 的 Broadcast Upload Extension 被废弃，
/// `RPSystemBroadcastPickerView` 在 iOS 27 上无法拉起系统录制；
/// 系统改用 `SCContentSharingPicker` + `SCStream`。
///
/// 本控制器按系统版本选择：
/// - iOS 27+：ScreenCaptureKit 系统内容共享选择器（可选整个屏幕）；
/// - 更早系统 / 没有 ScreenCaptureKit SDK：ReplayKit 应用内录制兜底。
///
/// 采集到的帧统一写成 JPEG 到 `MirrorFrameStore`，由
/// `TFTProjectionController` 再按 EasyConn 推给仪表。
final class MirrorCaptureController: NSObject, ObservableObject {
    @Published private(set) var isCapturing = false
    @Published private(set) var status = "未开始"
    @Published private(set) var errorText: String?

    private let writer = MirrorFrameWriter()

    #if canImport(ScreenCaptureKit)
    @available(iOS 27.0, *)
    private var stream: SCStream?
    #endif

    var supportsSystemPicker: Bool {
        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *) { return true }
        #endif
        return false
    }

    var statusDetail: String {
        if #available(iOS 27.0, *) {
            return supportsSystemPicker
                ? "iOS 27 系统内容共享（可选整个屏幕）"
                : "ReplayKit 应用内录制"
        }
        return "ReplayKit 系统广播 / 应用内录制"
    }

    func start() {
        errorText = nil
        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *) {
            presentSystemPicker()
            return
        }
        #endif
        startInAppCapture()
    }

    func stop() {
        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *), let stream {
            self.stream = nil
            Task { try? await stream.stopCapture() }
        }
        if #available(iOS 27.0, *) {
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
        }
        #endif
        if RPScreenRecorder.shared().isRecording {
            RPScreenRecorder.shared().stopCapture { _ in }
        }
        isCapturing = false
        status = "已停止"
    }

    // MARK: - ScreenCaptureKit (iOS 27+)

    #if canImport(ScreenCaptureKit)
    @available(iOS 27.0, *)
    private func presentSystemPicker() {
        let picker = SCContentSharingPicker.shared
        guard picker.isAvailable else {
            startInAppCapture()
            return
        }
        picker.add(self)
        var config = SCContentSharingPickerConfiguration()
        config.showsMicrophoneControl = false
        // 手机投屏要的是整屏镜像，只允许选择显示器。
        config.allowedPickerModes = [.singleDisplay]
        picker.defaultConfiguration = config
        picker.isActive = true
        picker.present()
        status = "选择要投屏的内容…"
    }

    @available(iOS 27.0, *)
    private func startStream(filter: SCContentFilter) {
        let old = stream
        stream = nil
        if let old {
            Task { try? await old.stopCapture() }
        }

        let config = SCStreamConfiguration()
        let scale = max(CGFloat(filter.pointPixelScale), 1)
        let rawWidth = filter.contentRect.width * scale
        let rawHeight = filter.contentRect.height * scale
        let cap = max(rawWidth, rawHeight) > 1280 ? 1280 / max(rawWidth, rawHeight) : 1
        config.width = max(2, Int(rawWidth * cap) & ~1)
        config.height = max(2, Int(rawHeight * cap) & ~1)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 15)
        config.queueDepth = 5
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false

        let newStream = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .global(qos: .userInitiated))
            stream = newStream
            Task {
                do {
                    try await newStream.startCapture()
                    await MainActor.run {
                        self.isCapturing = true
                        self.status = "正在采集手机画面"
                    }
                } catch {
                    await MainActor.run { self.fail(error) }
                }
            }
        } catch {
            fail(error)
        }
    }
    #endif

    // MARK: - ReplayKit fallback

    private func startInAppCapture() {
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable else {
            errorText = "当前设备不支持屏幕录制"
            status = "不可用"
            return
        }
        recorder.isMicrophoneEnabled = false
        recorder.startCapture { [weak self] sampleBuffer, type, error in
            guard let self else { return }
            if let error {
                Task { @MainActor in self.fail(error) }
                return
            }
            guard type == .video else { return }
            self.writer.write(sampleBuffer)
        } completionHandler: { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.fail(error)
                } else {
                    self.isCapturing = true
                    self.status = "正在应用内录制"
                }
            }
        }
    }

    private func fail(_ error: Error) {
        errorText = error.localizedDescription
        status = "录制失败"
        isCapturing = false
    }
}

#if canImport(ScreenCaptureKit)
@available(iOS 27.0, *)
extension MirrorCaptureController: SCContentSharingPickerObserver, SCStreamOutput, SCStreamDelegate {

    func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didUpdateWith filter: SCContentFilter,
        for stream: SCStream?
    ) {
        Task { @MainActor in
            self.startStream(filter: filter)
        }
    }

    func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didCancelFor stream: SCStream?
    ) {
        Task { @MainActor in
            self.isCapturing = false
            self.status = "已取消投屏"
        }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in
            self.errorText = "系统投屏不可用，已切换应用内录制：\(error.localizedDescription)"
            self.startInAppCapture()
        }
    }

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen else { return }
        writer.write(sampleBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            self.fail(error)
        }
    }
}
#endif

// MARK: - 帧写入

/// 把 CMSampleBuffer 转成 JPEG 写入 App Group。
/// 放在独立串行队列，避免 ScreenCaptureKit 的高频回调阻塞主线程。
private final class MirrorFrameWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.world28.zontesapp.mirror.writer")
    private let context = CIContext(options: [.useSoftwareRenderer: false])
    private var lastWrite = Date.distantPast
    private let minInterval: TimeInterval = 0.125

    func write(_ sampleBuffer: CMSampleBuffer) {
        guard CMSampleBufferIsValid(sampleBuffer),
              CMSampleBufferGetImageBuffer(sampleBuffer) != nil else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let now = Date()
            guard now.timeIntervalSince(self.lastWrite) >= self.minInterval else { return }
            self.lastWrite = now

            guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let image = CIImage(cvPixelBuffer: imageBuffer)
            let extent = image.extent
            let scale = min(1, 720 / max(extent.width, extent.height))
            let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cgImage = self.context.createCGImage(scaled, from: scaled.extent) else { return }
            guard let jpeg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.5) else { return }
            MirrorFrameStore.write(jpeg)
        }
    }
}
