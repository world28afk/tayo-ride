import SwiftUI
import UIKit
import TayoCore

/// 蓝牙钥匙（无感控车）。对齐 `com.tayo.msbox` 的「蓝牙钥匙」页：
/// 总开关 → 后台权限 → 触发距离（近/中/远 + 校准）→ 无感解锁 / 无感锁车。
struct BluetoothKeyView: View {
    @EnvironmentObject private var env: AppEnvironment

    private var key: ProximityKeyManager { env.proximity }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                masterCard
                statusCard
                permissionSection
                distanceSection
                automationSection
                footnote
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("蓝牙钥匙")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var masterCard: some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "key.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: 40, height: 40)
                    .background(Theme.Palette.accent.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("蓝牙钥匙总开关")
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("开启后按距离自动解锁 / 锁车")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { key.settings.enabled },
                    set: { key.setEnabled($0) }
                ))
                .labelsHidden()
                .tint(Theme.Palette.accent)
            }
        }
    }

    private var statusCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.sm) {
                    Circle()
                        .fill(env.ble.state.isReady ? Theme.Palette.success : Theme.Palette.warning)
                        .frame(width: 8, height: 8)
                    Text(env.ble.state.isReady ? "已连接车辆" : "未连接车辆")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Spacer()
                    Text(key.currentDistanceText)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                if let event = key.lastEvent {
                    Text(event)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.accent)
                }
            }
        }
    }

    private var permissionSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("后台权限", subtitle: "无感钥匙需要 App 在后台保持运行")
            Card {
                VStack(spacing: 0) {
                    Button {
                        key.requestAlwaysLocation()
                    } label: {
                        HStack {
                            Text("始终定位")
                                .font(Theme.Font.body)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Spacer()
                            Text(key.settings.backgroundLocation ? "已开启" : "去开启")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.accent)
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)

                    Divider().background(Theme.Palette.separator)

                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack {
                            Text("后台 App 刷新")
                                .font(Theme.Font.body)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Spacer()
                            Text("系统设置")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.accent)
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var distanceSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("触发距离", subtitle: "手机离车多远开始自动解锁")
            Card {
                VStack(spacing: Theme.Spacing.md) {
                    HStack(spacing: Theme.Spacing.xs) {
                        ForEach(ProximityKeyManager.Distance.allCases) { item in
                            Button {
                                key.settings.distance = item
                            } label: {
                                Text(item.title)
                                    .font(Theme.Font.body)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        key.settings.distance == item
                                            ? Theme.Palette.accent
                                            : Theme.Palette.surfaceSecondary,
                                        in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                                    )
                                    .foregroundStyle(
                                        key.settings.distance == item
                                            ? Theme.Palette.onAccent
                                            : Theme.Palette.textPrimary
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        key.calibrate()
                    } label: {
                        Label("按当前位置校准距离", systemImage: "scope")
                            .font(Theme.Font.caption)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!env.ble.state.isReady)
                    .opacity(env.ble.state.isReady ? 1 : 0.5)

                    if key.settings.calibratedOffset != 0 {
                        Text("校准偏移 \(key.settings.calibratedOffset) dBm")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            }
        }
    }

    private var automationSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("无感控车")
            Card {
                VStack(spacing: 0) {
                    ToggleRow(
                        title: "蓝牙无感解锁",
                        subtitle: "接近车辆时自动解锁",
                        isOn: Binding(
                            get: { key.settings.autoUnlock },
                            set: { key.settings.autoUnlock = $0 }
                        )
                    )
                    Divider().background(Theme.Palette.separator)
                    ToggleRow(
                        title: "蓝牙无感锁车",
                        subtitle: "停车熄火后，离开车辆时自动锁车",
                        isOn: Binding(
                            get: { key.settings.autoLock },
                            set: { key.settings.autoLock = $0 }
                        )
                    )
                }
            }
        }
    }

    private var footnote: some View {
        Text("无感钥匙依赖蓝牙 RSSI，金属、人体遮挡和手机壳都会影响距离判断；建议首次使用时在车旁校准一次。")
            .font(Theme.Font.caption)
            .foregroundStyle(Theme.Palette.textSecondary)
    }
}

private struct ToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text(subtitle)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .tint(Theme.Palette.accent)
        .padding(.vertical, 10)
    }
}
