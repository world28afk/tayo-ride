import SwiftUI
import TayoCore

struct FlashProgressView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    let job: FlashJob

    @State private var started = false
    @State private var finished = false
    @State private var errorText: String?

    private var progress: FlashProgress {
        job.isDashboard ? env.flasher.progress : env.wifiOTA.progress
    }

    private var logLines: [String] {
        job.isDashboard ? env.flasher.log : env.wifiOTA.log
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Spacing.lg) {
                Spacer(minLength: 20)

                ZStack {
                    Circle()
                        .stroke(Theme.Palette.surfaceSecondary, lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: progress.fraction)
                        .stroke(Theme.Palette.accent, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.3), value: progress.fraction)
                    VStack(spacing: 4) {
                        Text("\(Int(progress.fraction * 100))%")
                            .font(Theme.Font.hero)
                            .foregroundStyle(Theme.Palette.textPrimary)
                        Text(progress.stage.rawValue)
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                .frame(width: 200, height: 200)

                Text(progress.message)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)

                if let errorText {
                    Text(errorText)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                logView

                Spacer()

                if finished {
                    PrimaryButton("完成") { dismiss() }
                } else {
                    SecondaryButton("取消") {
                        env.flasher.cancel()
                        env.wifiOTA.disconnect()
                        dismiss()
                    }
                }
            }
            .padding(Theme.Spacing.lg)
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle(job.isDashboard ? "仪表刷写" : "固件 OTA")
            .navigationBarTitleDisplayMode(.inline)
            .task { await start() }
        }
    }

    private var recentLogLines: [String] {
        Array(logLines.suffix(16))
    }

    private var logView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(recentLogLines.indices, id: \.self) { index in
                    Text(recentLogLines[index])
                        .font(Theme.Font.mono)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if recentLogLines.isEmpty {
                    Text("等待开始…")
                        .font(Theme.Font.mono)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        }
        .frame(maxHeight: 140)
        .padding(Theme.Spacing.sm)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.sm))
    }

    private func start() async {
        guard !started else { return }
        started = true

        switch job {
        case .dashboard(let firmware):
            guard let pkeCode = env.session.currentVehicle?.pkeCode else {
                errorText = "缺少车辆信息"
                return
            }
            do {
                try await env.flasher.flash(firmware, pkeCode: pkeCode)
                finished = true
            } catch {
                errorText = error.localizedDescription
            }

        case .wifi(let firmware):
            env.wifiOTA.connect()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            do {
                try await env.wifiOTA.flash(firmware)
                finished = true
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
