import SwiftUI
import TayoCore

/// 车辆设置 / AT 指令控制台。
///
/// 原版「车辆设置」里的 ESS 紧急刹车双闪、着车双击坐垫键开坐垫等功能，
/// 走的是 BLE 上的 **原始 AT 指令**（`AT+READ_PARAM` / `AT+SET_PARAM=` / `AT+SET_RGB=`），
/// 不是 `*BT` 帧。参数是 7 个位置量（`firstParam`…`sevenParam`），标签在二进制里是
/// UTF-16 中文、样本中被截断，因此这里保留原始指令通道：先读参数，逐项对比官方 App
/// 的开关状态即可确定每个位置的含义，再把预设写进 `settings_presets.json`。
struct VehicleSettingsView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var command = "AT+READ_PARAM"
    @State private var log: [String] = []
    @State private var lastResponse = ""

    private let presets: [(String, String)] = [
        ("读取参数", "AT+READ_PARAM"),
        ("复位蓝牙", "AT+RESET"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                statusCard
                commandCard
                responseCard
                explainCard
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("车辆设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statusCard: some View {
        Card {
            HStack {
                Circle()
                    .fill(env.ble.state.isReady ? Theme.Palette.success : Theme.Palette.warning)
                    .frame(width: 8, height: 8)
                Text(env.ble.state.isReady ? "车辆已就绪" : "请先连接车辆")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Spacer()
            }
        }
    }

    private var commandCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("指令", subtitle: "直接写入蓝牙写特征")
                TextField("AT+READ_PARAM", text: $command)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()

                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(presets, id: \.0) { title, cmd in
                        Button(title) {
                            command = cmd
                            send()
                        }
                        .font(Theme.Font.caption)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Theme.Palette.surfaceSecondary, in: Capsule())
                        .foregroundStyle(Theme.Palette.textPrimary)
                    }
                }

                PrimaryButton("发送", systemImage: "paperplane.fill") {
                    send()
                }
                .disabled(!env.ble.state.isReady)
                .opacity(env.ble.state.isReady ? 1 : 0.5)
            }
        }
    }

    private var responseCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                SectionHeader("收发日志", subtitle: "最近 20 条")
                ForEach(recentLog.indices, id: \.self) { index in
                    Text(recentLog[index])
                        .font(Theme.Font.mono)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if recentLog.isEmpty {
                    Text("发送指令后，车机回包会显示在这里")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
    }

    private var explainCard: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader("怎么找回原来的开关")
                Text("1. 先发 AT+READ_PARAM，记录 7 个参数值；2. 在官方 App 里打开「ESS 紧急刹车双闪」，再读一次，变化的那一位就是它；3. 依次确认「着车双击坐垫键开坐垫」等开关；4. 把对应关系写进 settings_presets.json，这里就会变成正式开关。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private var recentLog: [String] {
        Array(env.ble.frameLog.suffix(20))
    }

    private func send() {
        let text = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        do {
            try env.ble.sendAT(text)
        } catch {
            log.append("发送失败：\(error.localizedDescription)")
        }
    }
}
