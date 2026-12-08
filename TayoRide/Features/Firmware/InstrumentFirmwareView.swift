import SwiftUI
import AVFoundation
import TayoCore

/// 仪表固件。
///
/// 两条数据来源：
/// 1. **当前车型**：`getFirmWareList/redis/{pkeCode}` 与 `getFirmWareHistory/{pkeCode}`
///    里的 `LCM固件` 分组，按 pkeCode 直接查询，**不需要扫码**。
/// 2. **按仪表机型**：`getInstrumentList?firmware=<machinetype>&itemCode=<itemCode>`，
///    `machinetype` 来自仪表升级界面的二维码（例如 `ZT150X_1.62`）。
///
/// 所以默认展示当前车型 LCM 固件；扫码只作为“查其他仪表/兜底”的可选入口。
struct InstrumentFirmwareView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = FirmwareViewModel()

    @State private var qrText = ""
    @State private var machineType = ""
    @State private var qrVersion = ""
    @State private var qrVersions: [FirmwareItem] = []
    @State private var isLoadingQR = false
    @State private var errorText: String?
    @State private var showScanner = false
    @State private var qrLoadedOnce = false

    private var vehicle: Vehicle? { env.session.currentVehicle }

    /// 当前车型的 LCM / 仪表固件（不需要扫码）。
    private var currentGroups: [FirmwareGroup] { model.history(for: .dashboardOnly) }

    private var currentCount: Int {
        currentGroups.reduce(0) { $0 + $1.versions.count }
    }

    private var cacheKey: String {
        "instrument.machinetype.\(vehicle?.pkeCode ?? "default")"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                currentSection
                if let errorText {
                    Card {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
                scanCard
                if qrLoadedOnce {
                    qrSection
                }
                helpCard
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("仪表固件")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let pke = vehicle?.pkeCode, !pke.isEmpty {
                await model.load(api: env.api, pkeCode: pke)
            }
            await restoreCached()
        }
        .refreshable {
            if let pke = vehicle?.pkeCode, !pke.isEmpty {
                await model.load(api: env.api, pkeCode: pke)
            }
            if !machineType.isEmpty {
                await loadQR()
            }
        }
        .sheet(isPresented: $showScanner) {
            QRScannerView { code in
                showScanner = false
                qrText = code
                applyQR(code)
            }
        }
    }

    // MARK: - 当前车型（无需扫码）

    private var currentSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader(
                "当前车型仪表固件",
                subtitle: "\(vehicle?.modelName ?? "未选择车辆") · 共 \(currentCount) 个版本"
            )

            if model.isLoading && currentGroups.isEmpty {
                Card {
                    HStack(spacing: Theme.Spacing.sm) {
                        ProgressView()
                        Text("正在读取当前车型的 LCM 固件…")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            } else if currentGroups.isEmpty {
                Card {
                    EmptyStateView(
                        systemImage: "rectangle.on.rectangle.angled",
                        title: "当前车型暂未发布仪表固件",
                        message: "云端 `LCM固件` 分组为空。可下滑扫描仪表二维码，按仪表机型查询。"
                    )
                }
            } else {
                ForEach(currentGroups) { group in
                    Card {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            HStack {
                                Text(group.displayName)
                                    .font(Theme.Font.headline)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Spacer()
                                if let current = group.currentVersion, !current.isEmpty {
                                    Text("当前 \(current)")
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(Theme.Palette.textSecondary)
                                }
                            }
                            ForEach(group.versions) { item in
                                versionRow(item)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 按机型查询（可选）

    private var scanCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("按仪表机型查询", subtitle: "可选：扫描仪表升级二维码")
                Text("当前车型的 LCM 固件已经直接显示。只有列表为空、或要看其他仪表时，才需要扫描仪表升级界面上的二维码。")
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
                    .background(
                        Theme.Palette.surfaceSecondary,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    )

                if !machineType.isEmpty {
                    InfoRow("机型", value: machineType)
                    if !qrVersion.isEmpty {
                        InfoRow("仪表当前版本", value: qrVersion)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var qrSection: some View {
        if isLoadingQR {
            ProgressView().padding(.top, 10)
        } else if qrVersions.isEmpty {
            Card {
                EmptyStateView(
                    systemImage: "tray",
                    title: "该机型没有可下载固件",
                    message: "云端 `getInstrumentList` 未返回该机型的版本。"
                )
            }
        } else {
            VStack(spacing: Theme.Spacing.sm) {
                SectionHeader("机型 \(machineType)", subtitle: "共 \(qrVersions.count) 个版本")
                ForEach(qrVersions) { item in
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

    private func versionRow(_ item: FirmwareItem) -> some View {
        NavigationLink {
            FirmwareDetailView(item: item).environmentObject(env)
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: item.downloadURL == nil ? "info.circle" : "arrow.down.circle")
                    .foregroundStyle(item.downloadURL == nil ? Theme.Palette.textSecondary : Theme.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.versionName)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(1)
                    if item.downloadURL == nil {
                        Text("初始版本")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.Palette.accent.opacity(0.12), in: Capsule())
                            .foregroundStyle(Theme.Palette.accent)
                    }
                    if let notes = item.releaseNotes, !notes.isEmpty {
                        Text(notes)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                if let crc = item.crc32, !crc.isEmpty {
                    Text(crc.prefix(8))
                        .font(Theme.Font.mono)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var helpCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader("说明")
                Text("当前车型固件来自 `getFirmWareList/redis/{pkeCode}` / `getFirmWareHistory/{pkeCode}` 的 `LCM固件` 分组，不需要扫码。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text("如果该车型没有 LCM 版本，再扫描仪表升级界面的二维码：`machinetype` 会用于 `getInstrumentList?firmware=<machinetype>`。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text("刷写仪表前请保持车辆上电、手机与仪表距离 2 米内。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    // MARK: - 扫码 / 缓存

    /// 扫过之后记住机型，下次自动恢复；但当前车型区块始终独立展示。
    private func restoreCached() async {
        guard machineType.isEmpty,
              let cached = UserDefaults.standard.string(forKey: cacheKey),
              !cached.isEmpty else { return }
        machineType = cached
        qrVersion = cached.split(separator: "_").last.map(String.init) ?? ""
        await loadQR()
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
        qrVersion = type.split(separator: "_").last.map(String.init) ?? ""
        UserDefaults.standard.set(type, forKey: cacheKey)
        errorText = nil
        Task { await loadQR() }
    }

    private func loadQR() async {
        guard !machineType.isEmpty else { return }
        isLoadingQR = true
        qrLoadedOnce = true
        errorText = nil
        defer { isLoadingQR = false }
        do {
            qrVersions = try await env.api.loadInstrumentFirmware(
                machineType: machineType,
                itemCode: vehicle?.modelCode
            )
            if qrVersions.isEmpty {
                errorText = "云端没有返回机型 \(machineType) 的仪表固件。"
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

/// 简易二维码扫描器（仅在“按仪表机型查询”时使用）。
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
