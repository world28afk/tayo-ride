import SwiftUI
import TayoCore

/// 首页「车辆信息」小模块的详情。
struct VehicleInfoSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var showConnection = false
    @State private var showBind = false
    @State private var isRefreshing = false

    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    statusCard
                    infoCard
                    actions
                }
                .padding(Theme.Spacing.md)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("车辆信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showConnection) {
                BLEDeviceListView().environmentObject(env)
            }
            .sheet(isPresented: $showBind) {
                ManualBindVehicleView().environmentObject(env)
            }
        }
    }

    private var statusCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text(vehicle?.displayName ?? "未绑定车辆")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Spacer()
                    StatusPill(
                        env.ble.state.isConnected ? "蓝牙已连接" : "蓝牙未连接",
                        color: env.ble.state.isConnected ? Theme.Palette.success : Theme.Palette.textSecondary
                    )
                }
                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(env.carSocket.state.text,
                               color: env.carSocket.isReady ? Theme.Palette.success : Theme.Palette.textSecondary)
                    if let locked = env.ble.lockState ?? env.carSocket.remoteLocked {
                        StatusPill(locked ? "已上锁" : "已解锁",
                                   color: locked ? Theme.Palette.success : Theme.Palette.warning)
                    }
                }
                Button {
                    Task { await refreshRemote() }
                } label: {
                    Label(isRefreshing ? "刷新中…" : "刷新 4G 状态", systemImage: "arrow.clockwise")
                        .font(Theme.Font.caption)
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshing)
            }
        }
    }

    private var infoCard: some View {
        Card {
            VStack(spacing: 0) {
                InfoRow("车型", value: vehicle?.modelName ?? "--")
                Divider().background(Theme.Palette.separator)
                InfoRow("车牌", value: vehicle?.plateNumber?.isEmpty == false ? vehicle!.plateNumber! : "未填写")
                Divider().background(Theme.Palette.separator)
                InfoRow("PKE 码", value: masked(vehicle?.pkeCode))
                Divider().background(Theme.Palette.separator)
                InfoRow("MCU ID", value: masked(vehicle?.mcuid))
                Divider().background(Theme.Palette.separator)
                InfoRow("车架号", value: masked(vehicle?.vin))
                Divider().background(Theme.Palette.separator)
                InfoRow("仪表版本", value: vehicle?.firmwareVersion ?? "--")
                Divider().background(Theme.Palette.separator)
                InfoRow("数字钥匙", value: "\(vehicle?.keysCount ?? 0) 把")
            }
        }
    }

    private var actions: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SecondaryButton("连接车辆", systemImage: "antenna.radiowaves.left.and.right") {
                showConnection = true
            }
            if vehicle == nil {
                SecondaryButton("手动绑定车辆", systemImage: "plus.circle") {
                    showBind = true
                }
            }
        }
    }

    private func refreshRemote() async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let target = try await env.prepareSocket()
            try await env.carSocket.refresh(
                userCode: target.userCode,
                pkeCode: target.pkeCode,
                mcuid: target.mcuid
            )
            env.toast = "已请求刷新车辆状态"
        } catch {
            env.toast = error.localizedDescription
        }
    }

    private func masked(_ value: String?) -> String {
        guard let value, value.count > 8 else { return value ?? "--" }
        return String(value.prefix(4)) + "…" + String(value.suffix(4))
    }
}

/// 首页「通信日志」小模块的详情。
struct CommLogSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if env.ble.frameLog.isEmpty {
                        Text("暂无通信记录。连接车辆后，收发帧会显示在这里。")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    } else {
                        ForEach(env.ble.frameLog.indices.reversed(), id: \.self) { index in
                            Text(env.ble.frameLog[index])
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(Theme.Spacing.md)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("通信日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
