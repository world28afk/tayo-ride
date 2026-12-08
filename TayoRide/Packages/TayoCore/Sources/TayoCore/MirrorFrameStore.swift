import Foundation

/// 屏幕镜像帧中转。
///
/// ReplayKit 广播扩展不能直接把帧交给主 App，这里用 App Group 共享容器做一层
/// 「最新帧」交换：扩展持续覆盖写入，主 App 定时读取。真正的传输层（EasyConnect
/// / H.264 over TCP）再从这里取帧。
public enum MirrorFrameStore {

    public static let appGroup = "group.com.world28.zontesapp"
    private static let frameName = "mirror-latest.jpg"
    private static let stampName = "mirror-latest.stamp"

    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    public static func write(_ data: Data) {
        guard let container = containerURL else { return }
        let frameURL = container.appendingPathComponent(frameName)
        let stampURL = container.appendingPathComponent(stampName)
        try? data.write(to: frameURL, options: .atomic)
        let stamp = String(Date().timeIntervalSince1970)
        try? stamp.data(using: .utf8)?.write(to: stampURL, options: .atomic)
    }

    public static func latest() -> (data: Data, date: Date)? {
        guard let container = containerURL else { return nil }
        let frameURL = container.appendingPathComponent(frameName)
        let stampURL = container.appendingPathComponent(stampName)
        guard let data = try? Data(contentsOf: frameURL), !data.isEmpty else { return nil }
        let stampText = (try? String(contentsOf: stampURL, encoding: .utf8)) ?? ""
        let date = TimeInterval(stampText).map(Date.init(timeIntervalSince1970:)) ?? Date.distantPast
        return (data, date)
    }

    public static func clear() {
        guard let container = containerURL else { return }
        try? FileManager.default.removeItem(at: container.appendingPathComponent(frameName))
        try? FileManager.default.removeItem(at: container.appendingPathComponent(stampName))
    }
}
