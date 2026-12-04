import SwiftUI
import TayoCore

/// 车辆设置。
///
/// 参数格式逆向自官方 `DYPkeSettingController` + Android 端的解析正则：
/// `(?:AT\+)?READ_PARAM=5,([0-2]),([0-9]{1,2}),([01]),([01]),([01])`
///
/// 150X 的 5 个参数：
/// 1. 钥匙检测方式（0 仅开机检测一次 / 1 持续检测，离开锁 ECU 不断电 / 2 持续检测，离开立即断电）
/// 2. 超时断电时间（1–30 分钟）
/// 3. ESS 紧急刹车报警（0/1）
/// 4. 着车双击坐垫键开坐垫（0/1）
/// 5. 氛围灯功能（0/1）
///
/// 写回：`AT+SET_PARAM=<个数>,<参数1>,...,<参数n>`。
struct VehicleSettingsView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var command = "AT+READ_PARAM"
    @State private var log: [String] = []
    @State private var values: [Int] = []
    @State private var isEditing = false
    @State private var draft: [Int] = []
    @State private var lastResponse = ""

    private let keyModes = [
        "仅开机检测一次钥匙",
        "持续检测，离开锁 ECU 不断电",
        "持续检测，离开立即断电"
    ]

    private var is150X: Bool {
        env.session.currentVehicle?.modelName.contains("150") ?? false
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                statusCard
                if is150X {
                    if values.count >= 5 {
                        semanticCard
                    } else {
                        readCard
                    }
                } else {
                    genericCard
                }
                consoleCard
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("车辆设置")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: env.ble.frameLog.count) { _, _ in parseLatest() }
        .sheet(isPresented: $isEditing) { editSheet }
    }

    // MARK: - 状态

    private var statusCard: some View {
        Card {
            HStack(spacing: Theme.Spacing.sm) {
                Circle()
                    .fill(env.ble.state.isReady ? Theme.Palette.success : Theme.Palette.warning)
                    .frame(width: 8, height: 8)
                Text(env.ble.state.isReady ? "车辆已就绪，可读写参数" : "请先连接车辆蓝牙")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer()
                Button {
                    read()
                } label: {
                    Label("读取", systemImage: "arrow.clockwise")
                        .font(Theme.Font.caption)
                }
                .disabled(!env.ble.state.isReady)
            }
        }
    }

    private var readCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("读取车辆参数", subtitle: "AT+READ_PARAM")
                Text("读取后可在这里直接修改 ESS、坐垫键、钥匙检测等设置。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                PrimaryButton("读取参数", systemImage: "square.and.arrow.down") {
                    read()
                }
                .disabled(!env.ble.state.isReady)
            }
        }
    }

    // MARK: - 150X 语义化设置

    private var semanticCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                SectionHeader("车辆功能", subtitle: "写回会立即生效")

                VStack(alignment: .leading, spacing: 4) {
                    Text("钥匙检测方式")
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Picker("钥匙检测方式", selection: binding(0)) {
                        ForEach(keyModes.indices, id: \.self) { index in
                            Text(keyModes[index]).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                }

                HStack {
                    Text("超时断电时间")
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Spacer()
                    Stepper(value: binding(1), in: 1...30) {
                        Text("\(values[1]) 分钟")
                            .font(Theme.Font.mono)
                            .foregroundStyle(Theme.Palette.accent)
                    }
                }

                toggleRow("ESS 紧急刹车报警", index: 2)
                toggleRow("着车双击坐垫键开坐垫", index: 3)
                toggleRow("氛围灯功能", index: 4)

                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("保存设置", systemImage: "checkmark.circle.fill") {
                        write(values)
                    }
                    SecondaryButton("重新读取", systemImage: "arrow.clockwise") {
                        read()
                    }
                }
            }
        }
    }

    private func toggleRow(_ title: String, index: Int) -> some View {
        Toggle(isOn: Binding(
            get: { index < values.count && values[index] == 1 },
            set: { values[index] = $0 ? 1 : 0 }
        )) {
            Text(title)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Palette.textPrimary)
        }
        .tint(Theme.Palette.accent)
    }

    private func binding(_ index: Int) -> Binding<Int> {
        Binding(
            get: { index < values.count ? values[index] : 0 },
            set: { if index < values.count { values[index] = $0 } }
        )
    }

    // MARK: - 通用（非 150X）

    private var genericCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("参数", subtitle: values.isEmpty ? "尚未读取" : "共 \(values.count) 项")
                if values.isEmpty {
                    PrimaryButton("读取参数", systemImage: "square.and.arrow.down") {
                        read()
                    }
                    .disabled(!env.ble.state.isReady)
                } else {
                    ForEach(values.indices, id: \.self) { index in
                        HStack {
                            Text("参数 \(index + 1)")
                                .font(Theme.Font.body)
                                .foregroundStyle(Theme.Palette.textSecondary)
                            Spacer()
                            Text("\(values[index])")
                                .font(Theme.Font.mono)
                                .foregroundStyle(Theme.Palette.accent)
                        }
                    }
                    PrimaryButton("修改并写回", systemImage: "square.and.arrow.up") {
                        draft = values
                        isEditing = true
                    }
                }
            }
        }
    }

    // MARK: - 指令台

    private var consoleCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("原始指令台", subtitle: "排查用")
                TextField("AT+READ_PARAM", text: $command)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                HStack(spacing: Theme.Spacing.sm) {
                    PrimaryButton("发送", systemImage: "paperplane.fill") { send(command) }
                        .disabled(!env.ble.state.isReady)
                    SecondaryButton("清空日志", systemImage: "trash") { log.removeAll() }
                }
                if let last = log.last {
                    Text(last)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var editSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    ForEach(draft.indices, id: \.self) { index in
                        HStack {
                            Text("参数 \(index + 1)")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                            TextField("值", text: Binding(
                                get: { "\(draft[index])" },
                                set: { draft[index] = Int($0) ?? draft[index] }
                            ))
                            .font(.system(.body, design: .monospaced))
                            .keyboardType(.numberPad)
                            .padding(8)
                            .background(Theme.Palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                        }
                    }
                }
                .padding(Theme.Spacing.md)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("修改参数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { isEditing = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("写回") {
                        write(draft)
                        isEditing = false
                    }
                }
            }
        }
    }

    // MARK: - 收发

    private func read() {
        send("AT+READ_PARAM")
    }

    private func write(_ params: [Int]) {
        guard !params.isEmpty else { return }
        let payload = ([String(params.count)] + params.map(String.init)).joined(separator: ",")
        send("AT+SET_PARAM=\(payload)")
        env.toast = "设置已发送"
    }

    private func send(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        do {
            try env.ble.sendAT(value)
            log.append("TX \(value)")
        } catch {
            log.append("失败 \(error.localizedDescription)")
        }
    }

    /// 从最近一条 RX 里解析 `READ_PARAM=5,0,30,1,0,1`。
    private func parseLatest() {
        guard let line = env.ble.frameLog.last(where: { $0.contains("READ_PARAM=") }) else { return }
        lastResponse = line
        guard let range = line.range(of: "READ_PARAM=") else { return }
        let body = line[range.upperBound...]
        let tokens = body
            .split(whereSeparator: { $0 == "," || $0 == "#" || $0 == "\r" || $0 == "\n" || $0 == " " })
            .map(String.init)
        guard let first = tokens.first, let count = Int(first), (1...12).contains(count) else { return }
        let rest = Array(tokens.dropFirst().prefix(count)).compactMap(Int.init)
        if rest.count == count {
            values = rest
        }
    }
}
