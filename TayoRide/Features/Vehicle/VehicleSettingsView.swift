import SwiftUI
import TayoCore

/// 车辆设置。
///
/// 官方 `DYPkeSettingController` 通过 BLE 直写原始 AT 指令：
/// - `AT+READ_PARAM`：返回 `参数个数,参数1,...,参数7`
/// - `AT+SET_PARAM=<个数>,<参数1>,...,<参数n>`
/// - `AT+SET_RGB=r,g,b,mode`：氛围灯
/// - `AT+RESET`：复位
///
/// 参数顺序来自官方设置页的 7 个槽位（ESS / 语言 / 双击坐垫 / 自动断电时间 /
/// 钥匙检测模式 / 开机动画 / 氛围灯）。不同车型槽位可能不同，所以这里同时保留
/// 原始指令台，读取到的真实值会原样展示，便于对照官方 App 校准。
struct VehicleSettingsView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var command = "AT+READ_PARAM"
    @State private var log: [String] = []
    @State private var paramCount = 0
    @State private var values: [String] = []
    @State private var isEditing = false
    @State private var draft: [String] = []
    @State private var lastResponse = ""

    private let labels = [
        "ESS 紧急刹车双闪",
        "语言",
        "着车双击坐垫键开坐垫",
        "钥匙开机无操作自动断电时间",
        "钥匙检测模式",
        "开机动画模式",
        "氛围灯功能开关"
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                statusCard
                paramsCard
                presetsCard
                consoleCard
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("车辆设置")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: env.ble.frameLog.count) { _, _ in parseLatest() }
        .sheet(isPresented: $isEditing) {
            editSheet
        }
    }

    private var statusCard: some View {
        Card {
            HStack(spacing: Theme.Spacing.sm) {
                Circle()
                    .fill(env.ble.state.isReady ? Theme.Palette.success : Theme.Palette.warning)
                    .frame(width: 8, height: 8)
                Text(env.ble.state.isReady ? "车辆已就绪，可读写参数" : "请先在车辆页连接蓝牙")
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

    private var paramsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("参数", subtitle: values.isEmpty ? "尚未读取" : "共 \(values.count) 项")

                if values.isEmpty {
                    Text("连接车辆后点击「读取参数」，会向车辆发送 AT+READ_PARAM。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    PrimaryButton("读取参数", systemImage: "square.and.arrow.down") {
                        read()
                    }
                    .disabled(!env.ble.state.isReady)
                } else {
                    ForEach(values.indices, id: \.self) { index in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(label(index))
                                    .font(Theme.Font.body)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Text("参数 \(index + 1)")
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            Text(values[index])
                                .font(Theme.Font.mono)
                                .foregroundStyle(Theme.Palette.accent)
                        }
                        .padding(.vertical, 3)
                    }

                    HStack(spacing: Theme.Spacing.sm) {
                        PrimaryButton("修改并写回", systemImage: "square.and.arrow.up") {
                            draft = values
                            isEditing = true
                        }
                        SecondaryButton("重新读取", systemImage: "arrow.clockwise") {
                            read()
                        }
                    }
                }

                if !lastResponse.isEmpty {
                    Text("原始返回：\(lastResponse)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var presetsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("快捷指令", subtitle: "直接写入 BLE")
                HStack(spacing: Theme.Spacing.sm) {
                    preset("读取参数", "AT+READ_PARAM")
                    preset("复位", "AT+RESET")
                }
                Text("氛围灯：AT+SET_RGB=255,0,0,1")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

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
                if log.isEmpty {
                    Text("发送后这里会显示最近的收发记录。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                } else {
                    ForEach(log.suffix(30).indices, id: \.self) { index in
                        Text(log.suffix(30)[index])
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private var editSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    ForEach(draft.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label(index))
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                            TextField("参数 \(index + 1)", text: Binding(
                                get: { draft[index] },
                                set: { draft[index] = $0 }
                            ))
                            .font(.system(.body, design: .monospaced))
                            .keyboardType(.numbersAndPunctuation)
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
                        write()
                        isEditing = false
                    }
                }
            }
        }
    }

    private func label(_ index: Int) -> String {
        index < labels.count ? labels[index] : "参数 \(index + 1)"
    }

    private func preset(_ title: String, _ value: String) -> some View {
        Button {
            command = value
            send(value)
        } label: {
            Text(title)
                .font(Theme.Font.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.Palette.surfaceSecondary, in: Capsule())
                .foregroundStyle(Theme.Palette.textPrimary)
        }
        .disabled(!env.ble.state.isReady)
    }

    private func read() {
        send("AT+READ_PARAM")
    }

    private func write() {
        guard !draft.isEmpty else { return }
        let payload = ([String(draft.count)] + draft).joined(separator: ",")
        send("AT+SET_PARAM=\(payload)")
        env.toast = "参数已写入"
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

    /// 从最近一条 RX 里解析 `个数,值...`。
    private func parseLatest() {
        guard let line = env.ble.frameLog.last(where: { $0.hasPrefix("RX ") }) else { return }
        lastResponse = String(line.dropFirst(3))
        let tokens = lastResponse
            .split(whereSeparator: { $0 == "," || $0 == "#" || $0 == " " || $0 == "\r" || $0 == "\n" })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard let first = tokens.first, let count = Int(first), (1...12).contains(count) else { return }
        paramCount = count
        let rest = Array(tokens.dropFirst().prefix(count))
        if rest.count == count {
            values = rest
        }
    }
}
