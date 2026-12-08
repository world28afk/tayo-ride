import SwiftUI
import TayoCore

enum FlashJob: Identifiable {
    case dashboard(LocalFirmware)
    case wifi(LocalFirmware)

    var id: String {
        switch self {
        case .dashboard(let firmware): return "ble-\(firmware.id)"
        case .wifi(let firmware): return "wifi-\(firmware.id)"
        }
    }

    var firmware: LocalFirmware {
        switch self {
        case .dashboard(let firmware): return firmware
        case .wifi(let firmware): return firmware
        }
    }

    var isDashboard: Bool {
        if case .dashboard = self { return true }
        return false
    }
}

struct FirmwareDetailView: View {
    @EnvironmentObject private var env: AppEnvironment
    let item: FirmwareItem

    @State private var local: LocalFirmware?
    @State private var isDownloading = false
    @State private var downloadProgress: Double = 0
    @State private var errorText: String?
    @State private var job: FlashJob?

    private var vehicle: Vehicle? { env.session.currentVehicle }

    /// 出厂初始版本没有下载包，只能查看，不能刷写。
    private var isFactoryOnly: Bool { item.downloadURL == nil }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                headerCard
                infoCard
                if let notes = item.releaseNotes, !notes.isEmpty {
                    notesCard(notes)
                }
                actionSection
                if let errorText {
                    Card {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("固件详情")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $job) { job in
            FlashProgressView(job: job)
                .environmentObject(env)
                .interactiveDismissDisabled()
        }
    }

    private var headerCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text(item.type.displayName)
                        .font(Theme.Font.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Theme.Palette.accent.opacity(0.12), in: Capsule())
                        .foregroundStyle(Theme.Palette.accent)
                    Spacer()
                    if isFactoryOnly {
                        StatusPill("出厂版本", color: Theme.Palette.textSecondary)
                    } else if item.type == .dashboard {
                        StatusPill("BLE 刷写", color: Theme.Palette.success)
                    } else {
                        StatusPill("WiFi OTA", color: Theme.Palette.warning)
                    }
                }
                Text(item.versionName)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text(item.name)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var infoCard: some View {
        Card {
            VStack(spacing: 0) {
                InfoRow("版本号", value: item.displayVersion)
                Divider().background(Theme.Palette.separator)
                InfoRow("适用车型", value: item.modelCode ?? vehicle?.modelCode ?? "通用")
                Divider().background(Theme.Palette.separator)
                InfoRow("文件大小", value: item.fileSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "未知")
                Divider().background(Theme.Palette.separator)
                InfoRow("CRC32", value: item.crc32 ?? "--")
                Divider().background(Theme.Palette.separator)
                InfoRow("发布时间", value: item.createdAt?.formatted(date: .numeric, time: .shortened) ?? "--")
            }
        }
    }

    private func notesCard(_ notes: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                SectionHeader("更新说明")
                Text(notes)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var actionSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if isFactoryOnly {
                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        SectionHeader("初始版本")
                        Text("这是车辆出厂自带的仪表固件版本，云端没有提供下载包，因此不能直接刷写。车辆当前使用的就是该版本。")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Text("如果已经从官方渠道拿到出厂固件包，可到「固件中心 → 本地固件」导入后刷写。")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            } else if let local {
                PrimaryButton("开始刷写", systemImage: "bolt.fill") {
                    job = item.type == .dashboard ? .dashboard(local) : .wifi(local)
                }
                Text("已下载：\(local.fileURL.lastPathComponent) · \(ByteCountFormatter.string(fromByteCount: local.byteCount, countStyle: .file))")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            } else {
                PrimaryButton(
                    isDownloading ? "下载中 \(Int(downloadProgress * 100))%" : "下载固件",
                    systemImage: "arrow.down.circle",
                    isLoading: isDownloading
                ) {
                    Task { await download() }
                }
            }

            if item.type != .dashboard {
                Text("ECU / PKE 走车辆热点 OTA。默认演练模式（不实际下发），确认抓包后再关闭。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func download() async {
        guard item.downloadURL != nil else {
            errorText = "初始版本没有下载包，无需升级。"
            return
        }
        isDownloading = true
        errorText = nil
        defer { isDownloading = false }
        do {
            local = try await env.downloader.download(item)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
