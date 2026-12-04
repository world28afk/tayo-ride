import SwiftUI
import TayoCore

/// 授权管理：查看、新增、取消授权。
struct AuthorizationListView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var items: [APIService.Authorization] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var showAdd = false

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
                        Button("新增授权") { showAdd = true }
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.accent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .listRowBackground(Color.clear)
                } else {
                    Section("我授权出去的") {
                        ForEach(items.filter(\.isOutgoing)) { item in
                            row(item)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        Task { await cancel(item) }
                                    } label: {
                                        Label("取消授权", systemImage: "trash")
                                    }
                                }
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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .refreshable { await load() }
            .task { await load() }
            .sheet(isPresented: $showAdd) {
                AddAuthorizationView { await load() }
                    .environmentObject(env)
            }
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
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func cancel(_ item: APIService.Authorization) async {
        do {
            try await env.api.cancelAuthorization(id: item.id)
            items.removeAll { $0.id == item.id }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// 新增授权。
struct AddAuthorizationView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    let onFinished: () async -> Void

    @State private var phone = ""
    @State private var start = Date()
    @State private var end = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("被授权人") {
                    TextField("手机号", text: $phone)
                        .keyboardType(.numberPad)
                }
                Section("授权时间") {
                    DatePicker("开始", selection: $start, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("结束", selection: $end, displayedComponents: [.date, .hourAndMinute])
                }
                Section {
                    SecureField("车主密码", text: $password)
                } footer: {
                    Text("需要输入车主账号的登录密码确认。")
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
            }
            .navigationTitle("新增授权")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("提交") { Task { await submit() } }
                        .disabled(isSubmitting || phone.isEmpty || password.isEmpty)
                }
            }
        }
    }

    private func submit() async {
        guard let vehicle = env.session.currentVehicle else { return }
        isSubmitting = true
        errorText = nil
        defer { isSubmitting = false }
        do {
            try await env.api.addAuthorization(
                carId: vehicle.id,
                phone: phone,
                start: start,
                end: end,
                password: password
            )
            await onFinished()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
