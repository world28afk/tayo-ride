import SwiftUI
import AVKit
import PDFKit
import TayoCore

/// 使用手册：内置常用操作与仪表升级说明，不再跳转外部网页。
struct ManualView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                section(
                    title: "日常操作",
                    items: [
                        "解锁/上锁：首页快捷操作区；蓝牙不在附近时会自动走 4G 远控。",
                        "座桶/油箱盖：需要靠近车辆并连接蓝牙后使用。",
                        "寻车：首页「寻车」或车辆定位页，支持蓝牙与 4G 两种通道。",
                        "投屏：仪表打开投屏界面后，用「投屏」页扫码连接。"
                    ]
                )

                section(
                    title: "仪表固件升级",
                    items: [
                        "升级前保持车辆上电，手机与仪表距离不超过 2 米。",
                        "仪表进入升级界面后会显示二维码，用「固件中心 → 仪表固件」扫描。",
                        "升级过程中不要操作车辆、不要关闭电源。",
                        "升级完成后可能听到油泵工作声，属于正常现象。"
                    ]
                )

                section(
                    title: "常见问题",
                    items: [
                        "蓝牙连不上：确认手机蓝牙已开、车辆在附近，必要时重启仪表。",
                        "4G 远控失败：确认车辆在线（仪表信号格满），稍后重试。",
                        "固件列表为空：先在「固件中心」下拉刷新；仪表固件需要先扫描仪表二维码。"
                    ]
                )

                NavigationLink {
                    OTAGuideView().environmentObject(env)
                } label: {
                    Card {
                        HStack {
                            Image(systemName: "doc.text.fill")
                                .foregroundStyle(Theme.Palette.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("OTA 升级指导书")
                                    .font(Theme.Font.headline)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                Text("应用内查看 PDF 与视频")
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("使用手册")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(api: env.api, session: env.session) }
    }

    private func section(title: String, items: [String]) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                SectionHeader(title)
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1).")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.accent)
                        Text(items[index])
                            .font(Theme.Font.body)
                            .foregroundStyle(Theme.Palette.textPrimary)
                    }
                }
            }
        }
    }
}

/// OTA 升级指导：PDF 与视频都在应用内打开。
struct OTAGuideView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    @State private var showPDF = false
    @State private var showVideo = false

    private var menu: VehicleMenuFlags { model.menu }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                if let info = menu.instrumentInformation, !info.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            SectionHeader("升级前请阅读")
                            Text(info)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader("指导资料")
                        if menu.otaGuideBook != nil {
                            Button {
                                showPDF = true
                            } label: {
                                entry("查看 PDF 指导书", "doc.richtext", "应用内预览")
                            }
                            .buttonStyle(.plain)
                        }
                        if menu.otaVideo != nil {
                            Button {
                                showVideo = true
                            } label: {
                                entry("观看升级视频", "play.rectangle.fill", "应用内播放")
                            }
                            .buttonStyle(.plain)
                        }
                        if menu.otaGuideBook == nil && menu.otaVideo == nil {
                            Text("当前车型没有配置指导资料。")
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionHeader("升级步骤")
                        Text("1. 车辆停稳、信号良好，电量充足。\n2. 打开仪表升级界面，扫描仪表二维码。\n3. 选择固件版本，确认后开始升级。\n4. 升级约 5 分钟，期间不要操作车辆。\n5. 升级完成后重新上电检查版本。")
                            .font(Theme.Font.body)
                            .foregroundStyle(Theme.Palette.textPrimary)
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("OTA 升级指导")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(api: env.api, session: env.session) }
        .sheet(isPresented: $showPDF) {
            if let url = menu.otaGuideBook {
                PDFViewer(url: url)
            }
        }
        .sheet(isPresented: $showVideo) {
            if let url = menu.otaVideo {
                VideoPlayerView(url: url)
            }
        }
    }

    private func entry(_ title: String, _ icon: String, _ subtitle: String) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(Theme.Palette.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.Font.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text(subtitle)
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .padding(.vertical, 4)
    }
}

/// 应用内 PDF 预览（先下载到内存）。
struct PDFViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var document: PDFDocument?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Group {
                if let document {
                    PDFKitView(document: document)
                } else if let errorText {
                    VStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: "doc.questionmark")
                            .font(.system(size: 32))
                            .foregroundStyle(Theme.Palette.textSecondary)
                        Text(errorText)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("OTA 指导书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let document = PDFDocument(data: data) {
                self.document = document
            } else {
                errorText = "PDF 解析失败"
            }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = document
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        uiView.document = document
    }
}

/// 应用内视频播放。
struct VideoPlayerView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VideoPlayer(player: AVPlayer(url: url))
                .ignoresSafeArea()
                .navigationTitle("升级视频")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                    }
                }
        }
    }
}
