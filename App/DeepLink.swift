import Foundation

extension Notification.Name {
    /// 由 SceneDelegate 在收到 carwithin:// 链接时广播给当前界面。
    static let carwithinDeepLink = Notification.Name("CarWithin.DeepLink")
}

/// 支持的外部启动链接：
///
///     carwithin://start?target=192.168.1.1&retry=180&output=ninebot
///     carwithin://stop
///
/// `target` 为仪表 IP，缺省沿用 App 里保存的地址（默认 192.168.1.1）。
/// `retry` 是「等待仪表进入投屏」的秒数：窗口内连接失败或一直收不到仪表回应会
/// 自动重连，超过窗口仍失败才报错关闭。`output` 可选 ninebot / ninebot7 /
/// ninebot43，缺省为九号 5 寸。
struct CarWithinDeepLink {
    enum Action {
        case start, stop
    }

    static let scheme = "carwithin"

    var action: Action
    var target: String?
    var retrySeconds: Int
    var output: String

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
        return CarWithinDeepLink(action: action, target: target, retrySeconds: retry, output: output)
    }
}
