import SwiftUI

/// 投屏中心。
///
/// 旧的「投屏导航」已移除：它依赖自绘 HUD + 自定义 TCP 帧，
/// 无法和升仕仪表的投屏协议对上。现在分成两条真正可用的链路：
/// - CarPlay 投屏：走仪表原生 CarPlay 通道（ZontesProjectionKit）；
/// - 手机投屏：走 EasyConn（10920/10921/10922）推 H.264。
struct NavigationScreen: View {
    enum ProjectionMode: String, CaseIterable {
        case carPlay = "CarPlay 投屏"
        case mirror = "手机投屏"
    }

    @State private var mode: ProjectionMode

    init(mode: ProjectionMode = .carPlay) {
        _mode = State(initialValue: mode)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                Picker("投屏方式", selection: $mode) {
                    ForEach(ProjectionMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch mode {
                case .carPlay:
                    CarPlayProjectionPanel()
                case .mirror:
                    ScreenMirrorPanel()
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("投屏")
        .navigationBarTitleDisplayMode(.inline)
    }
}
