import SwiftUI
import TayoCore

struct SettingsView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var wifiDryRun = true
    @State private var voiceEnabled = true
    @State private var exportedCSV: String?
    @AppStorage("appearance") private var appearance = "system"

    var body: some View {
        Form {
            Section {
                Picker("外观主题", selection: $appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("外观")
            }

            Section {
                Toggle("语音播报", isOn: $voiceEnabled)
                    .onChange(of: voiceEnabled) { value in env.navigation.voiceEnabled = value }
            } header: {
                Text("导航")
            }

            Section {
                Toggle("ECU/PKE OTA 演练模式", isOn: $wifiDryRun)
                    .onChange(of: wifiDryRun) { value in env.wifiOTA.dryRun = value }
            } header: {
                Text("实验性功能")
            } footer: {
                Text("OTA 帧格式尚未实车抓包确认，演练模式只记录日志不下发。关闭前请确认风险。")
            }

            Section {
                Text("CarPlay 投屏使用仪表原生通道；手机投屏使用 EasyConn（H.264）。旧的自绘 HUD 投屏导航已移除。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            } header: {
                Text("投屏")
            }

            Section {
                Button("导出加油记录 CSV") {
                    exportedCSV = env.fuel.exportCSV()
                }
                if let exportedCSV {
                    ShareLink(item: exportedCSV) {
                        Label("分享 CSV", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("数据")
            }

            Section {
                InfoRow("接口环境", value: "生产")
                InfoRow("车辆协议", value: "BLE 6E400001")
                InfoRow("已连接车辆", value: env.ble.connectedName ?? "--")
                if let exp = env.session.session.flatMap({ TokenSeed.claims(from: $0.accessToken).expiresAt }) {
                    InfoRow("令牌到期", value: exp.formatted(date: .abbreviated, time: .shortened))
                }
            } header: {
                Text("诊断")
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            wifiDryRun = env.wifiOTA.dryRun
            voiceEnabled = env.navigation.voiceEnabled
        }
    }
}
