import SwiftUI
import TayoCore

struct FuelLogView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var showAdd = false
    @State private var editing: FuelRecord?

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                FuelStatsCard(stats: env.fuel.stats, recordCount: env.fuel.records.count)
                recordsSection
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("油耗记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAdd) {
            AddFuelRecordView(existing: nil)
                .environmentObject(env)
        }
        .sheet(item: $editing) { record in
            AddFuelRecordView(existing: record)
                .environmentObject(env)
        }
    }

    private var recordsSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("全部记录", subtitle: "左滑删除")
            if env.fuel.records.isEmpty {
                Card {
                    EmptyStateView(
                        systemImage: "fuelpump",
                        title: "还没有加油记录",
                        message: "每次加油时记录小计里程与加油量，两次以上即可计算平均油耗。"
                    )
                }
            } else {
                ForEach(env.fuel.records.reversed()) { record in
                    Button {
                        editing = record
                    } label: {
                        recordRow(record)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            env.fuel.delete(id: record.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var consumptionMap: [UUID: Double] {
        let sorted = env.fuel.records.sorted { $0.date < $1.date }
        var map: [UUID: Double] = [:]
        guard sorted.count >= 2 else { return map }
        for index in 1..<sorted.count {
            if let value = FuelCalculator.consumption(for: sorted[index], previous: sorted[index - 1]) {
                map[sorted[index].id] = value
            }
        }
        return map
    }

    private func recordRow(_ record: FuelRecord) -> some View {
        Card(padding: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                VStack(spacing: 2) {
                    Text(record.date, format: .dateTime.month().day())
                        .font(Theme.Font.headline)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text(record.date, format: .dateTime.hour().minute())
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .frame(width: 56)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(record.fuelGrade ?? "95#")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.Palette.warning.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(Theme.Palette.warning)
                        Text("\(String(format: "%.2f", record.liters)) L")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                    }
                    Text("总里程 \(String(format: "%.0f", record.tripOdometerKm)) km")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    if let cost = record.totalCost {
                        Text("¥\(String(format: "%.0f", cost))")
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                    }
                    if let consumption = consumptionMap[record.id] {
                        Text(String(format: "%.2f L/100km", consumption))
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.success)
                    } else {
                        Text(record.isFullTank ? "加满" : "未加满")
                            .font(Theme.Font.caption)
                            .foregroundStyle(record.isFullTank ? Theme.Palette.success : Theme.Palette.textSecondary)
                    }
                }
            }
        }
    }
}

struct FuelStatsCard: View {
    let stats: FuelStats
    let recordCount: Int

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("平均油耗")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(stats.averageConsumption.map { String(format: "%.2f", $0) } ?? "--")
                                .font(Theme.Font.hero)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Text("L/100km")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                    Spacer()
                    if !stats.hasEnoughData {
                        StatusPill("需 \(max(0, 2 - recordCount)) 次记录", color: Theme.Palette.warning)
                    } else {
                        StatusPill("已计算", color: Theme.Palette.success)
                    }
                }

                Divider().background(Theme.Palette.separator)

                HStack {
                    StatTile("统计里程", value: String(format: "%.0f", stats.totalDistanceKm), unit: "km", systemImage: "road.lanes")
                    Divider().frame(height: 40)
                    StatTile("累计加油", value: String(format: "%.1f", stats.totalLiters), unit: "L", systemImage: "drop.fill")
                    Divider().frame(height: 40)
                    StatTile(
                        "每公里",
                        value: stats.costPerKm.map { String(format: "%.2f", $0) } ?? "--",
                        unit: "元",
                        systemImage: "yensign.circle"
                    )
                }

                HStack {
                    StatTile(
                        "累计油费",
                        value: stats.totalCost > 0 ? String(format: "%.0f", stats.totalCost) : "--",
                        unit: "元",
                        systemImage: "creditcard"
                    )
                    Divider().frame(height: 40)
                    StatTile("记录数", value: "\(recordCount)", unit: "条", systemImage: "list.bullet")
                }
            }
        }
    }
}
