import SwiftUI
import TayoCore

/// 用户自选固件的刷写入口（需求 2）。
struct LocalFirmwareFlashView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    let fileURL: URL

    @State private var type: FirmwareType = .dashboard
    @State private var local: LocalFirmware?
    @State private var job: FlashJob?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    Card {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            Text(fileURL.lastPathComponent)
                                .font(Theme.Font.headline)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            if let local {
                                InfoRow("大小", value: ByteCountFormatter.string(fromByteCount: local.byteCount, countStyle: .file))
                                InfoRow("CRC32", value: local.checksum ?? "--")
                            } else {
                                Text("正在读取文件…")
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                    }

                    Card {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            SectionHeader("固件类型")
                            Picker("类型", selection: $type) {
                                ForEach(FirmwareType.allCases.filter { $0 != .other }, id: \.self) { type in
                                    Text(type.displayName).tag(type)
                                }
                            }
                            .pickerStyle(.segmented)
                            Text(type == .dashboard
                                 ? "仪表固件通过蓝牙刷写，刷写期间请保持车辆通电。"
                                 : "ECU / PKE 固件通过车辆热点 OTA，需先连接车辆 WiFi。")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }

                    if let errorText {
                        Card {
                            Text(errorText)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.danger)
                        }
                    }

                    PrimaryButton("开始刷写", systemImage: "bolt.fill") {
                        start()
                    }
                    .disabled(local == nil)
                    .opacity(local == nil ? 0.5 : 1)
                }
                .padding(.horizontal, Theme.Spacing.md)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("本地固件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .task { load() }
            .sheet(item: $job) { job in
                FlashProgressView(job: job)
                    .environmentObject(env)
                    .interactiveDismissDisabled()
            }
        }
    }

    private func load() {
        do {
            let item = FirmwareItem(
                id: fileURL.lastPathComponent,
                name: fileURL.lastPathComponent,
                versionName: "本地文件",
                type: type
            )
            local = try env.downloader.importLocalFile(fileURL, as: item)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func start() {
        guard let local else { return }
        let item = FirmwareItem(
            id: local.item.id,
            name: local.item.name,
            versionName: local.item.versionName,
            type: type
        )
        let firmware = LocalFirmware(
            item: item,
            fileURL: local.fileURL,
            byteCount: local.byteCount,
            checksum: local.checksum
        )
        job = type == .dashboard ? .dashboard(firmware) : .wifi(firmware)
    }
}
