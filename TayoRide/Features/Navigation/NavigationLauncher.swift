import SwiftUI
import MapKit

/// 导航目的地。
struct NavigationDestination: Identifiable, Equatable {
    let id = UUID()
    let latitude: Double
    let longitude: Double
    let name: String

    init(latitude: Double, longitude: Double, name: String) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
    }
}

/// 已安装的导航应用。按 `canOpenURL` 枚举，用户自己选。
enum NavigationApp: String, CaseIterable, Identifiable {
    case apple
    case amap
    case baidu
    case tencent
    case google
    case waze

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .apple: return "Apple 地图"
        case .amap: return "高德地图"
        case .baidu: return "百度地图"
        case .tencent: return "腾讯地图"
        case .google: return "Google 地图"
        case .waze: return "Waze"
        }
    }

    var systemImage: String {
        switch self {
        case .apple: return "map.fill"
        case .amap: return "location.north.circle.fill"
        case .baidu: return "map.circle.fill"
        case .tencent: return "paperplane.circle.fill"
        case .google: return "globe"
        case .waze: return "car.circle.fill"
        }
    }

    /// 用于探测是否安装的 scheme。
    private var probeURL: URL? {
        switch self {
        case .apple: return URL(string: "maps://")
        case .amap: return URL(string: "iosamap://")
        case .baidu: return URL(string: "baidumap://")
        case .tencent: return URL(string: "qqmap://")
        case .google: return URL(string: "comgooglemaps://")
        case .waze: return URL(string: "waze://")
        }
    }

    var isInstalled: Bool {
        guard let probeURL else { return false }
        return UIApplication.shared.canOpenURL(probeURL)
    }

    /// 当前设备已安装的导航应用；Apple 地图始终保留为兜底。
    static var installed: [NavigationApp] {
        let apps = allCases.filter(\.isInstalled)
        return apps.contains(.apple) ? apps : [.apple] + apps
    }

    func open(_ destination: NavigationDestination) {
        let lat = destination.latitude
        let lon = destination.longitude
        let name = destination.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let urlString: String
        switch self {
        case .apple:
            urlString = "http://maps.apple.com/?daddr=\(lat),\(lon)&q=\(name)&dirflg=d"
        case .amap:
            urlString = "iosamap://path?sourceApplication=shitu&dlat=\(lat)&dlon=\(lon)&dname=\(name)&dev=0&t=0"
        case .baidu:
            urlString = "baidumap://map/direction?destination=latlng:\(lat),\(lon)|name:\(name)&coord_type=gcj02&mode=driving&src=com.world28.zontesapp"
        case .tencent:
            urlString = "qqmap://map/routeplan?type=drive&to=\(name)&tocoord=\(lat),\(lon)&referer=shitu"
        case .google:
            urlString = "comgooglemaps://?daddr=\(lat),\(lon)&directionsmode=driving"
        case .waze:
            urlString = "waze://?ll=\(lat),\(lon)&navigate=yes"
        }
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }
}

/// 弹出系统级选择框：列出所有已安装导航应用。
private struct NavigationAppChooser: ViewModifier {
    @Binding var destination: NavigationDestination?

    private var isPresented: Binding<Bool> {
        Binding(
            get: { destination != nil },
            set: { if !$0 { destination = nil } }
        )
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "选择导航应用",
            isPresented: isPresented,
            titleVisibility: .visible
        ) {
            ForEach(NavigationApp.installed) { app in
                Button {
                    if let destination {
                        app.open(destination)
                    }
                    destination = nil
                } label: {
                    Label(app.displayName, systemImage: app.systemImage)
                }
            }
            Button("取消", role: .cancel) { destination = nil }
        } message: {
            Text(destination.map { "导航到 \($0.name)" } ?? "")
        }
    }
}

extension View {
    func navigationAppChooser(destination: Binding<NavigationDestination?>) -> some View {
        modifier(NavigationAppChooser(destination: destination))
    }
}
