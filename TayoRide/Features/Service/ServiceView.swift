import SwiftUI
import TayoCore

struct ServiceView: View {
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    firmwareSection
                    maintenanceSection
                    supportSection
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("服务")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var firmwareSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("固件与升级", subtitle: "官方源，支持自定义")
            NavigationLink {
                FirmwareCenterView()
                    .environmentObject(env)
            } label: {
                tile("固件中心", "仪表 / ECU / PKE", "arrow.down.circle.fill")
            }
            .buttonStyle(.plain)

            NavigationLink {
                FirmwareHistoryView(mode: .dashboardOnly)
                    .environmentObject(env)
            } label: {
                tile("仪表历史固件", "当前车型全部可下载版本", "rectangle.on.rectangle.angled")
            }
            .buttonStyle(.plain)

            NavigationLink {
                FirmwareHistoryView(mode: .all)
                    .environmentObject(env)
            } label: {
                tile("全部历史固件", "ECU / PKE / 仪表", "shippingbox.fill")
            }
            .buttonStyle(.plain)
        }
    }

    private var maintenanceSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("用车服务")
            tile("故障码诊断", "读取 PKE 故障列表", "stethoscope")
            tile("保养提醒", "按里程提醒保养", "calendar.badge.clock")
            tile("服务网点", "附近授权门店", "mappin.and.ellipse")
        }
    }

    private var supportSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("帮助")
            tile("使用手册", "连接、刷写与常见问题", "book")
            tile("联系客服", "工作日 9:00 - 18:00", "phone")
        }
    }

    private func tile(_ title: String, _ subtitle: String, _ systemImage: String) -> some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 20))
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
}
