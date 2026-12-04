import SwiftUI
import TayoCore

struct RideView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var tracks: [RideTrack] = []
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    summary
                    navigationCard
                    fuelCard
                    trackSection
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("骑行")
            .navigationBarTitleDisplayMode(.large)
            .task { await loadTracks() }
        }
    }

    private var summary: some View {
        Card {
            HStack {
                StatTile(
                    "本次骑行",
                    value: env.navigation.isActive
                        ? String(format: "%.1f", env.navigation.update.remainingDistance / 1000)
                        : "0.0",
                    unit: "km",
                    systemImage: "figure.outdoor.cycle"
                )
                Divider().frame(height: 44)
                StatTile(
                    "累计加油",
                    value: String(format: "%.0f", env.fuel.stats.totalLiters),
                    unit: "L",
                    systemImage: "drop.fill"
                )
                Divider().frame(height: 44)
                StatTile(
                    "平均油耗",
                    value: env.fuel.stats.averageConsumption.map { String(format: "%.2f", $0) } ?? "--",
                    unit: "L/100km",
                    systemImage: "fuelpump"
                )
            }
        }
    }

    private var navigationCard: some View {
        NavigationLink {
            NavigationScreen()
                .environmentObject(env)
        } label: {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.Palette.textPrimary, Theme.Palette.textPrimary.opacity(0.78)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("开始导航")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.Palette.background)
                        Text("息屏也能在仪表上看路线")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.background.opacity(0.7))
                    }
                    Spacer()
                    Image(systemName: "location.north.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(Theme.Palette.accent)
                }
                .padding(Theme.Spacing.lg)
            }
            .frame(height: 110)
        }
        .buttonStyle(.plain)
    }

    private var fuelCard: some View {
        NavigationLink {
            FuelLogView()
                .environmentObject(env)
        } label: {
            Card {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "fuelpump.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Theme.Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("加油记录")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text("\(env.fuel.records.count) 条记录 · 手动录入")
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

    private var trackSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("历史轨迹", subtitle: "来自云端")
            if isLoading {
                Card {
                    HStack {
                        ProgressView()
                        Text("正在加载轨迹…")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            } else if tracks.isEmpty {
                Card {
                    EmptyStateView(
                        systemImage: "map",
                        title: "暂无轨迹",
                        message: errorText ?? "骑行后车辆上报的轨迹会显示在这里。"
                    )
                }
            } else {
                ForEach(tracks) { track in
                    Card(padding: Theme.Spacing.sm) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.startTime, format: .dateTime.month().day().hour().minute())
                                    .font(Theme.Font.headline)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Text("\(String(format: "%.1f", track.distanceKm)) km")
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
            }
        }
    }

    private func loadTracks() async {
        guard let vehicle = env.session.currentVehicle else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            tracks = try await env.api.loadTracks(pkeCode: vehicle.pkeCode)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
