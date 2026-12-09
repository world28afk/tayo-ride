import SwiftUI
import UIKit
import Darwin
import ObjectiveC

/// CarPlay 投屏入口。
///
/// 升仕 TFT 的「CarPlay」通道由 `ZontesProjectionKit.framework` 实现
/// （从 `一方骑行 0.3.1` 解出并随 App 内嵌）：
/// - `ZontesProjectionEntry.makeViewController()` 返回一个已经配置好的
///   `UINavigationController`，根页面是 `MainDashboardViewController`；
/// - 页面内部负责二维码扫描、Wi-Fi 连接、CarPlay/iAP2/AirPlay 握手、
///   H.264 编解码、触控回传和 OBD。
///
/// 这里不静态链接框架，而是运行时 `dlopen`，这样：
/// 1. 模拟器构建不会因为缺少 arm64-simulator slice 而链接失败；
/// 2. 未签名 IPA 被重签时，只要嵌套框架一起签名即可正常加载。
final class CarPlayProjection {
    static let shared = CarPlayProjection()

    private var handle: UnsafeMutableRawPointer?
    private var entryClass: AnyClass?
    private(set) var lastError: String?

    private init() {}

    var frameworkPath: String {
        let frameworks = Bundle.main.privateFrameworksPath
            ?? (Bundle.main.bundlePath as NSString).appendingPathComponent("Frameworks")
        return (frameworks as NSString)
            .appendingPathComponent("ZontesProjectionKit.framework/ZontesProjectionKit")
    }

    var frameworkVersion: String {
        let frameworks = Bundle.main.privateFrameworksPath
            ?? (Bundle.main.bundlePath as NSString).appendingPathComponent("Frameworks")
        let plist = (frameworks as NSString)
            .appendingPathComponent("ZontesProjectionKit.framework/Info.plist")
        return (NSDictionary(contentsOfFile: plist)?["CFBundleShortVersionString"] as? String) ?? "-"
    }

    var isAvailable: Bool { entryClass != nil || loadIfNeeded() != nil }

    private func loadIfNeeded() -> AnyClass? {
        if let entryClass { return entryClass }

        #if targetEnvironment(simulator)
        lastError = "模拟器不包含 CarPlay 投屏组件，请在真机上使用"
        return nil
        #else
        if handle == nil {
            let path = frameworkPath
            guard FileManager.default.fileExists(atPath: path) else {
                lastError = "未找到 CarPlay 投屏组件：\(path)"
                return nil
            }
            // 清掉上一次 dlerror，避免误报。
            _ = dlerror()
            handle = dlopen(path, RTLD_NOW | RTLD_LOCAL)
            if handle == nil, let message = dlerror() {
                lastError = "CarPlay 组件加载失败：\(String(cString: message))"
                return nil
            }
        }

        guard let cls = NSClassFromString("ZontesProjectionEntry") else {
            lastError = "CarPlay 组件已加载，但没有找到 ZontesProjectionEntry"
            return nil
        }
        entryClass = cls
        lastError = nil
        return cls
        #endif
    }

    /// 对应 `+[ZontesProjectionEntry makeViewController]`。
    func makeViewController() -> UIViewController? {
        guard let cls = loadIfNeeded() else { return nil }
        let selector = NSSelectorFromString("makeViewController")
        guard let method = class_getClassMethod(cls, selector) else {
            lastError = "CarPlay 组件缺少 makeViewController"
            return nil
        }
        typealias MakeFunction = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
        let function = unsafeBitCast(method_getImplementation(method), to: MakeFunction.self)
        guard let object = function(cls as AnyObject, selector)?.takeUnretainedValue() else {
            lastError = "CarPlay 组件没有返回界面"
            return nil
        }
        guard let controller = object as? UIViewController else {
            lastError = "CarPlay 组件返回的不是 UIViewController"
            return nil
        }
        lastError = nil
        return controller
    }

    /// 对应 `+[ZontesProjectionEntry stopViewController:]`，停止会话、释放端口。
    func stop(_ controller: UIViewController?) {
        guard let controller, let cls = loadIfNeeded() else { return }
        let selector = NSSelectorFromString("stopViewController:")
        guard let method = class_getClassMethod(cls, selector) else { return }
        typealias StopFunction = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        let function = unsafeBitCast(method_getImplementation(method), to: StopFunction.self)
        function(cls as AnyObject, selector, controller)
    }
}

// MARK: - 入口面板

struct CarPlayProjectionPanel: View {
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            hero
            card
            helpCard
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var hero: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ZStack {
                Circle()
                    .fill(Theme.Palette.accent.opacity(0.12))
                    .frame(width: 84, height: 84)
                Image(systemName: "car.fill")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(Theme.Palette.accent)
            }
            Text("CarPlay 投屏")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.Palette.textPrimary)
            Text("把 iPhone 画面投到升仕仪表，支持仪表触控与车把按键回传")
                .font(Theme.Font.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.md)
    }

    private var card: some View {
        Card {
            VStack(alignment: .center, spacing: Theme.Spacing.sm) {
                SectionHeader("仪表 CarPlay", subtitle: "替代旧的「投屏导航」")
                Text("在仪表上打开投屏页，点击下方按钮后扫描仪表二维码。连接、鉴权、编码和触控回传都由 CarPlay 投屏组件完成。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)

                PrimaryButton("打开 CarPlay 投屏", systemImage: "car.fill") {
                    open()
                }

                if let errorText {
                    Text(errorText)
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.Palette.danger)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: Theme.Spacing.xs) {
                    StatusPill(
                        CarPlayProjection.shared.isAvailable ? "组件已就绪" : "组件未就绪",
                        color: CarPlayProjection.shared.isAvailable ? Theme.Palette.success : Theme.Palette.danger
                    )
                    StatusPill("v\(CarPlayProjection.shared.frameworkVersion)", color: Theme.Palette.textSecondary)
                }
            }
        }
    }

    private var helpCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader("连接步骤")
                Text("1. 仪表进入「手机互联 / CarPlay」页面并显示二维码。\n2. 手机先打开 Wi-Fi、蓝牙和定位。\n3. 点「打开 CarPlay 投屏」，在组件里扫描二维码。\n4. 组件会引导加入仪表 Wi-Fi，并自动建立 CarPlay 通道。")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
    }

    private func open() {
        errorText = nil
        if let error = CarPlayProjectionPresenter.shared.present() {
            errorText = error
        }
    }
}

// MARK: - UIKit 直接呈现

/// 用 UIKit 直接把框架的 `UINavigationController` 全屏 present。
///
/// 之前把它作为 child 塞进 SwiftUI 的 `fullScreenCover`，框架内部在
/// `viewDidAppear` 里又会 `present` 自己的引导页；child + 已存在的 cover
/// 会让 UIKit 的 present 走错层级，表现为 CarPlay 界面一闪就退出。
/// 这里改成由最顶层 VC 直接 present，框架的 `present/dismiss` 处于同一套
/// presentation 链里；关闭按钮改成覆盖在框架 view 上的 UIButton，避免被
/// 框架重建 navigationItem 时覆盖。
final class CarPlayProjectionPresenter: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = CarPlayProjectionPresenter()

    private weak var presented: UIViewController?
    private var closeButton: UIButton?

    private override init() { super.init() }

    /// 成功返回 nil，失败返回可展示的错误。
    func present() -> String? {
        if let presented, presented.presentingViewController != nil {
            return nil
        }
        guard let parent = UIApplication.shared.topMostViewController else {
            return "找不到当前界面"
        }
        guard CarPlayProjection.shared.isAvailable else {
            return CarPlayProjection.shared.lastError ?? "CarPlay 投屏组件不可用"
        }
        guard let controller = CarPlayProjection.shared.makeViewController() else {
            return CarPlayProjection.shared.lastError ?? "CarPlay 组件没有返回界面"
        }
        controller.modalPresentationStyle = .fullScreen
        controller.modalTransitionStyle = .coverVertical
        parent.present(controller, animated: true) { [weak self, weak controller] in
            guard let self, let controller else { return }
            self.presented = controller
            controller.presentationController?.delegate = self
            self.installCloseButton(on: controller)
        }
        return nil
    }

    @objc private func closeTapped() {
        guard let controller = presented else { return }
        CarPlayProjection.shared.stop(controller)
        controller.dismiss(animated: true) { [weak self] in
            self?.presented = nil
            self?.closeButton?.removeFromSuperview()
            self?.closeButton = nil
        }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        CarPlayProjection.shared.stop(presentationController.presentedViewController)
        presented = nil
        closeButton?.removeFromSuperview()
        closeButton = nil
    }

    private func installCloseButton(on controller: UIViewController) {
        closeButton?.removeFromSuperview()
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setImage(UIImage(systemName: "xmark"), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        button.layer.cornerRadius = 18
        button.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        controller.view.addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            button.topAnchor.constraint(equalTo: controller.view.safeAreaLayoutGuide.topAnchor, constant: 10),
            button.widthAnchor.constraint(equalToConstant: 36),
            button.heightAnchor.constraint(equalToConstant: 36)
        ])
        closeButton = button
    }
}

private extension UIApplication {
    var topMostViewController: UIViewController? {
        let scenes = connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
        var top = window?.rootViewController
        while let current = top {
            if let presented = current.presentedViewController {
                top = presented
            } else if let nav = current as? UINavigationController {
                top = nav.visibleViewController
            } else if let tab = current as? UITabBarController {
                top = tab.selectedViewController
            } else {
                break
            }
        }
        return top
    }
}


