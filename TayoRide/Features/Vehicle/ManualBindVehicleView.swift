import SwiftUI

/// 手动绑定车辆：云端拿不到车辆列表时，用 PKE 码直接启用蓝牙功能。
struct ManualBindVehicleView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    @State private var pkeCode = ""
    @State private var modelName = ""
    @State private var nickname = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("PKE 码（16 位）", text: $pkeCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                } header: {
                    Text("车辆标识")
                } footer: {
                    Text("PKE 码印在钥匙或说明书上，也可在官方 App 的车辆详情里查看。用于蓝牙握手与指令签名。")
                }

                Section("车辆信息") {
                    TextField("车型，例如 703F", text: $modelName)
                    TextField("备注名（选填）", text: $nickname)
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
            }
            .navigationTitle("手动绑定车辆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func save() {
        let code = pkeCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count >= 8 else {
            errorText = "PKE 码至少 8 位"
            return
        }
        env.session.addLocalVehicle(pkeCode: code, modelName: modelName, nickname: nickname)
        env.syncBLECredentials()
        dismiss()
    }
}
