import SwiftUI
import TayoCore

struct ProfileView: View {
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    userCard
                    dataSection
                    aboutSection
                    signOutButton
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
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
                    Text(env.session.currentVehicle?.displayName ?? "未绑定车辆")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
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

            NavigationLink {
                SettingsView()
                    .environmentObject(env)
            } label: {
                row("设置", value: nil, systemImage: "gearshape.fill")
            }
            .buttonStyle(.plain)
        }
    }

    private var aboutSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("关于")
            Card {
                VStack(alignment: .leading, spacing: 2) {
                    Text("升仕智行（重制版）")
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
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }
}
