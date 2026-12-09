import SwiftUI
import TayoCore

/// 服务页。结构对齐九号出行：顶部服务卡片 + 分组入口。
struct ServiceView: View {
    @EnvironmentObject private var env: AppEnvironment
    @StateObject private var model = HomeViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    hero
                    firmwareSection
                    vehicleSection
                    rideSection
                    helpSection
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .background(Color.clear)
            .navigationTitle("服务")
            .navigationBarTitleDisplayMode(.large)
            .task { await model.load(api: env.api, session: env.session) }
        }
    }

    private var hero: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.Palette.textPrimary, Theme.Palette.textPrimary.opacity(0.75)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("车辆服务")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.Palette.background)
                    Text(serviceSubtitle)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.background.opacity(0.75))
                }
                Spacer()
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Theme.Palette.accent)
            }
            .padding(Theme.Spacing.lg)
        }
        .frame(height: 110)
    }

    private var serviceSubtitle: String {
        if let until = env.session.currentVehicle?.serviceValidUntil {
            return "服务有效期至 \(until.formatted(date: .numeric, time: .omitted))"
        }
        return "保养、固件与故障一站处理"
    }

    private var firmwareSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("固件与升级", subtitle: model.menu.ota ? "官方源" : "当前车型未开放")
            NavigationLink { FirmwareCenterView().environmentObject(env) } label: {
                row("固件中心", "仪表 / ECU / PKE", "arrow.down.circle.fill")
            }
            .buttonStyle(.plain)

            NavigationLink { FirmwareHistoryView(mode: .dashboardOnly).environmentObject(env) } label: {
                row("仪表历史固件", "当前车型全部可下载版本", "rectangle.on.rectangle.angled")
            }
            .buttonStyle(.plain)

            NavigationLink { FirmwareHistoryView(mode: .all).environmentObject(env) } label: {
                row("全部历史固件", "仪表 / ECU / PKE", "shippingbox.fill")
            }
            .buttonStyle(.plain)
        }
    }

    private var vehicleSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("车辆服务")

            NavigationLink { VehicleInfoView().environmentObject(env) } label: {
                row("车辆信息", "车型、PKE、车架号与连接状态", "motorcycle")
            }
            .buttonStyle(.plain)

            NavigationLink { DigitalKeyView().environmentObject(env) } label: {
                row("数字钥匙", "已配对钥匙与清钥匙申请", "key.fill")
            }
            .buttonStyle(.plain)

            NavigationLink { CommLogView().environmentObject(env) } label: {
                row("通信日志", "BLE 收发帧排查", "antenna.radiowaves.left.and.right")
            }
            .buttonStyle(.plain)

            NavigationLink { VehicleSettingsView().environmentObject(env) } label: {
                row("车辆设置", "PKE 设置 · 钥匙检测 · 断电与报警", "slider.horizontal.3")
            }
            .buttonStyle(.plain)

            NavigationLink { AuthorizationListView().environmentObject(env) } label: {
                row("授权管理", "查看授权与钥匙", "person.badge.key.fill")
            }
            .buttonStyle(.plain)

            NavigationLink {
                VehicleLocationView(location: nil, vehicleName: env.session.currentVehicle?.displayName ?? "我的摩托车")
                    .environmentObject(env)
            } label: {
                row("车辆定位", "最近上报位置", "mappin.and.ellipse")
            }
            .buttonStyle(.plain)

            NavigationLink { FaultCodeView().environmentObject(env) } label: {
                row("故障诊断", model.menu.motoDiagnosis ? "读取车辆故障码" : "当前车型未开放", "stethoscope")
            }
            .buttonStyle(.plain)

            NavigationLink { MessageCenterView().environmentObject(env) } label: {
                row("消息中心", "公告与告警", "bell")
            }
            .buttonStyle(.plain)

            NavigationLink { MaintenanceView().environmentObject(env) } label: {
                row("保养提醒", maintenanceText, "calendar.badge.clock")
            }
            .buttonStyle(.plain)
        }
    }

    private var maintenanceText: String {
        guard let mileage = model.snapshot.telemetry.maintenanceMileage else { return "按里程提醒" }
        return "剩余保养 \(String(format: "%.0f", mileage)) km"
    }

    private var rideSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("骑行")
            NavigationLink { TrackHistoryView().environmentObject(env) } label: {
                row("历史轨迹", "按次回放骑行轨迹", "map.fill")
            }
            .buttonStyle(.plain)

            NavigationLink { RideStatsView().environmentObject(env) } label: {
                row("骑行数据", "里程、速度与油耗统计", "chart.bar.xaxis")
            }
            .buttonStyle(.plain)

            if model.menu.tachograph || model.menu.postInstalledRecorder {
                NavigationLink { DVRLockedView() } label: {
                    row("行车记录仪", "查看记录仪视频与照片", "video.fill")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var helpSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            SectionHeader("帮助与支持")
            NavigationLink { ManualView().environmentObject(env) } label: {
                row("使用手册", "连接、刷写与常见问题", "book")
            }
            .buttonStyle(.plain)

            NavigationLink { OTAGuideView().environmentObject(env) } label: {
                row("OTA 升级指导", "应用内查看 PDF 与视频", "doc.text")
            }
            .buttonStyle(.plain)

            NavigationLink { ServiceStoresView().environmentObject(env) } label: {
                row("服务网点", "按当前位置查找最近门店", "building.2")
            }
            .buttonStyle(.plain)

            NavigationLink { ContactSupportView() } label: {
                row("联系客服", "查看官方联系方式", "phone")
            }
            .buttonStyle(.plain)
        }
    }

    private func row(_ title: String, _ subtitle: String, _ systemImage: String) -> some View {
        Card {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.Palette.accent)
                    .frame(width: 32)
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
        }
    }
}
