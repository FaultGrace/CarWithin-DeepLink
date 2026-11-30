import UIKit

/// 蓝牙扫描到的九号车辆列表。
///
/// 为什么要手动选：停车场里通常同时有十几台九号在广播，
/// 自动挑「信号最强」经常还是挑到隔壁那台。让用户点一下最稳。
final class NinebotVehiclePickerViewController: UITableViewController {
    private let devices: [NinebotVehicleConnection.Device]
    private let onSelect: (NinebotVehicleConnection.Device) -> Void
    private let onAutoPick: () -> Void
    private let onRescan: () -> Void

    init(devices: [NinebotVehicleConnection.Device],
         onSelect: @escaping (NinebotVehicleConnection.Device) -> Void,
         onAutoPick: @escaping () -> Void,
         onRescan: @escaping () -> Void) {
        self.devices = devices
        self.onSelect = onSelect
        self.onAutoPick = onAutoPick
        self.onRescan = onRescan
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = CWL("选择你的九号")
        navigationItem.prompt = CWL("站在车旁边，第一行通常就是你的车")
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: CWL("自动选择"), style: .plain, target: self, action: #selector(autoPick))
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: CWL("重新扫描"), style: .plain, target: self, action: #selector(rescan))
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "vehicle")
    }

    @objc private func autoPick() {
        onAutoPick()
        dismiss(animated: true)
    }

    @objc private func rescan() {
        onRescan()
        dismiss(animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        devices.count
    }

    override func tableView(_ tableView: UITableView,
                            cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "vehicle", for: indexPath)
        let device = devices[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = device.name
        content.secondaryText = CWL("信号 {1} dBm · {2}",
                                    [String(device.rssi), device.detail])
        content.secondaryTextProperties.color = .secondaryLabel
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let device = devices[indexPath.row]
        onSelect(device)
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView,
                            titleForHeaderInSection section: Int) -> String? {
        CWL("附近 {1} 台（按信号强弱排序）", [String(devices.count)])
    }
}
