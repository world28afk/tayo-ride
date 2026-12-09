import SwiftUI
import ReplayKit
import NetworkExtension
import TayoCore

/// 投屏手机画面。
///
/// 官方 1.67 把投屏拆成两个功能：「投屏导航」和「投屏手机画面」。
/// 手机画面走 ReplayKit 广播扩展采集，再把帧交给传输层（官方用的是
/// `ReplaykitMirror.appex` + EasyConnect/H.264 通道）。
///
/// 这里提供完整采集侧：系统广播选择器 + 扩展写入共享容器 + 实时预览。
/// 传输层复用 `TCPFrameTransport`，地址可在页面里配置。
struct ScreenMirrorPanel: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var latestImage: UIImage?
    @State private var lastFrameAt: Date?
    @State private var isPreviewing = false
    @State private var host = "192.168.3.1"
    @State private var port = "8082"
    @State private var transportError: String?
    @State private var timer: Timer?
    @State private var isSending = false

    // 仪表投屏二维码
    @State private var showScanner = false
    @State private var qrText = ""
    @State private var machineType = ""
    @State private var ssid = ""
    @State private var wifiPassword = ""
    @State private var joinedInstrument = false
    @State private var joinError: String?

    private let broadcastExtensionID = "com.world28.zontesapp.broadcast"

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            hero
            connectCard
            if joinedInstrument {
                startCard
                previewCard
                transportCard
            }
            helpCard
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
        .onChange(of: env.tft.isRunning) { running in
            joinedInstrument = running
        }
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerView(
                title: "扫描仪表投屏二维码",
                hint: "将仪表上的二维码放入框内",
                onCode: { code in
                    showScanner = false
                    qrText = code
                    handleQR(code)
                },
                onClose: { showScanner = false }
            )
        }
    }

    private var hero: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ZStack {
                Circle()
                    .fill(Theme.Palette.accent.opacity(0.12))
                    .frame(width: 84, height: 84)
                Image(systemName: "rectangle.on.rectangle.angled")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.Palette.accent)
            }
            Text("手机投屏")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.Palette.textPrimary)
            Text("扫描仪表二维码，把手机画面投到仪表")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.md)
    }

    // MARK: - 扫码连接仪表

    private var connectCard: some View {
        Card {
            VStack(alignment: .center, spacing: Theme.Spacing.sm) {
                SectionHeader("连接仪表", subtitle: joinedInstrument ? "已连接" : "先扫描仪表二维码")
                Text("仪表打开「手机投屏」界面后会显示二维码。先扫码连接仪表 WiFi，再开始投屏。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("扫描仪表二维码", systemImage: "qrcode.viewfinder") {
                        showScanner = true
                    }
                    SecondaryButton("重连", systemImage: "wifi") {
                        joinWiFi()
                    }
                    .disabled(ssid.isEmpty)
                }

                if !machineType.isEmpty {
                    InfoRow("仪表机型", value: machineType)
                }
                if !ssid.isEmpty {
                    InfoRow("仪表 WiFi", value: ssid)
                }
                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(joinedInstrument ? "TFT 已连接" : "未连接仪表",
                               color: joinedInstrument ? Theme.Palette.success : Theme.Palette.textSecondary)
                    StatusPill(env.tft.status, color: Theme.Palette.textSecondary)
                }
                if let tftError = env.tft.errorText {
                    Text(tftError)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                }
                if let joinError {
                    Text(joinError)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                }
            }
        }
    }

    private func handleQR(_ raw: String) {
        let params = InstrumentFirmwareView.queryParameters(raw)
        machineType = params["machinetype"] ?? params["machine_type"] ?? ""
        ssid = params["ssid"] ?? params["wifi"] ?? params["wifi_ssid"] ?? params["ota_wifi"] ?? ""
        wifiPassword = params["pwd"] ?? params["password"] ?? params["ota_wifi_pwd"] ?? params["wifi_pwd"] ?? ""
        joinError = nil
        guard !ssid.isEmpty else {
            joinError = "二维码里没有 ssid，请确认扫描的是仪表投屏二维码。"
            return
        }
        joinWiFi()
    }

    private func joinWiFi() {
        guard !qrText.isEmpty else { return }
        env.tft.start(qr: qrText)
        joinedInstrument = env.tft.isRunning
        env.projection.adopt(ssid: ssid, machineType: machineType)
        host = env.projection.host
        port = env.projection.port
        env.toast = "正在连接仪表投屏"
    }

    // MARK: - 采集

    private var startCard: some View {
        Card {
            VStack(alignment: .center, spacing: Theme.Spacing.sm) {
                SectionHeader("手机画面", subtitle: isBroadcasting ? "正在采集" : "未开始")
                Text("点击下方按钮，在系统弹窗里选择「仕途投屏」开始直播。开始后切到任意 App，画面都会持续采集。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: Theme.Spacing.md) {
                    BroadcastPickerButton(extensionID: broadcastExtensionID)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开始 / 停止投屏")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text(isBroadcasting ? "系统广播已连接" : "调起系统广播面板")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Spacer()
                }

                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(isBroadcasting ? "采集中" : "未采集",
                               color: isBroadcasting ? Theme.Palette.success : Theme.Palette.textSecondary)
                    if let lastFrameAt {
                        StatusPill("最近帧 \(lastFrameAt.formatted(date: .omitted, time: .standard))",
                                   color: Theme.Palette.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - 预览

    private var previewCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("实时预览", subtitle: "确认采集是否正常")
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                        .fill(Theme.Palette.surfaceSecondary)
                    if let latestImage {
                        Image(uiImage: latestImage)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "rectangle.on.rectangle.slash")
                                .font(.system(size: 28))
                                .foregroundStyle(Theme.Palette.textSecondary)
                            Text("还没有收到画面")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
                .frame(height: 200)

                Button {
                    MirrorFrameStore.clear()
                    latestImage = nil
                    lastFrameAt = nil
                } label: {
                    Label("清空预览", systemImage: "trash")
                        .font(Theme.Font.caption)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - 传输

    private var transportCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("传输", subtitle: "把画面送到仪表")
                HStack(spacing: Theme.Spacing.sm) {
                    TextField("主机", text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                        .padding(8)
                        .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                    TextField("端口", text: $port)
                        .keyboardType(.numberPad)
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 80)
                        .padding(8)
                        .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }
                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton(isSending ? "停止发送" : "开始发送",
                                  systemImage: isSending ? "stop.fill" : "paperplane.fill") {
                        toggleTransport()
                    }
                }
                if let transportError {
                    Text(transportError)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                }
                Text("官方通道是 EasyConnect（H.264 over TCP），地址由车机侧发起。这里先支持直连地址，用于自定义/调试。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var helpCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader("没有画面？")
                Text("1. 确认「设置 → 控制中心」里已添加屏幕录制。\n2. 点击开始后，在系统列表里选择「仕途投屏」。\n3. 首次使用需要允许「屏幕录制」权限。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    // MARK: - 状态

    private var isBroadcasting: Bool {
        guard let lastFrameAt else { return false }
        return Date().timeIntervalSince(lastFrameAt) < 3
    }

    private func startPolling() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in
                if let frame = MirrorFrameStore.latest() {
                    if lastFrameAt != frame.date {
                        lastFrameAt = frame.date
                        latestImage = UIImage(data: frame.data)
                    }
                }
            }
        }
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func toggleTransport() {
        if isSending {
            env.navigation.mirrorTransport?.stop()
            env.navigation.mirrorTransport = nil
            isSending = false
            return
        }
        guard let value = UInt16(port), !host.isEmpty else {
            transportError = "主机或端口不合法"
            return
        }
        let transport = TCPFrameTransport(host: host, port: value)
        transport.maxFPS = 8
        env.navigation.mirrorTransport = transport
        isSending = true
        transportError = nil
        Task {
            do {
                try await transport.start()
                await pushFrames(transport)
            } catch {
                transportError = error.localizedDescription
                isSending = false
            }
        }
    }

    /// 从共享容器取帧并推给传输层。
    private func pushFrames(_ transport: TCPFrameTransport) async {
        while isSending {
            if let frame = MirrorFrameStore.latest(),
               let image = UIImage(data: frame.data),
               let cgImage = image.cgImage {
                try? await transport.send(frame: ProjectionFrame(
                    image: cgImage,
                    timestamp: frame.date
                ))
            }
            try? await Task.sleep(nanoseconds: 125_000_000)
        }
    }
}

/// 系统广播选择器。点击后由系统弹出「开始直播」面板。
struct BroadcastPickerButton: UIViewRepresentable {
    let extensionID: String

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: .zero)
        view.preferredExtension = extensionID
        view.showsMicrophoneButton = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = extensionID
    }
}
