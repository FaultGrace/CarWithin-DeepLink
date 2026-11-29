import Foundation
import Combine

/// 把 NinebotDashX 的「蓝牙唤醒仪表投屏」逻辑接进 CarWithin。
///
/// 仪表平时只开着 UDP 控制口，必须由手机通过 BLE 完成
/// `0x5B`（读取认证参数）→ `0x5C`（首次配对，需在仪表上按 P 键）→ `0x5D`（认证）
/// → `0x71`（开启导航投屏）这一串握手，才会打开视频接收端口。
///
/// 这个类只做编排：真正干活的是 `NinebotVehicleConnection`。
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

    private let link = NinebotVehicleConnection()
    private var statusSink: AnyCancellable?
    private var devicesSink: AnyCancellable?
    private var phaseSink: AnyCancellable?
    private var timeoutTask: DispatchWorkItem?
    private var completion: ((Outcome) -> Void)?

    private var finished = false
    private var pickedDevice = false
    private var pairingRequested = false
    private var projectionRequested = false

    var isRunning: Bool { completion != nil }

    /// 已经配对过的车辆，可以由调用方在启动投屏时传进来做「快速连接」。
    var hasPairedVehicle: Bool { link.garage.selected != nil }

    func start(onStatus: @escaping (String) -> Void,
               onLog: @escaping (String) -> Void,
               completion: @escaping (Outcome) -> Void) {
        guard !isRunning else { return }
        self.completion = completion
        finished = false
        pickedDevice = false
        pairingRequested = false
        projectionRequested = false

        link.onLog = { message in onLog(message) }
        onStatus(link.status)

        statusSink = link.$status.sink { [weak self] text in
            guard let self else { return }
            onStatus(text)
            self.evaluate()
        }
        devicesSink = link.$devices.sink { [weak self] devices in
            guard let self, !self.finished, !self.pickedDevice,
                  self.link.garage.selected == nil, let first = devices.first else { return }
            self.pickedDevice = true
            onLog(CWL("蓝牙唤醒：选中车辆 {1}", [first.name]))
            self.link.connectForPairing(first)
        }
        phaseSink = link.$phase.sink { [weak self] _ in
            self?.evaluate()
        }

        if link.garage.selected != nil {
            onLog(CWL("蓝牙唤醒：连接已配对车辆…"))
            link.startProjection()
        } else {
            onLog(CWL("蓝牙唤醒：扫描附近车辆…"))
            link.startScan()
        }

        let task = DispatchWorkItem { [weak self] in
            guard let self, !self.finished else { return }
            let message = self.link.status
            self.finish(.needsPairing)
            DispatchQueue.main.async {
                if !message.isEmpty { onStatus(message) }
            }
        }
        timeoutTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 75, execute: task)
    }

    /// 会话结束（停止投屏）时调用，让车机与会话对象回到干净状态。
    func stop() {
        timeoutTask?.cancel()
        timeoutTask = nil
        statusSink = nil
        devicesSink = nil
        phaseSink = nil
        completion = nil
        finished = true
        if link.phase == .active || link.phase == .starting { link.stopProjection() }
    }

    private func evaluate() {
        guard !finished else { return }
        switch link.phase {
        case .active:
            finish(.active)
        case .failed:
            finish(.failed(link.status))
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
        timeoutTask?.cancel()
        timeoutTask = nil
        statusSink = nil
        devicesSink = nil
        phaseSink = nil
        let callback = completion
        completion = nil
        callback?(outcome)
    }
}
