import SwiftUI
import TayoCore
import UniformTypeIdentifiers

struct FirmwareCenterView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = FirmwareViewModel()
    @State private var showImporter = false
    @State private var importedURL: URL?

    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                if let errorText = model.errorText {
                    Card {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }

                firmwareSection
                historyEntries
                customFirmware
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("固件中心")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result {
                importedURL = urls.first
            }
        }
        .sheet(item: Binding(
            get: { importedURL.map(ImportedFile.init) },
            set: { importedURL = $0?.url }
        )) { file in
            LocalFirmwareFlashView(fileURL: file.url)
                .environmentObject(env)
        }
    }

    private var firmwareSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("当前车型", subtitle: vehicle?.modelName ?? "未选择车辆")
            if model.isLoading && model.groups.isEmpty {
                Card {
                    HStack {
                        ProgressView()
                        Text("正在获取固件信息…")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            } else if model.groups.isEmpty {
                Card {
                    EmptyStateView(
                        systemImage: "arrow.down.circle",
                        title: "暂无可用固件",
                        message: model.errorText ?? "该车型暂未发布固件。"
                    )
                }
            } else {
                ForEach(model.groups) { group in
                    Card {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            HStack {
                                Text(group.displayName)
                                    .font(Theme.Font.headline)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Spacer()
                                if let current = group.currentVersion, !current.isEmpty {
                                    Text("当前 \(current)")
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(Theme.Palette.textSecondary)
                                }
                            }
                            ForEach(group.versions) { item in
                                NavigationLink {
                                    FirmwareDetailView(item: item).environmentObject(env)
                                } label: {
                                    versionRow(item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func versionRow(_ item: FirmwareItem) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "arrow.down.circle")
                .foregroundStyle(Theme.Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.versionName)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(1)
                if let notes = item.releaseNotes, !notes.isEmpty {
                    Text(notes)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let crc = item.crc32, !crc.isEmpty {
                Text(crc.prefix(8))
                    .font(Theme.Font.mono)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var historyEntries: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("历史版本", subtitle: "全部可下载固件")
            NavigationLink {
                InstrumentFirmwareView().environmentObject(env)
            } label: {
                entryRow(title: "仪表固件", subtitle: "当前车型 LCM 固件，可直接查询", systemImage: "rectangle.on.rectangle.angled")
            }
            .buttonStyle(.plain)

            NavigationLink {
                FirmwareHistoryView(mode: .dashboardOnly).environmentObject(env)
            } label: {
                entryRow(title: "仪表历史固件", subtitle: "当前车型 LCM / 仪表固件", systemImage: "rectangle.on.rectangle.angled")
            }
            .buttonStyle(.plain)

            NavigationLink {
                FirmwareHistoryView(mode: .all).environmentObject(env)
            } label: {
                entryRow(title: "全部历史固件", subtitle: "PKE / TCS / 仪表等", systemImage: "shippingbox")
            }
            .buttonStyle(.plain)
        }
    }

    private func entryRow(title: String, subtitle: String, systemImage: String) -> some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.Palette.textPrimary)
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

    private var customFirmware: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("自定义固件", subtitle: "从「文件」导入固件包")
            Card {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text("支持导入官方固件包或自行编译的固件。刷写前会校验大小与 CRC32。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    SecondaryButton("选择固件文件", systemImage: "doc.badge.plus") {
                        showImporter = true
                    }
                }
            }
        }
    }

    private func load() async {
        guard let vehicle else { return }
        await model.load(api: env.api, pkeCode: vehicle.pkeCode)
    }
}

struct ImportedFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
