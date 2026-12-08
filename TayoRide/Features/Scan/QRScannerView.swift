import SwiftUI
import UIKit
import AVFoundation
import PhotosUI
import Vision
import ImageIO

/// 通用二维码扫描页。
///
/// 相机该有的能力都在：
/// - 双指捏合变焦 + 1×/2×/3× 快捷倍率
/// - 点按画面自动对焦 / 测光（带对焦框反馈）
/// - 闪光灯开关
/// - 从相册选图识别（Vision 解码，支持带 EXIF 方向的原图）
/// - 权限被拒时给设置入口
struct QRScannerView: View {
    var title: String = "扫描二维码"
    var hint: String = "将二维码放入框内，自动识别"

    let onCode: (String) -> Void
    var onClose: () -> Void = {}

    @StateObject private var model = QRScannerModel()
    @State private var pickedItem: PhotosPickerItem?
    @State private var tip: String?
    @State private var scanLine = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CameraPreview(model: model)
                .ignoresSafeArea()
                .opacity(model.status == .running ? 1 : 0)

            overlay

            switch model.status {
            case .denied:
                permissionView
            case .failed(let message):
                failureView(message)
            default:
                EmptyView()
            }

            if let tip {
                VStack {
                    Text(tip)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.black.opacity(0.7), in: Capsule())
                        .padding(.top, 84)
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .onAppear {
            model.onCode = { code in
                onCode(code)
            }
            model.start()
        }
        .onDisappear {
            model.onCode = nil
            model.stop()
        }
        .task(id: tip) {
            guard tip != nil else { return }
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation { tip = nil }
        }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                defer { pickedItem = nil }
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    show("读取图片失败")
                    return
                }
                guard let code = QRImageDecoder.decode(data) else {
                    show("这张图里没有识别到二维码")
                    return
                }
                model.pause()
                onCode(code)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: tip)
    }

    // MARK: - 覆盖层

    private var overlay: some View {
        VStack(spacing: 0) {
            topBar
            Spacer(minLength: 12)
            scanFrame
                .allowsHitTesting(false)
            Text(hint)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.top, 18)
                .allowsHitTesting(false)
            Spacer(minLength: 12)
            bottomBar
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            circleButton("xmark", label: "关闭") { onClose() }

            Spacer(minLength: 8)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer(minLength: 8)

            if model.torchAvailable {
                circleButton(
                    model.torchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                    label: model.torchOn ? "关闭闪光灯" : "打开闪光灯",
                    highlighted: model.torchOn
                ) {
                    model.toggleTorch()
                }
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private var scanFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color.white.opacity(0.04))
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)

            GeometryReader { proxy in
                let height = proxy.size.height
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Theme.Palette.accent.opacity(0), Theme.Palette.accent, Theme.Palette.accent.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 2)
                    .offset(y: scanLine ? height - 4 : 2)
                    .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: scanLine)
                    .onAppear { scanLine = true }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

            corners
        }
        .frame(width: 272, height: 272)
        .accessibilityHidden(true)
    }

    private var corners: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let length: CGFloat = 26
            let lineWidth: CGFloat = 4
            Path { path in
                path.move(to: CGPoint(x: 0, y: length))
                path.addLine(to: CGPoint(x: 0, y: 16))
                path.addQuadCurve(to: CGPoint(x: 16, y: 0), control: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: length, y: 0))

                path.move(to: CGPoint(x: size.width - length, y: 0))
                path.addLine(to: CGPoint(x: size.width - 16, y: 0))
                path.addQuadCurve(to: CGPoint(x: size.width, y: 16), control: CGPoint(x: size.width, y: 0))
                path.addLine(to: CGPoint(x: size.width, y: length))

                path.move(to: CGPoint(x: size.width, y: size.height - length))
                path.addLine(to: CGPoint(x: size.width, y: size.height - 16))
                path.addQuadCurve(to: CGPoint(x: size.width - 16, y: size.height), control: CGPoint(x: size.width, y: size.height))
                path.addLine(to: CGPoint(x: size.width - length, y: size.height))

                path.move(to: CGPoint(x: length, y: size.height))
                path.addLine(to: CGPoint(x: 16, y: size.height))
                path.addQuadCurve(to: CGPoint(x: 0, y: size.height - 16), control: CGPoint(x: 0, y: size.height))
                path.addLine(to: CGPoint(x: 0, y: size.height - length))
            }
            .stroke(Theme.Palette.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 22) {
            if model.maxZoom > 1 {
                zoomChips
            }

            HStack(spacing: 26) {
                PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 20, weight: .medium))
                            .frame(width: 52, height: 52)
                            .background(.white.opacity(0.12), in: Circle())
                        Text("相册")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .accessibilityLabel("从相册选择二维码")

                Button {
                    model.resetZoom()
                } label: {
                    VStack(spacing: 6) {
                        Text(String(format: "%.1f×", model.zoomFactor))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .frame(width: 52, height: 52)
                            .background(.white.opacity(0.12), in: Circle())
                        Text("变焦")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .accessibilityLabel("重置变焦")
            }
            .padding(.bottom, 28)
        }
    }

    private var zoomChips: some View {
        HStack(spacing: 4) {
            ForEach(model.zoomStops, id: \.self) { stop in
                Button {
                    model.setZoom(stop, animated: true)
                } label: {
                    Text(stop == 1 ? "1×" : String(format: "%.0f×", stop))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isActive(stop) ? .black : .white.opacity(0.85))
                        .frame(width: 38, height: 30)
                        .background(
                            isActive(stop) ? Color.white : Color.white.opacity(0.14),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Int(stop))倍变焦")
            }
        }
        .padding(4)
        .background(.black.opacity(0.28), in: Capsule())
    }

    private func isActive(_ stop: CGFloat) -> Bool {
        abs(model.zoomFactor - stop) < 0.15
    }

    private func circleButton(
        _ systemImage: String,
        label: String,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(highlighted ? Theme.Palette.accent : .white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.35), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - 状态页

    private var permissionView: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
            Text("需要相机权限才能扫码")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
            Text("到「设置 → 仕途 → 相机」打开权限，或直接从相册选择二维码。")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            HStack(spacing: 12) {
                Button("打开设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.white, in: Capsule())

                PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                    Text("从相册选")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.5)))
                }
            }

            Button("关闭") { onClose() }
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.55))
    }

    private func failureView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
            Text("相机不可用")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Button("关闭") { onClose() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(.white, in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.55))
    }

    private func show(_ text: String) {
        withAnimation { tip = text }
    }
}

// MARK: - 相机

/// 相机会话 + 变焦 / 对焦 / 闪光灯状态。
final class QRScannerModel: NSObject, ObservableObject {

    enum Status: Equatable {
        case idle
        case running
        case denied
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var zoomFactor: CGFloat = 1
    @Published private(set) var maxZoom: CGFloat = 1
    @Published private(set) var torchAvailable = false
    @Published private(set) var torchOn = false

    let session = AVCaptureSession()

    var onCode: ((String) -> Void)?

    private let sessionQueue = DispatchQueue(label: "com.world28.zontesapp.qr.session")
    private var device: AVCaptureDevice?
    private var started = false
    private var lastCode: String?
    private var lastCodeAt = Date.distantPast
    private var observer: NSObjectProtocol?

    var zoomStops: [CGFloat] {
        var seen = Set<CGFloat>()
        return [1, 2, 3]
            .map { min(CGFloat($0), maxZoom) }
            .filter { $0 >= 1 && seen.insert($0).inserted }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func start() {
        observeForeground()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureAndStart()
                    } else {
                        self?.status = .denied
                    }
                }
            }
        case .denied, .restricted:
            status = .denied
        @unknown default:
            status = .denied
        }
    }

    func stop() {
        started = false
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            if let device = self.device, device.hasTorch, device.torchMode != .off {
                try? device.lockForConfiguration()
                device.torchMode = .off
                device.unlockForConfiguration()
            }
            DispatchQueue.main.async {
                self.torchOn = false
                if self.status == .running { self.status = .idle }
            }
        }
    }

    /// 相册识别前先暂停预览，避免连续触发。
    func pause() {
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
    }

    // MARK: 配置

    private func observeForeground() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
            switch self.status {
            case .denied, .failed:
                self.started = false
                self.configureAndStart()
            case .running:
                self.sessionQueue.async {
                    if self.started, !self.session.isRunning { self.session.startRunning() }
                }
            default:
                break
            }
        }
    }

    private func configureAndStart() {
        guard !started else { return }
        started = true
        status = .running

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            if self.session.inputs.isEmpty {
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                        ?? AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.started = false
                        self.status = .failed("没有找到可用的后置摄像头")
                    }
                    return
                }
                self.device = device
                self.session.addInput(input)

                let output = AVCaptureMetadataOutput()
                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: .main)
                    output.metadataObjectTypes = [.qr]
                }
            }

            self.session.commitConfiguration()

            let maxZoom = min(self.device?.maxAvailableVideoZoomFactor ?? 1, 6)
            let torch = self.device?.hasTorch ?? false
            DispatchQueue.main.async {
                self.maxZoom = max(1, maxZoom)
                self.torchAvailable = torch
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    // MARK: 变焦

    func setZoom(_ factor: CGFloat, animated: Bool = false) {
        guard let device else { return }
        let target = max(1, min(factor, maxZoom))
        sessionQueue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            if animated {
                device.ramp(toVideoZoomFactor: target, withRate: 12)
            } else {
                device.videoZoomFactor = target
            }
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.zoomFactor = target }
        }
    }

    func resetZoom() {
        setZoom(1, animated: true)
    }

    // MARK: 闪光灯

    func toggleTorch() {
        guard let device, device.hasTorch else { return }
        let on = !torchOn
        sessionQueue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            if on {
                try? device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.torchOn = on }
        }
    }

    // MARK: 对焦

    func focus(at devicePoint: CGPoint) {
        guard let device else { return }
        sessionQueue.async {
            guard (try? device.lockForConfiguration()) != nil else { return }
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = devicePoint
                device.focusMode = .autoFocus
                if device.isSmoothAutoFocusSupported { device.isSmoothAutoFocusEnabled = true }
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = devicePoint
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        }
    }
}

extension QRScannerModel: AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue, !value.isEmpty else { return }
        // 同一个码 1.5 秒内只回调一次，避免散焦时刷屏。
        if value == lastCode, Date().timeIntervalSince(lastCodeAt) < 1.5 { return }
        lastCode = value
        lastCodeAt = Date()
        onCode?(value)
    }
}

// MARK: - 预览层

struct CameraPreview: UIViewRepresentable {
    @ObservedObject var model: QRScannerModel

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.attach(session: model.session, model: model)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.model = model
    }

    /// 承载 `AVCaptureVideoPreviewLayer`，顺带处理点按对焦与捏合变焦。
    final class PreviewView: UIView {
        weak var model: QRScannerModel?

        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var baseZoom: CGFloat = 1
        private weak var reticle: UIView?

        func attach(session: AVCaptureSession, model: QRScannerModel) {
            self.model = model
            guard previewLayer == nil else { return }
            let videoLayer = AVCaptureVideoPreviewLayer(session: session)
            videoLayer.videoGravity = .resizeAspectFill
            layer.addSublayer(videoLayer)
            previewLayer = videoLayer

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            addGestureRecognizer(tap)
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            addGestureRecognizer(pinch)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer?.frame = bounds
            CATransaction.commit()
        }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            let point = gesture.location(in: self)
            guard let previewLayer else { return }
            let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)
            model?.focus(at: devicePoint)
            showReticle(at: point)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let model else { return }
            switch gesture.state {
            case .began:
                baseZoom = model.zoomFactor
            case .changed:
                model.setZoom(baseZoom * gesture.scale)
            default:
                break
            }
        }

        private func showReticle(at point: CGPoint) {
            reticle?.removeFromSuperview()
            let size: CGFloat = 74
            let box = UIView(frame: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
            box.layer.borderColor = UIColor(Theme.Palette.accent).cgColor
            box.layer.borderWidth = 1.5
            box.layer.cornerRadius = 10
            box.isUserInteractionEnabled = false
            addSubview(box)
            reticle = box

            box.transform = CGAffineTransform(scaleX: 1.25, y: 1.25)
            UIView.animate(withDuration: 0.22, animations: {
                box.transform = .identity
            })
            UIView.animate(withDuration: 0.3, delay: 0.7, options: [.curveEaseOut], animations: {
                box.alpha = 0
            }, completion: { _ in
                box.removeFromSuperview()
            })
        }
    }
}

// MARK: - 相册解码

enum QRImageDecoder {
    static func decode(_ data: Data) -> String? {
        guard let image = UIImage(data: data), let cgImage = image.cgImage else { return nil }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(
            cgImage: cgImage,
            orientation: CGImagePropertyOrientation(image.imageOrientation),
            options: [:]
        )
        try? handler.perform([request])
        return request.results?.first?.payloadStringValue
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
