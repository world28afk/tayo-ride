import SwiftUI
import TayoCore

/// 车辆设置（PKE）。
///
/// 页面结构照搬一方骑行 / 官方原型的「车辆设置」页：
/// 顶部返回 + 标题 + `PKE 设置` 副标题，
/// 钥匙检测方式三选一，下面是超时断电 / ESS / 坐垫键 / 手刹报警四行，
/// 底部「确认保存」，未连蓝牙时整页只读并提示「连接车辆蓝牙后可修改」。
struct VehicleSettingsView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var saved = PKESettings.empty
    @State private var draft = PKESettings.empty
    @State private var timeoutText = ""
    @State private var didRequestRead = false

    private var isReady: Bool { env.ble.state.isReady }

    private var effectiveDraft: PKESettings {
        var value = draft
        value.timeoutMinutes = Int(timeoutText)
        return value
    }

    private var hasChanges: Bool { effectiveDraft != saved }

    private var timeoutValid: Bool {
        guard let minutes = Int(timeoutText) else { return false }
        return (1...30).contains(minutes)
    }

    private var canSave: Bool {
        isReady && hasChanges && timeoutValid && effectiveDraft.isComplete
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    vehicleRow
                    fields
                }
                .padding(Theme.Spacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            footer
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: load)
        .onChange(of: isReady) { _, ready in
            if ready { requestReadIfNeeded() }
        }
        .onChange(of: env.ble.frameLog.count) { _, _ in
            if let parsed = latestSettings() {
                apply(parsed)
            }
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回")

            VStack(alignment: .leading, spacing: 2) {
                Text("车辆设置")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text("PKE 设置")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }

            Spacer(minLength: 8)

            Text("PKE")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.Palette.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.Palette.surfaceSecondary, in: Capsule())
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.top, Theme.Spacing.sm)
        .padding(.bottom, 14)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.Palette.separator)
                .frame(height: 0.5)
        }
    }

    // MARK: - 车辆 / 连接状态

    private var vehicleRow: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text(env.session.currentVehicle?.displayName ?? "当前车辆")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.Palette.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(isReady ? "蓝牙已连接" : "蓝牙未连接")
                .font(Theme.Font.caption)
                .foregroundStyle(isReady ? Theme.Palette.success : Theme.Palette.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 10)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
        )
    }

    // MARK: - 表单

    private var fields: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("钥匙检测方式")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.top, Theme.Spacing.xxs)

            VStack(spacing: Theme.Spacing.xs) {
                ForEach(PKESettings.KeyMode.displayOrder, id: \.rawValue) { mode in
                    keyModeRow(mode)
                }
            }

            rowsCard
        }
        .opacity(isReady ? 1 : 0.6)
        .allowsHitTesting(isReady)
    }

    private func keyModeRow(_ mode: PKESettings.KeyMode) -> some View {
        let selected = draft.keyMode == mode
        return Button {
            draft.keyMode = mode
        } label: {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(selected ? Theme.Palette.accent : Theme.Palette.textSecondary)
                    .padding(.top, 1)
                Text(mode.title)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.Spacing.sm)
            .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var rowsCard: some View {
        VStack(spacing: 0) {
            timeoutRow
            rowDivider
            boolRow("ESS紧急刹车报警", selection: $draft.ess)
            rowDivider
            boolRow("着车双击坐垫键开坐垫", selection: $draft.seatDoublePress)
            rowDivider
            boolRow("手刹报警", selection: $draft.handbrake)
        }
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .strokeBorder(Theme.Palette.separator.opacity(0.6), lineWidth: 0.5)
        )
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Theme.Palette.separator)
            .frame(height: 0.5)
            .padding(.leading, Theme.Spacing.sm)
    }

    private var timeoutRow: some View {
        HStack(spacing: 10) {
            Text("超时断电时间")
                .font(.system(size: 13))
                .foregroundStyle(Theme.Palette.textPrimary)
            Spacer(minLength: 8)
            TextField("未设置", text: $timeoutText)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.Palette.textPrimary)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .frame(width: 56)
            Text("分钟")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 9)
    }

    private func boolRow(_ title: String, selection: Binding<Bool?>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.Palette.textPrimary)
            Spacer(minLength: 8)
            BoolPicker(selection: selection)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 9)
    }

    // MARK: - 底部

    private var footer: some View {
        VStack(spacing: Theme.Spacing.xs) {
            if !isReady {
                Text("连接车辆蓝牙后可修改")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("确认保存", action: save)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(canSave ? Theme.Palette.accent : Theme.Palette.accent.opacity(0.4))
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                .disabled(!canSave)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.top, Theme.Spacing.sm)
        .padding(.bottom, 24)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.Palette.separator)
                .frame(height: 0.5)
        }
    }

    // MARK: - 数据

    private var storageKey: String {
        "pke.settings.\(env.session.currentVehicle?.pkeCode ?? "default")"
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let value = try? JSONDecoder().decode(PKESettings.self, from: data) {
            saved = value
            draft = value
            timeoutText = value.timeoutMinutes.map(String.init) ?? ""
        }
        requestReadIfNeeded()
    }

    private func requestReadIfNeeded() {
        guard isReady, !didRequestRead else { return }
        didRequestRead = true
        try? env.ble.sendAT("AT+READ_PARAM")
    }

    private func latestSettings() -> PKESettings? {
        for line in env.ble.frameLog.reversed() where line.contains("READ_PARAM=") {
            if let parsed = PKESettings.parse(line) { return parsed }
            break
        }
        return nil
    }

    private func apply(_ parsed: PKESettings) {
        // 没改过就用车上读到的值覆盖；改过则只更新“已保存”基准。
        if !hasChanges {
            saved = parsed
            draft = parsed
            timeoutText = parsed.timeoutMinutes.map(String.init) ?? ""
        } else {
            saved = parsed
        }
    }

    private func save() {
        guard var value = effectiveDraft.atPayload else { return }
        value = "AT+SET_PARAM=\(value)"
        do {
            try env.ble.sendAT(value)
            saved = effectiveDraft
            if let data = try? JSONEncoder().encode(saved) {
                UserDefaults.standard.set(data, forKey: storageKey)
            }
            env.toast = "设置已保存"
            dismiss()
        } catch {
            env.toast = error.localizedDescription
        }
    }
}

/// 「未设置 / 开启 / 关闭」三态选择，对应原页面的 select。
private struct BoolPicker: View {
    @Binding var selection: Bool?

    private var label: String {
        switch selection {
        case .some(true): return "开启"
        case .some(false): return "关闭"
        case .none: return "未设置"
        }
    }

    var body: some View {
        Menu {
            Button("未设置") { selection = nil }
            Button("开启") { selection = true }
            Button("关闭") { selection = false }
        } label: {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(
                        selection == nil ? Theme.Palette.textSecondary : Theme.Palette.textPrimary
                    )
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .padding(.horizontal, Theme.Spacing.xs)
            .frame(minHeight: 34)
            .background(Theme.Palette.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.Palette.separator, lineWidth: 0.5)
            )
        }
    }
}
