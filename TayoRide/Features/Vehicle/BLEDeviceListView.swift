import SwiftUI

struct BLEDeviceListView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    private var isConnected: Bool { env.ble.state.isConnected }
    private var isConnecting: Bool {
        if case .connecting = env.ble.state { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            List {
                if isConnected || isConnecting {
                    connectedSection
                } else {
                    scanSection
                }
            }
            .navigationTitle("连接车辆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
                if !isConnected && !isConnecting {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("刷新") { env.ble.startScanning() }
                    }
                }
            }
            .onAppear {
                // 已连接时不要重新扫描：车机连上后不再广播，扫描只会把状态打回“搜索中”。
                if !isConnected && !isConnecting {
                    env.ble.startScanning()
                }
            }
            .onDisappear { env.startAutoConnectScanIfNeeded() }
        }
    }

    // MARK: - 已连接

    private var connectedSection: some View {
        Group {
            Section("当前连接") {
                HStack(spacing: Theme.Spacing.md) {
                    Circle()
                        .fill(isConnected ? Theme.Palette.success : Theme.Palette.warning)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(env.ble.connectedName ?? "车辆")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text(env.ble.state.displayText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Spacer()
                    Button("断开") { env.ble.disconnect() }
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                }
            }

            Section {
                Button {
                    env.ble.disconnect()
                    env.ble.startScanning()
                } label: {
                    Label("搜索其他车辆", systemImage: "arrow.clockwise")
                        .font(Theme.Font.body)
                }
            } footer: {
                Text("已连接的车辆通常不再广播，所以不会出现在扫描列表里。需要换车时先断开再搜索。")
            }
        }
    }

    // MARK: - 扫描

    private var scanSection: some View {
        Section {
            if env.ble.devices.isEmpty {
                HStack(spacing: Theme.Spacing.sm) {
                    ProgressView()
                    Text("正在搜索附近的车辆…")
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .padding(.vertical, 8)
            } else {
                ForEach(env.ble.devices) { device in
                    Button {
                        env.connect(to: device)
                        dismiss()
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "motorcycle")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Theme.Palette.accent)
                                .frame(width: 34, height: 34)
                                .background(Theme.Palette.accent.opacity(0.10), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                    .font(Theme.Font.headline)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Text(device.mcuid ?? "未知 MCU")
                                    .font(Theme.Font.mono)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            Text("\(device.rssi) dBm")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            Text("附近的车辆")
        } footer: {
            Text("请先打开手机蓝牙并靠近车辆。车辆名通常以 PKE 开头；找不到时点左上角「刷新」。")
        }
    }
}
