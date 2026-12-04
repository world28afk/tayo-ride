import SwiftUI
import TayoCore

/// 数字钥匙：展示已配对钥匙、钥匙数量与授权用户，而不是直接跳授权管理。
///
/// 原版 `ZTKeysManagerController` 的结构：
/// - 钥匙列表：`gxPKEFactoryEntryUKeyList[].keyID`
/// - 配置钥匙：`newKeysCount` + 配钥匙
/// - 清钥匙：`newClearKeyID` / `newClearKeyIsTrue` + 申请清除
struct DigitalKeyView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var authorizations: [APIService.Authorization] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var showAuthList = false
    @State private var showClearSheet = false
    @State private var clearReason = ""
    @State private var isSubmitting = false

    private var vehicle: Vehicle? { env.session.currentVehicle }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                summaryCard
                keyListCard
                authorizationCard
                actionCard
                if let errorText {
                    Card {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("数字钥匙")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .sheet(isPresented: $showAuthList) {
            AuthorizationListView().environmentObject(env)
        }
        .sheet(isPresented: $showClearSheet) {
            clearSheet
        }
    }

    private var summaryCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("钥匙概览")
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(vehicle?.keysCount ?? 0)")
                        .font(Theme.Font.hero)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text("把已配对钥匙")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(
                        (vehicle?.keysCount ?? 0) > 0 ? "钥匙已配对" : "未配对钥匙",
                        color: (vehicle?.keysCount ?? 0) > 0 ? Theme.Palette.success : Theme.Palette.warning
                    )
                    StatusPill(
                        authorizations.isEmpty ? "无授权用户" : "\(authorizations.count) 个授权用户",
                        color: authorizations.isEmpty ? Theme.Palette.textSecondary : Theme.Palette.accent
                    )
                }
            }
        }
    }

    private var keyListCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("已配对钥匙", subtitle: "来自车辆钥匙列表")
                let keys = vehicle?.keys ?? []
                if keys.isEmpty {
                    Text("云端没有返回钥匙列表。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                } else {
                    ForEach(keys) { key in
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: "key.fill")
                                .foregroundStyle(key.isActive ? Theme.Palette.accent : Theme.Palette.textSecondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(key.keyID)
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                HStack(spacing: 6) {
                                    if let memo = key.memo, !memo.isEmpty {
                                        Text(memo)
                                    }
                                    if let created = key.createdAt {
                                        Text(created.formatted(date: .abbreviated, time: .omitted))
                                    }
                                }
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            Text(key.isActive ? "有效" : "已失效")
                                .font(Theme.Font.caption)
                                .foregroundStyle(key.isActive ? Theme.Palette.success : Theme.Palette.textSecondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private var authorizationCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("授权用户", subtitle: "可以借车给他人的账号")
                if isLoading {
                    ProgressView()
                } else if authorizations.isEmpty {
                    Text("暂无授权用户。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                } else {
                    ForEach(authorizations) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name.isEmpty ? item.mobile : item.name)
                                    .font(Theme.Font.body)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Text(item.mobile)
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            if let end = item.endTime {
                                Text(end.formatted(date: .abbreviated, time: .omitted))
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                Button {
                    showAuthList = true
                } label: {
                    Label("管理授权", systemImage: "person.badge.key")
                        .font(Theme.Font.caption)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var actionCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("钥匙操作")
                Text("配钥匙需要车辆在附近并连接蓝牙；清除失效钥匙需要提交申请，由官方审核。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                SecondaryButton("申请清除失效钥匙", systemImage: "trash") {
                    clearReason = ""
                    showClearSheet = true
                }
            }
        }
    }

    private var clearSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text("填写申请原因，提交后由官方审核。审核通过后，未配对的失效钥匙会被清除。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                TextField("申请原因", text: $clearReason, axis: .vertical)
                    .lineLimit(3...6)
                    .padding(10)
                    .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                PrimaryButton("提交申请", systemImage: "paperplane.fill", isLoading: isSubmitting) {
                    Task { await submitClear() }
                }
                .disabled(clearReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
            }
            .padding(Theme.Spacing.md)
            .navigationTitle("清除失效钥匙")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showClearSheet = false }
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            authorizations = try await env.api.loadAuthorizations()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func submitClear() async {
        guard let vehicle else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await env.api.applyClearKey(
                pkeCode: vehicle.pkeCode,
                reason: clearReason.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            showClearSheet = false
            env.toast = "申请已提交"
        } catch {
            errorText = error.localizedDescription
        }
    }
}
