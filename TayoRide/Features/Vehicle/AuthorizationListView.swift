import SwiftUI
import TayoCore

/// 授权管理：查看已授权 / 被授权用户。
struct AuthorizationListView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var items: [APIService.Authorization] = []
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                if isLoading && items.isEmpty {
                    HStack {
                        ProgressView()
                        Text("正在加载授权列表…")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                } else if items.isEmpty {
                    VStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: "person.badge.key")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Text(errorText ?? "暂无授权用户")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .listRowBackground(Color.clear)
                } else {
                    Section("我授权出去的") {
                        ForEach(items.filter(\.isOutgoing)) { item in
                            row(item)
                        }
                    }
                    Section("被授权给我") {
                        ForEach(items.filter { !$0.isOutgoing }) { item in
                            row(item)
                        }
                    }
                }
            }
            .navigationTitle("授权管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func row(_ item: APIService.Authorization) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.name)
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Spacer()
                if let end = item.endTime {
                    Text(end.formatted(date: .abbreviated, time: .omitted))
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            if !item.mobile.isEmpty {
                Text(item.mobile)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await env.api.loadAuthorizations()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
