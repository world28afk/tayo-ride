import SwiftUI
import AVFoundation
import TayoCore

/// 仪表固件。
///
/// 官方流程：仪表进入升级界面后会显示一个二维码，内容形如
/// `xxx?ssid=...&pwd=...&machinetype=ZT150X_1.62`。
/// 云端 `getInstrumentList` 只认 `firmware=<machinetype>`，所以必须先扫码
/// （或手动粘贴二维码内容）才能查到该仪表的固件版本。
struct InstrumentFirmwareView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var qrText = ""
    @State private var machineType = ""
    @State private var currentVersion = ""
    @State private var versions: [FirmwareItem] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var showScanner = false
    @State private var loadedOnce = false

    private var vehicle: Vehicle? { env.session.currentVehicle }

    private var cacheKey: String {
        "instrument.machinetype.\(vehicle?.pkeCode ?? "default")"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                scanCard
                if let errorText {
                    Card {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
                versionList
                helpCard
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("仪表固件")
        .navigationBarTitleDisplayMode(.inline)
        .task { await restoreCached() }
        .sheet(isPresented: $showScanner) {
            QRScannerView { code in
                showScanner = false
                qrText = code
                applyQR(code)
            }
        }
    }

    /// 扫过一次后记住机型，下次直接显示，不用重复扫码。
    private func restoreCached() async {
        guard machineType.isEmpty,
              let cached = UserDefaults.standard.string(forKey: cacheKey),
              !cached.isEmpty else { return }
        machineType = cached
        currentVersion = cached.split(separator: "_").last.map(String.init) ?? ""
        await load()
    }

    private var scanCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("扫描仪表二维码", subtitle: "在仪表「升级」界面查看")
                Text("让仪表进入升级界面，屏幕上会出现二维码。扫描后即可读取该仪表的全部固件版本。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("扫一扫", systemImage: "qrcode.viewfinder") {
                        showScanner = true
                    }
                    SecondaryButton("读取", systemImage: "arrow.clockwise") {
                        applyQR(qrText)
                    }
                }
                TextField("或粘贴二维码内容", text: $qrText, axis: .vertical)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(2...4)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(8)
                    .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))

                if !machineType.isEmpty {
                    InfoRow("机型", value: machineType)
                    if !currentVersion.isEmpty {
                        InfoRow("仪表当前版本", value: currentVersion)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var versionList: some View {
        if isLoading {
            ProgressView().padding(.top, 20)
        } else if versions.isEmpty {
            Card {
                EmptyStateView(
                    systemImage: "rectangle.on.rectangle.angled",
                    title: loadedOnce ? "没有可下载的仪表固件" : "先扫描仪表二维码",
                    message: loadedOnce ? "该机型暂未发布仪表固件。" : "扫描后会列出该仪表的全部历史版本。"
                )
            }
        } else {
            VStack(spacing: Theme.Spacing.sm) {
                SectionHeader("可下载版本", subtitle: "共 \(versions.count) 个")
                ForEach(versions) { item in
                    NavigationLink {
                        FirmwareDetailView(item: item).environmentObject(env)
                    } label: {
                        Card {
                            HStack(spacing: Theme.Spacing.md) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.versionName)
                                        .font(Theme.Font.headline)
                                        .foregroundStyle(Theme.Palette.textPrimary)
                                        .lineLimit(1)
                                    if let notes = item.releaseNotes, !notes.isEmpty {
                                        Text(notes)
                                            .font(Theme.Font.caption)
                                            .foregroundStyle(Theme.Palette.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Theme.Palette.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var helpCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader("说明")
                Text("仪表固件与车型固件是两个入口：车型固件（PKE / TCS / LCM）按 pkeCode 查询；仪表固件必须按仪表二维码里的机型查询。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text("刷写仪表前请保持车辆上电、手机与仪表距离 2 米内。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private func applyQR(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let params = Self.queryParameters(text)
        guard let type = params["machinetype"], !type.isEmpty else {
            errorText = "二维码里没有 machinetype，请确认扫描的是仪表升级二维码。"
            return
        }
        machineType = type
        currentVersion = type.split(separator: "_").last.map(String.init) ?? ""
        UserDefaults.standard.set(type, forKey: cacheKey)
        errorText = nil
        Task { await load() }
    }

    private func load() async {
        guard !machineType.isEmpty else { return }
        isLoading = true
        loadedOnce = true
        errorText = nil
        defer { isLoading = false }
        do {
            versions = try await env.api.loadInstrumentFirmware(
                machineType: machineType,
                itemCode: vehicle?.modelCode
            )
            if versions.isEmpty {
                errorText = "云端没有返回该机型的仪表固件。"
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// 支持完整 URL、`?a=b` 片段、以及 `a=b&c=d`。
    static func queryParameters(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let candidate: String
        if let range = text.range(of: "?") {
            candidate = String(text[range.upperBound...])
        } else {
            candidate = text
        }
        for pair in candidate.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).removingPercentEncoding ?? String(parts[0])
            let value = String(parts[1]).removingPercentEncoding ?? String(parts[1])
            result[key] = value
        }
        return result
    }
}

/// 简易二维码扫描器。
struct QRScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var hasDelivered = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            configure()
        }

        private func configure() {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                return
            }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]

            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            preview = layer

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.startRunning()
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            session.stopRunning()
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard !hasDelivered,
                  let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = object.stringValue else { return }
            hasDelivered = true
            session.stopRunning()
            onCode?(value)
        }
    }
}
