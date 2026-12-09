import SwiftUI
import TayoCore

struct ProfileView: View {
    @EnvironmentObject private var env: AppEnvironment
    @ObservedObject private var dashboardStyle = DashboardStyleStore.shared

    @State private var showVehiclePicker = false
    @State private var exportURL: URL?
    @State private var isRelogging = false

    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    userCard
                    vehicleCard
                    dataSection
                    toolsSection
                    aboutSection
                    reloginButton
                    signOutButton
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Color.clear)
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showVehiclePicker) {
                VehiclePickerView().environmentObject(env)
            }
        }
    }

    private var userCard: some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Circle()
                    .fill(Theme.Palette.accent.opacity(0.15))
                    .frame(width: 56, height: 56)
                    .overlay(
                        Image(systemName: "person.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Theme.Palette.accent)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(env.session.session?.userName ?? "已登录用户")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text(vehicle?.displayName ?? "未绑定车辆")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var vehicleCard: some View {
        Card {
            VStack(spacing: 10) {
                InfoRow("车架号", value: vehicle?.vin ?? "--")
                Divider().background(Theme.Palette.separator)
                InfoRow("服务到期", value: vehicle?.serviceValidUntil.map {
                    $0.formatted(date: .numeric, time: .omitted)
                } ?? "--")
                Divider().background(Theme.Palette.separator)
                InfoRow("PKE 码", value: vehicle?.pkeCode ?? "--")
            }
        }
    }

    private var dataSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("我的数据")
            NavigationLink {
                FuelLogView()
                    .environmentObject(env)
            } label: {
                row("加油记录", value: "\(env.fuel.records.count) 条", systemImage: "fuelpump.fill")
            }
            .buttonStyle(.plain)

            Button {
                showVehiclePicker = true
            } label: {
                row("切换车辆", value: vehicle?.displayName, systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(.plain)

            NavigationLink {
                WidgetGalleryView()
                    .environmentObject(env)
            } label: {
                row("小组件与手表", value: nil, systemImage: "rectangle.3.group.fill")
            }
            .buttonStyle(.plain)

            NavigationLink {
                BluetoothKeyView()
                    .environmentObject(env)
            } label: {
                row("蓝牙钥匙", value: env.proximity.settings.enabled ? "已开启" : "未开启", systemImage: "key.fill")
            }
            .buttonStyle(.plain)

            NavigationLink {
                CustomDashboardView()
                    .environmentObject(env)
            } label: {
                row("自定义仪表", value: dashboardStyle.theme.title, systemImage: "speedometer")
            }
            .buttonStyle(.plain)

            NavigationLink {
                SettingsView()
                    .environmentObject(env)
            } label: {
                row("设置", value: nil, systemImage: "gearshape.fill")
            }
            .buttonStyle(.plain)
        }
    }

    private var toolsSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("工具")
            Button {
                exportURL = makeLogFile()
            } label: {
                row("导出日志", value: nil, systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.plain)

            if let exportURL {
                ShareLink(item: exportURL) {
                    Text("分享日志文件")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.accent)
                }
            }
        }
    }

    private var aboutSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("关于")
            Card {
                VStack(alignment: .leading, spacing: 2) {
                    Text("仕途")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0")")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Text("第三方重制，与升仕官方无隶属关系。车辆控制与固件刷写存在风险，请自行评估。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .padding(.top, 6)
                }
            }
        }
    }

    /// 用上次保存的账号密码重新登录，刷新 token。
    private var reloginButton: some View {
        SecondaryButton(
            isRelogging ? "正在重新登录…" : "重新登录",
            systemImage: "arrow.triangle.2.circlepath"
        ) {
            relogin()
        }
        .disabled(isRelogging)
        .opacity(isRelogging ? 0.6 : 1)
    }

    private func relogin() {
        guard let credentials = env.session.credentials else {
            env.toast = "没有保存的账号密码，请先退出后手动登录一次"
            return
        }
        guard !isRelogging else { return }
        isRelogging = true
        Task {
            defer { isRelogging = false }
            do {
                _ = try await env.api.login(
                    account: credentials.account,
                    password: credentials.password
                )
                try await env.api.loadVehicles()
                env.syncBLECredentials()
                env.toast = "已用上次账号重新登录"
            } catch {
                env.toast = error.localizedDescription
            }
        }
    }

    private var signOutButton: some View {
        SecondaryButton("退出登录", systemImage: "rectangle.portrait.and.arrow.right") {
            env.signOut()
        }
    }

    private func row(_ title: String, value: String?, systemImage: String) -> some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: 28)
                Text(title)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Spacer()
                if let value {
                    Text(value)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private func makeLogFile() -> URL? {
        var lines: [String] = []
        lines.append("TayoRide diagnostic log")
        lines.append("date: \(Date())")
        lines.append("vehicle: \(vehicle?.displayName ?? "-") / \(vehicle?.pkeCode ?? "-")")
        lines.append("ble: \(env.ble.state.displayText) rssi=\(env.ble.rssi)")
        lines.append("proximity: enabled=\(env.proximity.settings.enabled) distance=\(env.proximity.settings.distance.rawValue) offset=\(env.proximity.settings.calibratedOffset)")
        lines.append("")
        lines.append("== BLE frames ==")
        lines.append(contentsOf: env.ble.frameLog.suffix(500))
        lines.append("")
        lines.append("== fuel records ==")
        lines.append(env.fuel.exportCSV())
        let text = lines.joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tayoride-log-\(Int(Date().timeIntervalSince1970)).txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            env.toast = "导出失败：\(error.localizedDescription)"
            return nil
        }
    }
}
