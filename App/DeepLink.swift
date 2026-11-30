import Foundation

extension Notification.Name {
    /// 由 SceneDelegate 在收到 carwithin:// 链接时广播给当前界面。
    static let carwithinDeepLink = Notification.Name("CarWithin.DeepLink")
}

/// 支持的外部启动链接：
///
///     carwithin://start?target=192.168.1.1&retry=180&output=ninebot
///     carwithin://start?target=192.168.1.1&retry=180&open=ninebot&wait=5
///     carwithin://stop
///
/// `target` 为仪表 IP，缺省沿用 App 里保存的地址（默认 192.168.1.1）。
/// `retry` 是「等待仪表进入投屏」的秒数：窗口内连接失败或一直收不到仪表回应会
/// 自动重连，超过窗口仍失败才报错关闭。`output` 可选 ninebot / ninebot7 /
/// ninebot43，缺省为九号 5 寸。
/// `open` 是启动 CarPlay 之后自动切过去的 App：可以只写 scheme（例如 `ninebot`），
/// 也可以写完整 URL（例如 `open=ninebot%3A%2F%2Fninebot.ninebot.cn%2FjumpToPage%3F...`），
/// 后者能直接落到九号出行的车辆页。`wait` 是切过去之前等几秒（0–30，默认 5），
/// 留给 CarPlay 会话起来。
struct CarWithinDeepLink {
    enum Action {
        case start, stop
    }

    static let scheme = "carwithin"

    var action: Action
    var target: String?
    var retrySeconds: Int
    var output: String
    /// 启动完成后要自动切过去的 App。写 scheme（`ninebot`）会补成 `ninebot://`；
    /// 写完整 URL 则原样打开，可以带上 jumpToPage 之类的路由。
    var openURLString: String?
    /// 切过去之前等待的秒数。
    var openDelaySeconds: Int
    /// 目标车辆车架号（可选）。填了蓝牙唤醒就只连这台，停车场里不会认错车。
    var vehicleSerial: String?

    // 冷启动时系统会在界面创建前投递 URL，先暂存最近一条，界面就绪后再取。
    private static let pendingLock = NSLock()
    private static var pendingURL: URL?

    static func post(_ url: URL) {
        pendingLock.lock()
        pendingURL = url
        pendingLock.unlock()
        NotificationCenter.default.post(name: .carwithinDeepLink, object: url)
    }

    static func consumePending() -> URL? {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        let url = pendingURL
        pendingURL = nil
        return url
    }

    static func parse(_ url: URL) -> CarWithinDeepLink? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let action: Action
        switch (url.host ?? "").lowercased() {
        case "stop": action = .stop
        case "start", "": action = .start
        default: return nil
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name.lowercased() == name }?
                .value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let retry = min(max(Int(value("retry") ?? "") ?? 0, 0), 900)
        let output = (value("output") ?? "ninebot").lowercased()
        let target = value("target").flatMap { $0.isEmpty ? nil : $0 }
        let openRaw = value("open").flatMap { $0.isEmpty ? nil : $0 }
        let openURLString: String? = openRaw.map { raw in
            if raw.contains("://") { return raw }
            return raw.trimmingCharacters(in: CharacterSet(charactersIn: ":/")) + "://"
        }
        let wait = min(max(Int(value("wait") ?? "") ?? 5, 0), 30)
        let serial = value("sn").flatMap { $0.isEmpty ? nil : $0.uppercased() }
        return CarWithinDeepLink(action: action, target: target, retrySeconds: retry,
                                 output: output, openURLString: openURLString,
                                 openDelaySeconds: wait, vehicleSerial: serial)
    }
}
