import CoreBluetooth

/// TITA 송신기(TITA_BLE)의 광고 신호를 듣기만 해서 주행 기록에 남김 — 연결하지 않음(왕눈이와 부딪히지 않게).
/// 해석용: 설정 'TITA 신호 기록'을 켰을 때만 돎. 광고 묶음의 첫 바이트(묶음 종류로 보임)별로 값이 바뀔 때만,
/// 같은 종류는 0.3초에 한 번까지 기록. 기어·속도·문 변화는 주행 기록에 이미 있으므로 시간으로 맞춰 봄.
final class TitaSniffer: NSObject, CBCentralManagerDelegate {
    static let shared = TitaSniffer()
    private static let key = "titaSniff"
    private let q = DispatchQueue(label: "tita.sniff")
    private var cm: CBCentralManager?
    private var last: [UInt8: (Data, Date)] = [:]
    private var seen = 0

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.key) }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.key)
        DriveLog.shared.log("TITA 신호 기록 " + (on ? "켬" : "끔"))
        q.async { on ? self.start() : self.stop() }
    }

    /// 앱이 켜질 때 부름 (설정이 켜져 있으면 시작)
    func resume() { q.async { if self.enabled { self.start() } } }

    private func start() {
        if cm == nil { cm = CBCentralManager(delegate: self, queue: q); return }
        if cm?.state == .poweredOn { scan() }
    }

    private func stop() {
        if cm?.isScanning == true { cm?.stopScan() }
        last = [:]
    }

    private func scan() {
        guard enabled, let cm, !cm.isScanning else { return }
        cm.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { scan() }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData ad: [String: Any], rssi: NSNumber) {
        guard let m = ad[CBAdvertisementDataManufacturerDataKey] as? Data, m.count >= 3 else { return }
        let b = [UInt8](m)
        let name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        // 회사 번호 54 E7 (캡처에서 본 값) 또는 이름 TITA
        guard (b[0] == 0x54 && b[1] == 0xE7) || name.uppercased().hasPrefix("TITA") else { return }
        let kind = b[2]
        let now = Date()
        if let (d, t) = last[kind], d == m || now.timeIntervalSince(t) < 0.3 { return }
        last[kind] = (m, now)
        seen += 1
        let hex = b.dropFirst(2).map { String(format: "%02X", $0) }.joined(separator: " ")
        DriveLog.shared.log("TITA \(hex) (\(rssi)dBm)")
    }
}
