import SwiftUI

/// 行车记录仪：当前版本未集成厂商私有协议，这里给出明确说明。
struct DVRLockedView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("行车记录仪", subtitle: "需要车辆 WiFi 直连")
                        Text("记录仪走的是厂商私有 WiFi 通道（192.72.1.1），需要在车辆热点下建立连接、拉取文件列表并下载。当前版本尚未集成这套协议，暂不支持在 App 内预览与下载。")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Text("临时方案：用官方「升仕智能」App 连接记录仪导出视频。")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("行车记录仪")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 联系客服：展示已知的官方联系方式。
struct ContactSupportView: View {
    private let phones = ["13005802378"]
    private let wechats = ["fjc2848970883"]

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("电话")
                        ForEach(phones, id: \.self) { phone in
                            Link(destination: URL(string: "tel://\(phone)")!) {
                                InfoRow(phone, value: "拨打", valueColor: Theme.Palette.accent)
                            }
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("微信")
                        ForEach(wechats, id: \.self) { wechat in
                            HStack {
                                Text(wechat)
                                    .font(Theme.Font.body)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Spacer()
                                Button("复制") {
                                    UIPasteboard.general.string = wechat
                                }
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.accent)
                            }
                        }
                    }
                }

                Card {
                    Text("以上为仪表固件升级支持联系方式，来自官方 App 内的升级说明。工作日 9:00 - 18:00。")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("联系客服")
        .navigationBarTitleDisplayMode(.inline)
    }
}
