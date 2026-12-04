import SwiftUI
import TayoCore

/// 消息中心：与原版一致，分为「异常记录」与「官方通知」。
///
/// 两个接口都是路径参数：
/// - `GET /pkeapp/message/getAlarmRecordList/{page}/{size}`
/// - `GET /pkeapp/message/getNotificationList/{page}/{size}`
struct MessageCenterView: View {
    enum Tab: String, CaseIterable {
        case alarm = "异常记录"
        case notice = "官方通知"
    }

    @EnvironmentObject private var env: AppEnvironment

    @State private var tab: Tab = .notice
    @State private var notices: [APIService.Notice] = []
    @State private var alarms: [APIService.AlarmRecord] = []
    @State private var unreadAlarm = 0
    @State private var unreadNotice = 0
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var selectedNotice: APIService.Notice?

    var body: some View {
        VStack(spacing: 0) {
            Picker("分类", selection: $tab) {
                Text(tabTitle(.alarm)).tag(Tab.alarm)
                Text(tabTitle(.notice)).tag(Tab.notice)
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
                    if let errorText {
                        Card {
                            Text(errorText)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.Palette.danger)
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .refreshable { await load() }
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .navigationTitle("消息")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $selectedNotice) { notice in
            NoticeDetailView(notice: notice)
        }
    }

    private func tabTitle(_ value: Tab) -> String {
        let count = value == .notice ? unreadNotice : unreadAlarm
        return count > 0 ? "\(value.rawValue) (\(count))" : value.rawValue
    }

    // MARK: - 官方通知

    @ViewBuilder
    private var noticeList: some View {
        if notices.isEmpty {
            Card {
                EmptyStateView(
                    systemImage: "bell.slash",
                    title: "暂无官方通知",
                    message: "官方发布的公告会显示在这里。"
                )
            }
        } else {
            ForEach(notices) { notice in
                Button {
                    selectedNotice = notice
                } label: {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                if !notice.isRead {
                                    Circle()
                                        .fill(Theme.Palette.accent)
                                        .frame(width: 6, height: 6)
                                }
                                Text(notice.title)
                                    .font(Theme.Font.headline)
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if let time = notice.time {
                                    Text(time.formatted(date: .abbreviated, time: .omitted))
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(Theme.Palette.textSecondary)
                                }
                            }
                            let text = notice.content
                            if !text.isEmpty {
                                Text(text)
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 异常记录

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
                            Text(item.title)
                                .font(Theme.Font.headline)
                                .foregroundStyle(Theme.Palette.danger)
                            Spacer()
                            if let time = item.time {
                                Text(time.formatted(date: .abbreviated, time: .shortened))
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                        if !item.content.isEmpty {
                            Text(item.content)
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
            async let noticeTask = env.api.loadNotifications()
            async let alarmTask = env.api.loadAlarmRecords()
            async let alertTask = env.api.loadUnreadCount()
            let (loadedNotices, loadedAlarms, _) = try await (noticeTask, alarmTask, alertTask)
            notices = loadedNotices
            alarms = loadedAlarms
            unreadNotice = loadedNotices.filter { !$0.isRead }.count
            unreadAlarm = loadedAlarms.filter { !$0.isRead }.count
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// 官方通知详情：正文为 HTML，这里转纯文本并展示内联图片。
struct NoticeDetailView: View {
    let notice: APIService.Notice
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Text(notice.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                    if let time = notice.time {
                        Text(time.formatted(date: .long, time: .shortened))
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    Text(notice.content)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .textSelection(.enabled)
                    ForEach(notice.images.indices, id: \.self) { index in
                        if let image = UIImage(data: notice.images[index]) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                        }
                    }
                }
                .padding(Theme.Spacing.md)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationTitle("官方通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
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
