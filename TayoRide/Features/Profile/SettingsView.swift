import SwiftUI
import TayoCore

struct SettingsView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var wifiDryRun = true
    @State private var hudMark = "9"
    @State private var voiceEnabled = true
    @State private var backgroundProjection = true
    @State private var exportedCSV: String?
    @State private var tokenInput = ""
    @State private var tokenMessage: String?
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("login.useMPaaS") private var useMPaaS = true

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
                Toggle("msbox mgw 登录（209）", isOn: $useMPaaS)
                    .onChange(of: useMPaaS) { _, value in
                        env.api.mpaasLoginEnabled = value
                    }
            } header: {
                Text("登录通道")
            } footer: {
                Text("优先走 msbox 的 mgw 通道（RSA+AES+MD5 sign）拿 sys=209 车辆权限；失败会自动回退到明文通道。")
            }
            Section {
                Toggle("语音播报", isOn: $voiceEnabled)
                    .onChange(of: voiceEnabled) { _, value in env.navigation.voiceEnabled = value }
                Toggle("息屏继续投屏", isOn: $backgroundProjection)
                    .onChange(of: backgroundProjection) { _, value in env.navigation.backgroundProjection = value }
            } header: {
                Text("导航")
            } footer: {
                Text("息屏投屏依赖后台定位与静音音频保活，会增加一定耗电。")
            }

            Section {
                Toggle("ECU/PKE OTA 演练模式", isOn: $wifiDryRun)
                    .onChange(of: wifiDryRun) { _, value in env.wifiOTA.dryRun = value }
                HStack {
                    Text("HUD 指令标记")
                    Spacer()
                    TextField("9", text: $hudMark)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 60)
                }
            } header: {
                Text("实验性功能")
            } footer: {
                Text("OTA 帧格式尚未实车抓包确认，演练模式只记录日志不下发。关闭前请确认风险。")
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

            Section {
                SecureField("粘贴官方 App 的 X-Token", text: $tokenInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("保存令牌") { applyToken() }
                    .disabled(tokenInput.trimmingCharacters(in: .whitespaces).isEmpty)
                if let tokenMessage {
                    Text(tokenMessage)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            } header: {
                Text("云端令牌")
            } footer: {
                Text("登录已改为 ifino/H5 网关的 sys=209 明文通道（password 字段），拿到车辆权限后这里不再需要粘贴令牌。仅当账号被风控或网关升级时，才用抓包得到的 X-Token 兜底；令牌约 15 天过期。")
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            wifiDryRun = env.wifiOTA.dryRun
            voiceEnabled = env.navigation.voiceEnabled
            backgroundProjection = env.navigation.backgroundProjection
            env.api.mpaasLoginEnabled = useMPaaS
        }
    }

    private func applyToken() {
        let token = tokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        guard TokenSeed.isValid(token) else {
            tokenMessage = "令牌已过期，请重新抓包"
            return
        }
        let claims = TokenSeed.claims(from: token)
        let session = LoginSession(
            accessToken: token,
            refreshToken: nil,
            expiresIn: nil,
            tokenType: "Bearer",
            userId: claims.userId,
            userName: env.session.session?.userName,
            channel: "209"
        )
        env.session.save(session)
        env.api.restoreToken(token)
        tokenInput = ""
        tokenMessage = "已保存，返回首页下拉刷新"
        Task { try? await env.api.loadVehicles() }
    }
}
