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
/// `open` 是启动 CarPlay 之后自动切过去的 App scheme（例如 `ninebot`），
/// `wait` 是切过去之前等几秒（0–30，默认 5），留给 CarPlay 会话起来。
struct CarWithinDeepLink {
    enum Action {
        case start, stop
    }

    static let scheme = "carwithin"

    var action: Action
    var target: String?
    var retrySeconds: Int
    var output: String
    /// 启动完成后要自动切过去的 App scheme，例如 ninebot。
    var openScheme: String?
    /// 切过去之前等待的秒数。
    var openDelaySeconds: Int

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
        let open = value("open")?
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ":/"))
        let openScheme = (open?.isEmpty ?? true) ? nil : open
        let wait = min(max(Int(value("wait") ?? "") ?? 5, 0), 30)
        return CarWithinDeepLink(action: action, target: target, retrySeconds: retry,
                                 output: output, openScheme: openScheme, openDelaySeconds: wait)
    }
}
