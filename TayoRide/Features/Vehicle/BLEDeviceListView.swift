import SwiftUI

struct BLEDeviceListView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if env.ble.devices.isEmpty {
                        HStack {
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
                                HStack {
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
                    Text("请先打开手机蓝牙，并靠近车辆。车辆名通常以 PKE 开头。")
                }
            }
            .navigationTitle("连接车辆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("刷新") { env.ble.startScanning() }
                }
            }
            .onAppear { env.ble.startScanning() }
            .onDisappear { env.startAutoConnectScanIfNeeded() }
        }
    }
}
