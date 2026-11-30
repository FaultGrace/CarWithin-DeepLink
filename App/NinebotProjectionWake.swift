import Foundation
import Combine

/// 把 NinebotDashX 的「蓝牙唤醒仪表投屏」逻辑接进 CarWithin。
///
/// 仪表平时只开着 UDP 控制口，必须由手机通过 BLE 完成
/// `0x5B`（读取认证参数）→ `0x5C`（首次配对，需在仪表上按 P 键）→ `0x5D`（认证）
/// → `0x71`（开启导航投屏）这一串握手，才会打开视频接收端口。
///
/// 这个类只做编排：真正干活的是 `NinebotVehicleConnection`。
///
/// 停车场里通常同时有十几台九号在广播，所以扫描要开一个窗口收集候选，
/// 再按「已保存的车架号 → 信号最强」的顺序挑目标，避免连到别人的车。
@MainActor
final class NinebotProjectionWake {
    enum Outcome {
        /// 仪表已确认开启导航投屏。
        case active
        /// 还没配对，需要用户在仪表上按 P 键（或配对超时）。
        case needsPairing
        /// 蓝牙不可用、车辆拒绝认证等。
        case failed(String)
    }

    /// 扫描窗口：先收 8 秒再挑车，避免第一个广播过来的邻居车被选中。
    private static let scanWindow: TimeInterval = 8
    private static let maximumRounds = 3

    private let link = NinebotVehicleConnection()
    private var statusSink: AnyCancellable?
    private var devicesSink: AnyCancellable?
    private var phaseSink: AnyCancellable?
    private var timeoutTask: DispatchWorkItem?
    private var scanWindowTask: DispatchWorkItem?
    private var completion: ((Outcome) -> Void)?

    private var onStatus: ((String) -> Void)?
    private var onLog: ((String) -> Void)?
    /// 扫描结束后把候选交给界面，让用户自己挑车；为空则自动挑信号最强的。
    var onPickCandidates: (([NinebotVehicleConnection.Device]) -> Void)?
    private var autoPickTask: DispatchWorkItem?

    private var finished = false
    private var pairingRequested = false
    private var projectionRequested = false
    private var rounds = 0

    /// 用户在设置里填过的车架号（可选）。填了就会优先连这台。
    private var preferredSerial: String {
        (UserDefaults.standard.string(forKey: "ninebotVehicleSerial") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
    }

    var isRunning: Bool { completion != nil }

    func start(onStatus: @escaping (String) -> Void,
               onLog: @escaping (String) -> Void,
               completion: @escaping (Outcome) -> Void) {
        guard !isRunning else { return }
        self.completion = completion
        self.onStatus = onStatus
        self.onLog = onLog
        finished = false
        pairingRequested = false
        projectionRequested = false
        rounds = 0

        link.onLog = { message in onLog(message) }
        onStatus(link.status)

        statusSink = link.$status.sink { [weak self] text in
            guard let self else { return }
            self.onStatus?(text)
            self.evaluate()
        }
        devicesSink = link.$devices.sink { _ in
            // 收集由扫描窗口结束时统一挑选，这里不做动作。
        }
        phaseSink = link.$phase.sink { [weak self] _ in
            self?.evaluate()
        }

        if link.garage.selected != nil {
            onLog(CWL("蓝牙唤醒：连接已配对车辆…"))
            link.startProjection()
        } else {
            beginScanRound()
        }

        let task = DispatchWorkItem { [weak self] in
            guard let self, !self.finished else { return }
            self.finish(.needsPairing)
        }
        timeoutTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 150, execute: task)
    }

    /// 会话结束（停止投屏）时调用，让车机与会话对象回到干净状态。
    func stop() {
        timeoutTask?.cancel(); timeoutTask = nil
        scanWindowTask?.cancel(); scanWindowTask = nil
        autoPickTask?.cancel(); autoPickTask = nil
        statusSink = nil; devicesSink = nil; phaseSink = nil
        completion = nil
        onStatus = nil
        onLog = nil
        onPickCandidates = nil
        finished = true
        if link.phase == .active || link.phase == .starting { link.stopProjection() }
    }

    // MARK: - 扫描与选车

    private func beginScanRound() {
        guard !finished else { return }
        rounds += 1
        onLog?(CWL("蓝牙唤醒：扫描附近车辆…（第 {1} 轮）", [String(rounds)]))
        link.startScan()

        let task = DispatchWorkItem { [weak self] in self?.pickVehicle() }
        scanWindowTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.scanWindow, execute: task)
    }

    private func pickVehicle() {
        guard !finished, link.garage.selected == nil else { return }
        let candidates = link.devices.filter { $0.isConnectable && !$0.name.isEmpty }
        guard !candidates.isEmpty else {
            retryScanOrGiveUp(reason: CWL("附近没有可连接的九号车辆"))
            return
        }

        let sorted = candidates.sorted { $0.rssi > $1.rssi }
        let wanted = preferredSerial
        let strongest = sorted.prefix(3)
        onLog?(CWL("蓝牙唤醒：候选 {1} 台，信号前三 {2}",
                   [String(candidates.count),
                    strongest.map { "\($0.name)(\($0.rssi))" }.joined(separator: ", ")]))
        if !wanted.isEmpty,
           let exact = sorted.first(where: { $0.name.uppercased().contains(wanted) }) {
            connect(exact)
            return
        }
        // 没指定车架号：把候选丢给界面让用户点，同时准备 20 秒后自动选信号最强的。
        if let onPickCandidates {
            onStatus?(CWL("请在 CarWithin 里选择你的车辆"))
            onPickCandidates(sorted)
            let task = DispatchWorkItem { [weak self] in
                guard let self, !self.finished, self.link.garage.selected == nil else { return }
                if let best = sorted.first { self.connect(best) }
            }
            autoPickTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: task)
            return
        }
        if let best = sorted.first { connect(best) }
    }

    /// 用户在选车界面点了某台车。
    func select(_ device: NinebotVehicleConnection.Device) {
        guard !finished, link.garage.selected == nil else { return }
        autoPickTask?.cancel(); autoPickTask = nil
        connect(device)
    }

    /// 用户在选车界面按了取消：退回自动选信号最强的。
    func autoPickStrongest() {
        guard !finished, link.garage.selected == nil else { return }
        autoPickTask?.cancel(); autoPickTask = nil
        let candidates = link.devices.filter { $0.isConnectable && !$0.name.isEmpty }
        if let best = candidates.max(by: { $0.rssi < $1.rssi }) { connect(best) }
    }

    private func connect(_ target: NinebotVehicleConnection.Device) {
        autoPickTask?.cancel(); autoPickTask = nil
        onLog?(CWL("蓝牙唤醒：选中车辆 {1}（信号 {2} dBm）", [target.name, String(target.rssi)]))
        link.connectForPairing(target)
    }

    private func retryScanOrGiveUp(reason: String) {
        onLog?(CWL("蓝牙唤醒：{1}", [reason]))
        if rounds < Self.maximumRounds {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, !self.finished, self.link.garage.selected == nil else { return }
                self.beginScanRound()
            }
        } else {
            finish(.needsPairing)
        }
    }

    // MARK: - 状态推进

    /// 用户点「重新扫描」：丢掉当前候选重新扫一轮。
    func rescan() {
        guard !finished, link.garage.selected == nil else { return }
        scanWindowTask?.cancel(); scanWindowTask = nil
        autoPickTask?.cancel(); autoPickTask = nil
        rounds = 1
        beginScanRound()
    }

    private func evaluate() {
        guard !finished else { return }
        switch link.phase {
        case .active:
            finish(.active)
        case .failed:
            // 连错了车或信号差：还有轮次就重新扫一轮，而不是立刻放弃。
            if link.garage.selected == nil, rounds < Self.maximumRounds {
                onLog?(CWL("蓝牙唤醒：连接失败，重新扫描（{1}/{2}）",
                           [String(rounds + 1), String(Self.maximumRounds)]))
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                    guard let self, !self.finished, self.link.garage.selected == nil else { return }
                    self.beginScanRound()
                }
            } else {
                finish(.failed(link.status))
            }
        case .needsPairing:
            // 0x5B 回包后进入这个状态：立刻下发 0x5C，让用户按一下 P 键。
            if !pairingRequested, link.canBeginPairing {
                pairingRequested = true
                link.beginPairing()
            }
        case .idle:
            // 配对成功后车机会断开，这里接着发起投屏会话。
            if pairingRequested, !projectionRequested, link.garage.selected != nil,
               link.status.contains(CWL("配对完成")) {
                projectionRequested = true
                link.startProjection()
            }
        default:
            break
        }
    }

    private func finish(_ outcome: Outcome) {
        guard !finished else { return }
        finished = true
        timeoutTask?.cancel(); timeoutTask = nil
        scanWindowTask?.cancel(); scanWindowTask = nil
        statusSink = nil; devicesSink = nil; phaseSink = nil
        let callback = completion
        completion = nil
        callback?(outcome)
    }
}
