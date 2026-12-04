import SwiftUI
import TayoCore

struct VehicleView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var showConnection = false
    @State private var showBind = false

    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    profileCard
                    remoteControl
                    navigationEntry
                    keyCard
                    debugCard
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("车辆")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showConnection) {
                BLEDeviceListView()
                    .environmentObject(env)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showBind) {
                ManualBindVehicleView()
                    .environmentObject(env)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var profileCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vehicle?.modelName ?? "未知车型")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text(vehicle?.plateNumber ?? "未绑定车牌")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Spacer()
                    StatusPill(
                        env.ble.state.isConnected ? "已连接" : "未连接",
                        color: env.ble.state.isConnected ? Theme.Palette.success : Theme.Palette.textSecondary
                    )
                }

                Divider().background(Theme.Palette.separator)

                InfoRow("PKE 码", value: masked(vehicle?.pkeCode))
                InfoRow("MCU ID", value: masked(vehicle?.mcuid))
                InfoRow("车架号", value: masked(vehicle?.vin))
                InfoRow("仪表版本", value: vehicle?.firmwareVersion ?? "--")

                if !env.ble.state.isConnected {
                    SecondaryButton("连接车辆", systemImage: "antenna.radiowaves.left.and.right") {
                        showConnection = true
                    }
                    .padding(.top, Theme.Spacing.xs)
                }

                if vehicle == nil {
                    SecondaryButton("手动绑定车辆", systemImage: "plus.circle") {
                        showBind = true
                    }
                    .padding(.top, Theme.Spacing.xs)
                }
            }
        }
    }

    private var remoteControl: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                SectionHeader("远程控制", subtitle: env.ble.state.isReady ? "已就绪" : "需要先连接车辆")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.sm) {
                    controlButton(.lock, systemImage: "lock.fill")
                    controlButton(.unlock, systemImage: "lock.open.fill")
                    controlButton(.fuelTank, systemImage: "fuelpump.fill")
                    controlButton(.seat, systemImage: "carseat.left.fill")
                }
            }
        }
    }

    private func controlButton(_ mark: BikeMark, systemImage: String) -> some View {
        Button {
            Task { try? await env.ble.send(mark) }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .semibold))
                Text(mark.displayName)
                    .font(Theme.Font.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.md)
            .background(Theme.Palette.surfaceSecondary)
            .foregroundStyle(Theme.Palette.textPrimary)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(env.ble.state != .ready)
        .opacity(env.ble.state == .ready ? 1 : 0.45)
    }

    private var navigationEntry: some View {
        VStack(spacing: Theme.Spacing.sm) {
            NavigationLink {
                NavigationScreen()
                    .environmentObject(env)
            } label: {
                entryRow(
                    title: "息屏投屏导航",
                    subtitle: "锁屏后仍持续在仪表上显示路线",
                    systemImage: "location.north.line.fill"
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                VehicleSettingsView()
                    .environmentObject(env)
            } label: {
                entryRow(
                    title: "车辆设置",
                    subtitle: "ESS 双闪、坐垫键、参数读写",
                    systemImage: "slider.horizontal.3"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func entryRow(title: String, subtitle: String, systemImage: String) -> some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text(subtitle)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var keyCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("数字钥匙", subtitle: "PKE 授权与清除")
                InfoRow("授权状态", value: "已绑定")
                InfoRow("数字钥匙", value: "\(vehicle?.keysCount ?? 1) 把")
                Text("授权管理沿用官方云端接口，后续版本开放多用户共享。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var debugCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                SectionHeader("通信日志", subtitle: "最近 20 条")
                ForEach(recentLogLines.indices, id: \.self) { index in
                    Text(recentLogLines[index])
                        .font(Theme.Font.mono)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }
                if env.ble.frameLog.isEmpty {
                    Text("暂无数据")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
    }

    private var recentLogLines: [String] {
        Array(env.ble.frameLog.suffix(20))
    }

    private func masked(_ value: String?) -> String {
        guard let value, value.count > 8 else { return value ?? "--" }
        return String(value.prefix(4)) + String(repeating: "•", count: max(0, value.count - 8)) + String(value.suffix(4))
    }
}
