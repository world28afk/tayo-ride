import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var account = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorText: String?
    @State private var agreeTerms = true

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                header
                form
                footer
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.top, 72)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.Palette.background.ignoresSafeArea())
        .task {
            if account.isEmpty, let credentials = env.session.credentials {
                account = credentials.account
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("升仕智行")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.Palette.textPrimary)
            Text("连接你的摩托车，掌握每一次出发")
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var form: some View {
        Card(padding: Theme.Spacing.lg) {
            VStack(spacing: Theme.Spacing.md) {
                field(title: "账号", systemImage: "person") {
                    TextField("手机号 / 账号", text: $account)
                        .textContentType(.username)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Divider().background(Theme.Palette.separator)

                field(title: "密码", systemImage: "lock") {
                    SecureField("登录密码", text: $password)
                        .textContentType(.password)
                }

                if let errorText {
                    Text(errorText)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Toggle(isOn: $agreeTerms) {
                    Text("我已阅读并同意《用户协议》与《隐私政策》")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .toggleStyle(.switch)
                .tint(Theme.Palette.accent)

                PrimaryButton("登录", systemImage: "arrow.right", isLoading: isSubmitting) {
                    Task { await submit() }
                }
                .disabled(!canSubmit)
                .opacity(canSubmit ? 1 : 0.5)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text("使用与升仕智能相同的账号登录")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            Text("本 App 为第三方重制版，数据与官方云端互通")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary.opacity(0.7))
        }
    }

    private var canSubmit: Bool {
        !account.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
            && agreeTerms
            && !isSubmitting
    }

    private func field<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.Palette.textSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                content()
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
            }
        }
    }

    private func submit() async {
        isSubmitting = true
        errorText = nil
        defer { isSubmitting = false }
        do {
            let session = try await env.api.login(account: account, password: password)
            do {
                try await env.api.loadVehicles()
                env.syncBLECredentials()
            } catch {
                if session.hasVehicleScope {
                    throw error
                }
                errorText = "登录成功，但当前账号只拿到消息权限（车辆接口返回：\(error.localizedDescription)）。已保留登录，可先查看消息中心。"
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}
