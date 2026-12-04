import SwiftUI
import TayoCore

struct FirmwareHistoryView: View {
    enum Mode {
        case dashboardOnly
        case all

        var title: String {
            switch self {
            case .dashboardOnly: return "仪表历史固件"
            case .all: return "全部历史固件"
            }
        }
    }

    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = FirmwareViewModel()
    let mode: Mode

    private var vehicle: Vehicle? { env.session.currentVehicle }

    private var items: [FirmwareItem] {
        switch mode {
        case .dashboardOnly:
            return FirmwareCatalog.dashboardHistory(model.history, modelCode: vehicle?.modelCode)
        case .all:
            return FirmwareCatalog.allHistory(model.history, modelCode: vehicle?.modelCode)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                header
                if model.isLoading && model.history.isEmpty {
                    ProgressView().padding(.top, 40)
                } else if items.isEmpty {
                    Card {
                        EmptyStateView(
                            systemImage: "tray",
                            title: "没有可下载的固件",
                            message: model.errorText ?? "该车型暂未发布历史固件。"
                        )
                    }
                } else {
                    content
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle(mode.title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private var header: some View {
        HStack {
            Text("\(vehicle?.modelName ?? "当前车型") · 共 \(items.count) 个版本")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            Spacer()
        }
        .padding(.top, Theme.Spacing.xs)
    }

    @ViewBuilder
    private var content: some View {
        if mode == .all {
            ForEach(FirmwareCatalog.grouped(items)) { group in
                VStack(spacing: Theme.Spacing.sm) {
                    SectionHeader("\(group.type.displayName)固件", subtitle: "\(group.items.count) 个版本")
                    ForEach(group.items) { item in
                        row(item)
                    }
                }
            }
        } else {
            ForEach(items) { item in
                row(item)
            }
        }
    }

    private func row(_ item: FirmwareItem) -> some View {
        NavigationLink {
            FirmwareDetailView(item: item)
                .environmentObject(env)
        } label: {
            Card {
                HStack(spacing: Theme.Spacing.md) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.versionName)
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text(subtitle(for: item))
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.Palette.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func subtitle(for item: FirmwareItem) -> String {
        var parts: [String] = []
        if let date = item.createdAt {
            parts.append(date.formatted(date: .abbreviated, time: .omitted))
        }
        if let size = item.fileSize, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        if let crc = item.crc32, !crc.isEmpty {
            parts.append("CRC \(crc.prefix(8))")
        }
        return parts.isEmpty ? item.name : parts.joined(separator: " · ")
    }

    private func load() async {
        guard let vehicle else { return }
        await model.load(api: env.api, pkeCode: vehicle.pkeCode, itemCode: vehicle.modelCode, modelCode: vehicle.modelCode)
    }
}
