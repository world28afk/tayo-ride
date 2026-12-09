import SwiftUI
import ReplayKit
import TayoCore

/// 手机投屏。
///
/// 链路：ReplayKit 广播扩展采集整屏 → App Group 最新帧 → TFT EasyConn
/// （H.264 Annex-B，10920/10921/10922 拉模式）→ 仪表。
///
/// 旧版这里还有一个「直连 TCP 192.168.3.1:8082」的调试开关，它和仪表的
/// 真实协议完全对不上，已经删除；现在只保留真正能出画面的 EasyConn。
struct ScreenMirrorPanel: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var latestImage: UIImage?
    @State private var lastFrameAt: Date?
    @State private var timer: Timer?

    // 仪表投屏二维码
    @State private var showScanner = false
    @State private var qrText = ""
    @State private var machineType = ""
    @State private var ssid = ""
    @State private var joinError: String?

    private let broadcastExtensionID = "com.world28.zontesapp.broadcast"

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            hero
            connectCard
            if joinedInstrument {
                startCard
                previewCard
            }
            helpCard
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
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

    private var joinedInstrument: Bool {
        env.tft.isRunning || !ssid.isEmpty
    }

    private var isIOS27OrLater: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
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
            Text("扫描仪表二维码，把手机画面通过 EasyConn 投到仪表")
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
                SectionHeader("连接仪表", subtitle: env.tft.status)
                Text("仪表打开「手机投屏」界面后会显示二维码。扫描后 App 会加入仪表 Wi-Fi，并在手机上监听 10922 / 10921 / 10920 等仪表回连。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("扫描仪表二维码", systemImage: "qrcode.viewfinder") {
                        showScanner = true
                    }
                    SecondaryButton("重连", systemImage: "arrow.clockwise") {
                        reconnect()
                    }
                    .disabled(qrText.isEmpty)
                }

                if !qrText.isEmpty {
                    Button {
                        joinError = nil
                        env.tft.startManual(qr: qrText)
                    } label: {
                        Label("我已手动连接仪表 WiFi", systemImage: "wifi")
                            .font(Theme.Font.caption)
                    }
                    .buttonStyle(.bordered)
                }

                if !machineType.isEmpty {
                    InfoRow("仪表机型", value: machineType)
                }
                if !ssid.isEmpty {
                    InfoRow("仪表 WiFi", value: ssid)
                }
                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(
                        env.tft.isRunning ? "EasyConn 已启动" : "未连接仪表",
                        color: env.tft.isRunning ? Theme.Palette.success : Theme.Palette.textSecondary
                    )
                    StatusPill(env.tft.status, color: Theme.Palette.textSecondary)
                }
                if let tftError = env.tft.errorText {
                    Text(tftError)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                        .multilineTextAlignment(.center)
                }
                if let joinError {
                    Text(joinError)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private func handleQR(_ raw: String) {
        machineType = ""
        ssid = ""
        joinError = nil
        do {
            let instrument = try TFTQRCodeParser.parse(raw)
            machineType = instrument.machineType ?? ""
            ssid = instrument.ssid
            env.tft.start(qr: raw)
        } catch {
            joinError = error.localizedDescription
        }
    }

    private func reconnect() {
        guard !qrText.isEmpty else {
            joinError = "请先扫描仪表二维码"
            return
        }
        joinError = nil
        env.tft.start(qr: qrText)
    }

    // MARK: - 采集

    private var startCard: some View {
        Card {
            VStack(alignment: .center, spacing: Theme.Spacing.sm) {
                SectionHeader("手机画面", subtitle: env.mirror.status)
                Text(env.mirror.statusDetail)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)

                if env.mirror.supportsSystemPicker {
                    // iOS 27 起 ReplayKit 广播选择器被废弃，改走系统内容共享选择器。
                    PrimaryButton(env.mirror.isCapturing ? "重新选择投屏内容" : "开始系统投屏",
                                  systemImage: "rectangle.on.rectangle") {
                        env.mirror.start()
                    }
                    Text("在弹出的系统面板里选择「整个屏幕」，即可把任意 App 的画面投到仪表。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .multilineTextAlignment(.center)
                } else if isIOS27OrLater {
                    // iOS 27 但当前包没有 ScreenCaptureKit（旧 SDK 构建）：
                    // 系统广播已废弃，先走应用内录制，保证能出画面。
                    PrimaryButton("开始应用内录制", systemImage: "record.circle") {
                        env.mirror.start()
                    }
                    Text("当前安装包未包含 iOS 27 的 ScreenCaptureKit（需用 Xcode 27 构建），先用应用内录制。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                        .multilineTextAlignment(.center)
                } else {
                    HStack(spacing: Theme.Spacing.md) {
                        BroadcastPickerButton(extensionID: broadcastExtensionID)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("系统广播（iOS 26 及更早）")
                                .font(Theme.Font.headline)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Text("点击左侧系统按钮，选择「仕途投屏」")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                        Spacer()
                    }
                    PrimaryButton("应用内录制（备用）", systemImage: "record.circle") {
                        env.mirror.start()
                    }
                }

                if env.mirror.isCapturing {
                    SecondaryButton("停止录制", systemImage: "stop.fill") {
                        env.mirror.stop()
                    }
                }

                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(isBroadcasting ? "采集中" : "未采集",
                               color: isBroadcasting ? Theme.Palette.success : Theme.Palette.textSecondary)
                    StatusPill(env.mirror.status, color: Theme.Palette.textSecondary)
                    if let lastFrameAt {
                        StatusPill("最近帧 \(lastFrameAt.formatted(date: .omitted, time: .standard))",
                                   color: Theme.Palette.textSecondary)
                    }
                }
                if let error = env.mirror.errorText {
                    Text(error)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                        .multilineTextAlignment(.center)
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

                HStack(spacing: Theme.Spacing.sm) {
                    Button {
                        MirrorFrameStore.clear()
                        latestImage = nil
                        lastFrameAt = nil
                    } label: {
                        Label("清空预览", systemImage: "trash")
                            .font(Theme.Font.caption)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        env.mirror.stop()
                        env.tft.stop()
                        latestImage = nil
                        lastFrameAt = nil
                    } label: {
                        Label("停止投屏", systemImage: "stop.fill")
                            .font(Theme.Font.caption)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var helpCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader("没有画面？")
                Text("1. 确认仪表已进入「手机投屏」并完成二维码扫描。\n2. iOS 27 及以上：点「开始系统投屏」，在系统面板里选择「整个屏幕」。\n3. iOS 26 及更早：在「控制中心 → 屏幕录制」里选择「仕途投屏」。\n4. 首次使用需要允许「屏幕录制 / 屏幕与系统录音」「本地网络」「相机」「定位」权限。\n5. 如果系统不允许自动加入仪表 Wi-Fi，请到「设置 → 无线局域网」手动加入二维码里的 SSID，再点「我已手动连接仪表 WiFi」。\n6. 如果一直停在「等待仪表连接」，在仪表端退出投屏页再重新进入，或点上方「重连」。")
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
