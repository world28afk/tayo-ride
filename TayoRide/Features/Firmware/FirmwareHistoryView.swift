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

    private var groups: [FirmwareGroup] { model.history(for: mode) }

    private var totalCount: Int {
        groups.reduce(0) { $0 + $1.versions.count }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                header
                if model.isLoading && groups.isEmpty {
                    ProgressView().padding(.top, 40)
                } else if groups.isEmpty {
                    Card {
                        EmptyStateView(
                            systemImage: mode == .dashboardOnly ? "rectangle.on.rectangle.angled" : "tray",
                            title: mode == .dashboardOnly ? "当前车型未发布仪表固件" : "没有可下载的固件",
                            message: mode == .dashboardOnly
                                ? "云端 `LCM固件` 分组为空；可到「仪表固件」扫描仪表二维码，按机型查询其他仪表。"
                                : (model.errorText ?? "该车型暂未发布历史固件。")
                        )
                    }
                } else {
                    ForEach(groups) { group in
                        VStack(spacing: Theme.Spacing.sm) {
                            SectionHeader(group.displayName, subtitle: "\(group.versions.count) 个版本")
                            ForEach(group.versions) { item in
                                row(item)
                            }
                        }
                    }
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
            Text("\(vehicle?.modelName ?? "当前车型") · 共 \(totalCount) 个版本")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            Spacer()
        }
        .padding(.top, Theme.Spacing.xs)
    }

    private func row(_ item: FirmwareItem) -> some View {
        NavigationLink {
            FirmwareDetailView(item: item).environmentObject(env)
        } label: {
            Card {
                HStack(spacing: Theme.Spacing.md) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.versionName)
                            .font(Theme.Font.headline)
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .lineLimit(1)
                        if item.downloadURL == nil {
                            Text("初始版本")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.Palette.accent.opacity(0.12), in: Capsule())
                                .foregroundStyle(Theme.Palette.accent)
                        }
                        Text(subtitle(for: item))
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: item.downloadURL == nil ? "info.circle" : "arrow.down.circle")
                        .font(.system(size: 20))
                        .foregroundStyle(item.downloadURL == nil ? Theme.Palette.textSecondary : Theme.Palette.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func subtitle(for item: FirmwareItem) -> String {
        var parts: [String] = []
        if let size = item.fileSize, size > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        if let crc = item.crc32, !crc.isEmpty {
            parts.append("CRC \(crc.prefix(8))")
        }
        if let notes = item.releaseNotes, !notes.isEmpty {
            parts.append(notes)
        }
        return parts.isEmpty ? item.typeName : parts.joined(separator: " · ")
    }

    private func load() async {
        guard let vehicle else { return }
        await model.load(api: env.api, pkeCode: vehicle.pkeCode)
    }
}
