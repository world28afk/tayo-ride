import SwiftUI
import TayoCore

struct HomeView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()
    @State private var showFuelLog = false
    @State private var showConnection = false

    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    greeting
                    channelBanner
                    heroCard
                    quickStats
                    connectionCard
                    fuelCard
                    firmwareCard
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await model.load(api: env.api) }
            .task { await model.load(api: env.api) }
            .navigationDestination(isPresented: $showFuelLog) { FuelLogView() }
        }
    }

    // MARK: - 顶部

    private var greeting: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(salutation)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text(vehicle?.displayName ?? "我的摩托车")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textPrimary)
            }
            Spacer()
            Button {
                showConnection = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(env.ble.state.displayText)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.Palette.surface, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Spacing.xs)
        .sheet(isPresented: $showConnection) {
            BLEDeviceListView()
                .environmentObject(env)
                .presentationDetents([.medium, .large])
        }
    }

    private var statusColor: Color {
        switch env.ble.state {
        case .ready, .connected: return Theme.Palette.success
        case .scanning, .connecting: return Theme.Palette.warning
        case .bluetoothOff, .unauthorized: return Theme.Palette.danger
        case .idle: return Theme.Palette.textSecondary.opacity(0.4)
        }
    }

    /// Web 通道（sys=212）只有消息权限，车辆接口会返回 401，这里明确提示。
    @ViewBuilder
    private var channelBanner: some View {
        if env.session.session?.channel == "212" {
            Card {
                HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.Palette.warning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前为网页通道登录")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("网页通道只能读取消息，车辆与固件接口需要 App 通道权限。若车辆信息为空，请退出后重试。")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - 主卡片

    private var heroCard: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Theme.Palette.accent.opacity(0.92),
                            Theme.Palette.accent.opacity(0.62)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            HStack(alignment: .center, spacing: Theme.Spacing.lg) {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text("当前电量")
                        .font(Theme.Font.caption)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(batteryText)
                        .font(Theme.Font.hero)
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                    HStack(spacing: Theme.Spacing.xs) {
                        Image(systemName: "bolt.fill")
                        Text("续航 \(rangeText)")
                    }
                    .font(Theme.Font.caption)
                    .foregroundStyle(.white.opacity(0.9))

                    Spacer(minLength: Theme.Spacing.sm)

                    HStack(spacing: Theme.Spacing.sm) {
                        actionChip("上锁", systemImage: "lock.fill") {
                            Task { try? await env.ble.send(.lock) }
                        }
                        actionChip("解锁", systemImage: "lock.open.fill") {
                            Task { try? await env.ble.send(.unlock) }
                        }
                    }
                }

                Spacer()

                RingGauge(
                    progress: (model.snapshot.batteryPercent ?? 0) / 100,
                    lineWidth: 12,
                    label: batteryText,
                    caption: "SOC"
                )
                .frame(width: 120)
                .opacity(0.95)
            }
            .padding(Theme.Spacing.lg)
        }
        .frame(height: 210)
    }

    private var batteryText: String {
        guard let battery = model.snapshot.batteryPercent else { return "--" }
        return String(format: "%.0f%%", battery)
    }

    private var rangeText: String {
        guard let range = model.snapshot.rangeKm else { return "--" }
        return String(format: "%.0f km", range)
    }

    private func actionChip(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(Theme.Font.caption)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.white.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(env.ble.state != .ready)
        .opacity(env.ble.state == .ready ? 1 : 0.5)
    }

    // MARK: - 快捷指标

    private var quickStats: some View {
        Card {
            HStack {
                StatTile(
                    "总里程",
                    value: model.snapshot.odometerKm.map { String(format: "%.0f", $0) } ?? "--",
                    unit: "km",
                    systemImage: "gauge.with.dots.needle.bottom.50percent"
                )
                Divider().frame(height: 44)
                StatTile(
                    "平均油耗",
                    value: env.fuel.stats.averageConsumption.map { String(format: "%.2f", $0) } ?? "--",
                    unit: "L/100km",
                    systemImage: "fuelpump"
                )
                Divider().frame(height: 44)
                StatTile(
                    "加油记录",
                    value: "\(env.fuel.records.count)",
                    unit: "次",
                    systemImage: "list.bullet.rectangle"
                )
            }
        }
    }

    // MARK: - 连接状态

    private var connectionCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    SectionHeader("车辆连接", subtitle: env.ble.connectedName ?? "未连接")
                    Spacer()
                    if env.ble.state.isConnected {
                        Button("断开") { env.ble.disconnect() }
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    } else {
                        Button("连接") { showConnection = true }
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.accent)
                    }
                }

                if let error = env.ble.lastError {
                    Text(error)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                }

                if let telemetry = env.ble.telemetry {
                    Text("最近一帧：\(telemetry.rawFields.joined(separator: " / "))")
                        .font(Theme.Font.mono)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(2)
                } else {
                    Text("连接后可远程上锁、开启油箱盖与座垫，并查看实时车况。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
    }

    // MARK: - 油耗

    private var fuelCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("油耗", subtitle: "手动记录，自动计算", actionTitle: "记录") {
                    showFuelLog = true
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(env.fuel.stats.averageConsumption.map { String(format: "%.2f", $0) } ?? "--")
                        .font(Theme.Font.hero)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("L/100km")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                if !env.fuel.stats.hasEnoughData {
                    Text("再记录 \(max(0, 2 - env.fuel.records.count)) 次加油，即可计算平均油耗")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                } else {
                    Text("最近一段 \(env.fuel.stats.lastSegmentConsumption.map { String(format: "%.2f", $0) } ?? "--") L/100km · 累计 \(String(format: "%.0f", env.fuel.stats.totalDistanceKm)) km")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
    }

    // MARK: - 固件

    private var firmwareCard: some View {
        NavigationLink {
            FirmwareCenterView()
        } label: {
            Card {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(Theme.Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("固件中心")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("仪表 / ECU / PKE 升级与历史版本")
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
        .buttonStyle(.plain)
    }

    private var salutation: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "早上好"
        case 11..<14: return "中午好"
        case 14..<18: return "下午好"
        default: return "晚上好"
        }
    }
}
