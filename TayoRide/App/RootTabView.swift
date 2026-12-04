import SwiftUI

struct RootView: View {
    @EnvironmentObject private var env: AppEnvironment

    var body: some View {
        Group {
            if env.session.isLoggedIn {
                RootTabView()
            } else {
                LoginView()
            }
        }
        .background(Theme.Palette.background.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let toast = env.toast {
                Text(toast)
                    .font(Theme.Font.caption)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 40)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { env.toast = nil }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: env.toast)
    }
}

struct RootTabView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var selection: Tab = .home

    enum Tab: Hashable {
        case home, vehicle, ride, service, profile
    }

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .tabItem { Label("首页", systemImage: "house.fill") }
                .tag(Tab.home)

            VehicleView()
                .tabItem { Label("车辆", systemImage: "motorcycle.fill") }
                .tag(Tab.vehicle)

            RideView()
                .tabItem { Label("骑行", systemImage: "point.topleft.down.curvedto.point.bottomright.up") }
                .tag(Tab.ride)

            ServiceView()
                .tabItem { Label("服务", systemImage: "wrench.and.screwdriver.fill") }
                .tag(Tab.service)

            ProfileView()
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
                .tag(Tab.profile)
        }
    }
}
