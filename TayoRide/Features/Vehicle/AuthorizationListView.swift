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
    @State private var pendingCancel: APIService.Authorization?

    private var outgoing: [APIService.Authorization] { items.filter(\.isOutgoing) }
    private var incoming: [APIService.Authorization] { items.filter { !$0.isOutgoing } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    hero
                    if let errorText, !items.isEmpty {
                        errorBanner(errorText)
                    }
                    content
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.top, Theme.Spacing.xs)
                .padding(.bottom, Theme.Spacing.xxl)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("授权管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("新增授权")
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
            .confirmationDialog(
                "取消对该用户的授权？",
                isPresented: Binding(
                    get: { pendingCancel != nil },
                    set: { if !$0 { pendingCancel = nil } }
                ),
                presenting: pendingCancel
            ) { item in
                Button("取消授权", role: .destructive) {
                    Task { await cancel(item) }
                }
                Button("保留", role: .cancel) {}
            } message: { item in
                Text("\(item.name) 将不能再通过 App 控制这辆车。")
            }
            .animation(.easeInOut(duration: 0.2), value: items)
        }
    }

    // MARK: - 顶部概览

    private var hero: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                ZStack {
                    Circle()
                        .fill(Theme.Palette.accent.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: "person.badge.key.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.Palette.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(env.session.currentVehicle?.displayName ?? "当前车辆")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(1)
                    Text("共 \(items.count) 位用户可控制这辆车")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }

                Spacer(minLength: 8)

                Button {
                    showAdd = true
                } label: {
                    Label("新增", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.Palette.onAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Theme.Palette.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if !items.isEmpty {
                HStack(spacing: Theme.Spacing.sm) {
                    avatarStack
                    Spacer(minLength: 8)
                    statChip("我授权", outgoing.count)
                    statChip("授权给我", incoming.count)
                }
            }
        }
        .padding(Theme.Spacing.md)
        .background(
            LinearGradient(
                colors: [Theme.Palette.accent.opacity(0.10), Theme.Palette.surface],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
        )
    }

    private var avatarStack: some View {
        HStack(spacing: -10) {
            ForEach(Array(items.prefix(5))) { item in
                avatar(item, size: 30)
                    .overlay(Circle().stroke(Theme.Palette.surface, lineWidth: 2))
            }
            if items.count > 5 {
                Text("+\(items.count - 5)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(Theme.Palette.surfaceSecondary, in: Circle())
                    .overlay(Circle().stroke(Theme.Palette.surface, lineWidth: 2))
            }
        }
    }

    private func statChip(_ title: String, _ count: Int) -> some View {
        VStack(spacing: 1) {
            Text("\(count)")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(width: 52, height: 44)
        .background(Theme.Palette.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.Palette.warning)
            Text(message)
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.Palette.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
    }

    // MARK: - 列表

    @ViewBuilder
    private var content: some View {
        if isLoading && items.isEmpty {
            loadingCard
        } else if items.isEmpty {
            emptyCard
        } else {
            if !outgoing.isEmpty {
                section("我授权出去的", items: outgoing, cancellable: true)
            }
            if !incoming.isEmpty {
                section("被授权给我", items: incoming, cancellable: false)
            }
        }
    }

    private var loadingCard: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ProgressView()
            Text("正在同步授权列表…")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.lg)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }

    private var emptyCard: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ZStack {
                Circle()
                    .fill(Theme.Palette.accent.opacity(0.08))
                    .frame(width: 96, height: 96)
                Circle()
                    .strokeBorder(Theme.Palette.accent.opacity(0.16), lineWidth: 1)
                    .frame(width: 124, height: 124)
                Image(systemName: "person.badge.key")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.Palette.accent)
            }
            .padding(.bottom, Theme.Spacing.xxs)

            Text(errorText == nil ? "还没有授权用户" : "授权列表加载失败")
                .font(Theme.Font.headline)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(errorText ?? "把用车权限分享给家人或朋友，他们就能用自己的 App 解锁、上锁和查看车况。")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Theme.Spacing.md)

            Button {
                showAdd = true
            } label: {
                Label("新增授权", systemImage: "person.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.Palette.onAccent)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.Palette.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, Theme.Spacing.xxs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.xl)
        .padding(.horizontal, Theme.Spacing.md)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
        )
    }

    private func section(_ title: String, items: [APIService.Authorization], cancellable: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Text(title)
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text("\(items.count)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.Palette.surfaceSecondary, in: Capsule())
                Spacer()
            }
            .padding(.top, Theme.Spacing.xxs)

            VStack(spacing: Theme.Spacing.xs) {
                ForEach(items) { item in
                    card(item, cancellable: cancellable)
                }
            }
        }
    }

    private func card(_ item: APIService.Authorization, cancellable: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .center, spacing: Theme.Spacing.sm) {
                avatar(item, size: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(1)
                    if !item.mobile.isEmpty {
                        Text(masked(item.mobile))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }

                Spacer(minLength: 8)

                statusPill(item)
            }

            validity(item)

            if cancellable {
                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        pendingCancel = item
                    } label: {
                        Text("取消授权")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.Palette.danger)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.Palette.danger.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(Theme.Spacing.md)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
        )
    }

    private func avatar(_ item: APIService.Authorization, size: CGFloat) -> some View {
        let tint = item.isOutgoing ? Theme.Palette.accent : Theme.Palette.success
        return ZStack {
            Circle()
                .fill(tint.opacity(0.12))
            Text(initials(item.name))
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(tint)
                .minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
    }

    private func statusPill(_ item: APIService.Authorization) -> some View {
        let state = status(item)
        return Text(state.text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(state.tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(state.tint.opacity(0.12), in: Capsule())
    }

    private func validity(_ item: APIService.Authorization) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text(rangeText(item))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer(minLength: 8)
                Text(remainingText(item))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(status(item).tint)
            }

            if let progress = progress(item) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Theme.Palette.surfaceSecondary)
                        Capsule()
                            .fill(status(item).tint.opacity(0.75))
                            .frame(width: max(4, proxy.size.width * progress))
                    }
                }
                .frame(height: 4)
            }
        }
    }

    // MARK: - 展示辅助

    private struct Status {
        let text: String
        let tint: Color
    }

    private func status(_ item: APIService.Authorization) -> Status {
        guard let end = item.endTime else {
            return Status(text: "长期有效", tint: Theme.Palette.success)
        }
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: Date()),
            to: Calendar.current.startOfDay(for: end)
        ).day ?? 0
        if days < 0 {
            return Status(text: "已过期", tint: Theme.Palette.textSecondary)
        }
        if days <= 30 {
            return Status(text: "即将到期", tint: Theme.Palette.warning)
        }
        return Status(text: "生效中", tint: Theme.Palette.success)
    }

    private func remainingText(_ item: APIService.Authorization) -> String {
        guard let end = item.endTime else { return "不限期" }
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: Date()),
            to: Calendar.current.startOfDay(for: end)
        ).day ?? 0
        if days < 0 { return "已过 \(abs(days)) 天" }
        if days == 0 { return "今天到期" }
        return "还剩 \(days) 天"
    }

    private func rangeText(_ item: APIService.Authorization) -> String {
        let start = item.startTime.map(Self.dayFormatter.string(from:)) ?? "—"
        let end = item.endTime.map(Self.dayFormatter.string(from:)) ?? "长期"
        return "\(start) → \(end)"
    }

    private func progress(_ item: APIService.Authorization) -> Double? {
        guard let start = item.startTime, let end = item.endTime, end > start else { return nil }
        let total = end.timeIntervalSince(start)
        let elapsed = Date().timeIntervalSince(start)
        return min(max(elapsed / total, 0), 1)
    }

    private func initials(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "用" }
        if trimmed.unicodeScalars.contains(where: { $0.value > 0x2E80 }) {
            return String(trimmed.suffix(2))
        }
        let letters = trimmed.split(separator: " ").prefix(2).compactMap { $0.first }
        let text = String(letters).uppercased()
        return text.isEmpty ? String(trimmed.prefix(2)).uppercased() : text
    }

    private func masked(_ mobile: String) -> String {
        let digits = mobile.filter(\.isNumber)
        guard digits.count >= 7 else { return mobile }
        return "\(digits.prefix(3)) **** \(digits.suffix(4))"
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter
    }()

    // MARK: - 数据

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
            env.toast = "已取消对 \(item.name) 的授权"
        } catch {
            env.toast = error.localizedDescription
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
