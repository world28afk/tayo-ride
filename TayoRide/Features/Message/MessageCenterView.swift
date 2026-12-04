import SwiftUI
import TayoCore

/// 消息中心：分为「异常记录」与「官方通知」。
struct MessageCenterView: View {
    enum Tab: String, CaseIterable {
        case alarm = "异常记录"
        case notice = "官方通知"
    }

    @EnvironmentObject private var env: AppEnvironment

    @State private var tab: Tab = .notice
    @State private var notices: [APIService.Notice] = []
    @State private var alarms: [APIService.FaultRecord] = []
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("分类", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(Theme.Spacing.md)

            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    if isLoading {
                        ProgressView().padding(.top, 40)
                    } else if tab == .notice {
                        noticeList
                    } else {
                        alarmList
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("消息")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    @ViewBuilder
    private var noticeList: some View {
        if notices.isEmpty {
            Card {
                EmptyStateView(
                    systemImage: "bell.slash",
                    title: "暂无官方通知",
                    message: errorText ?? "官方发布的公告会显示在这里。"
                )
            }
        } else {
            ForEach(notices) { notice in
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(notice.title)
                                .font(Theme.Font.headline)
                                .foregroundStyle(Theme.Palette.textPrimary)
                            Spacer()
                            if let time = notice.time {
                                Text(time.formatted(date: .abbreviated, time: .omitted))
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                        if !notice.content.isEmpty {
                            Text(notice.content)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var alarmList: some View {
        if alarms.isEmpty {
            Card {
                EmptyStateView(
                    systemImage: "checkmark.shield",
                    title: "暂无异常记录",
                    message: "车辆上报的告警会显示在这里。"
                )
            }
        } else {
            ForEach(alarms) { item in
                Card {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.code)
                                .font(.system(.headline, design: .monospaced))
                                .foregroundStyle(Theme.Palette.danger)
                            Spacer()
                            if let time = item.time {
                                Text(time.formatted(date: .abbreviated, time: .shortened))
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                        if !item.desc.isEmpty {
                            Text(item.desc)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do {
            notices = try await env.api.loadNotices()
        } catch {
            errorText = error.localizedDescription
        }
        if let vehicle = env.session.currentVehicle {
            alarms = (try? await env.api.loadFaults(pkeCode: vehicle.pkeCode)) ?? []
        }
    }
}

/// 故障诊断：读取 PKE 故障记录。
struct FaultCodeView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var faults: [APIService.FaultRecord] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                if isLoading {
                    ProgressView().padding(.top, 40)
                } else if faults.isEmpty {
                    Card {
                        EmptyStateView(
                            systemImage: loaded ? "checkmark.shield" : "stethoscope",
                            title: loaded ? "未发现故障" : "读取故障码",
                            message: errorText ?? (loaded ? "车辆当前没有上报故障记录。" : "点击下方按钮读取车辆故障码。")
                        )
                    }
                } else {
                    ForEach(faults) { fault in
                        Card {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(fault.code)
                                        .font(.system(.headline, design: .monospaced))
                                        .foregroundStyle(Theme.Palette.danger)
                                    Spacer()
                                    if let time = fault.time {
                                        Text(time.formatted(date: .abbreviated, time: .shortened))
                                            .font(Theme.Font.caption)
                                            .foregroundStyle(Theme.Palette.textSecondary)
                                    }
                                }
                                if !fault.desc.isEmpty {
                                    Text(fault.desc)
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(Theme.Palette.textSecondary)
                                }
                            }
                        }
                    }
                }

                PrimaryButton("读取故障码", systemImage: "arrow.clockwise", isLoading: isLoading) {
                    Task { await load() }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("故障诊断")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard let vehicle = env.session.currentVehicle else { return }
        isLoading = true
        errorText = nil
        defer {
            isLoading = false
            loaded = true
        }
        do {
            faults = try await env.api.loadFaults(pkeCode: vehicle.pkeCode)
        } catch {
            errorText = error.localizedDescription
        }
    }
}
