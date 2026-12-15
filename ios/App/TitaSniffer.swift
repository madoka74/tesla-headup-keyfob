import CoreBluetooth

/// 화면 TITA 아이콘 상태 — 끔(설정 꺼짐) · 찾는 중(켰는데 2초 넘게 못 받음) · 받는 중
enum TitaLink: Equatable { case off, searching, live }

/// TITA 송신기(TITA_BLE)가 내보내는 광고 값 중 확정된 것만 푼 결과 (docs/tita-protocol.md 2장)
struct TitaFrame: Equatable {
    var gear: String?        // "P" "R" "N" "D" — 7(구동 꺼짐, 주차해 둔 차)도 P. 그 밖(0 등)은 nil
    var gearRaw: Int         // 0번 칸 비트3~5 원래 값 (1 P, 2 R, 3 N, 4 D, 7 구동 꺼짐)
    var kmh: Double          // 2km/h 단위
    var turn: Int            // -1 왼쪽, 1 오른쪽, 0 꺼짐 (양쪽 동시 = 비상등·잠금 깜빡임 → 0으로 둠)
    var doors: [Bool]?       // P(1)일 때만: 운전석, 보조석, 운전석 뒤, 보조석 뒤
    var frunk: Bool?         // P(1)일 때만
    var locked: Bool?        // P(1)·구동 꺼짐(7)일 때만: 8번 칸 비트7 잠김 / 비트6 풀림 (v1.0.8, 실차 기록 9번 맞음)
    // v1.0.9 왕눈이 화면용 (tita-protocol 2장 확정, 사각지대만 3장 '거의 확정')
    var hazard = false       // 2번 칸 비트4
    var brake = false        // 0번 칸 비트6
    var belt = false         // true = 다 맴. 5번 칸 비트4는 1 = 안전벨트 경고(누군가 풂) → 반대로 씀 (v1.0.14)
    var fsd = false          // 4번 칸 비트2
    var steer = 0.0          // 10~11번 칸: (값 − 8192) × 0.1도, 음수 = 오른쪽
    var blind = 0            // 3번 칸 비트0 왼쪽 · 비트2 오른쪽 → -1 · 1 · 양쪽 2 · 없음 0
    var highBeam: Bool?      // 21번 칸 비트2 — 순번 0·2·4·6 묶음에만 있음 (그 밖 묶음은 nil)
    // v1.0.15 (12/15 v1.0.13 주행 기록 표시로 찾음, tita-protocol 2장)
    var attention = false    // 4번 칸 비트6: 전방 주시 경고 때 1초쯤 1 (주행 내내 두 번, 표시와 맞음)
    var charge = 0           // 12번 칸 아래 3비트: 0 없음, 1 꽂음, 2 시작 중, 3 충전 중, 5 멈춤 (충전 한 번 기록)

    /// p: 회사 번호 2바이트 뒤 24바이트
    static func decode(_ p: [UInt8]) -> TitaFrame? {
        guard p.count >= 24, p.contains(where: { $0 != 0 }) else { return nil }   // 전부 0인 묶음은 뜻 없음
        let raw = Int((p[0] >> 3) & 7)
        let g: String?
        switch raw {
        case 1, 7: g = "P"     // 7 = 구동 장치 꺼짐(주차 후 내림, 차에 타기 전) — 기록상 주차 중에만 나옴
        case 2: g = "R"
        case 3: g = "N"        // v1.0.8: 차 블루투스 N 기록과 4번 맞음
        case 4: g = "D"
        default: g = nil
        }
        let b2 = p[2]
        let left = b2 & 0x03 != 0, right = b2 & 0x0C != 0
        let turn = left && !right ? -1 : (right && !left ? 1 : 0)
        var f = TitaFrame(gear: g, gearRaw: raw, kmh: Double(p[1]) * 2, turn: turn, doors: nil, frunk: nil, locked: nil)
        f.hazard = b2 & 0x10 != 0
        f.brake = p[0] & 0x40 != 0
        // v1.0.14: 비트4 = 1이면 안전벨트 경고(운전석이든 사람이 앉은 조수석이든 풂). v1.0.7 표시 5~8도 풀 때 1, 맬 때 0
        f.belt = p[5] & 0x10 == 0
        f.fsd = p[4] & 0x04 != 0
        f.attention = p[4] & 0x40 != 0
        f.charge = Int(p[12] & 0x07)
        f.steer = (Double(Int(p[10]) | Int(p[11]) << 8) - 8192) * 0.1
        let bl = p[3] & 0x01 != 0, br = p[3] & 0x04 != 0
        f.blind = bl && br ? 2 : (bl ? -1 : (br ? 1 : 0))
        if (p[0] & 0x07) % 2 == 0 { f.highBeam = p[21] & 0x04 != 0 }
        // 8번 칸은 주차일 때만 문·잠금 뜻. R·D에서는 다른 값
        let b8 = p[8]
        if raw == 1 || raw == 7 {
            switch b8 & 0xC0 {
            case 0x40: f.locked = false
            case 0x80: f.locked = true
            default: break
            }
        }
        if raw == 1, b8 & 0x40 != 0 {
            f.doors = [b8 & 0x01 != 0, b8 & 0x02 != 0, b8 & 0x04 != 0, b8 & 0x08 != 0]
            f.frunk = b8 & 0x10 != 0
        }
        return f
    }
}

/// TITA 송신기(TITA_BLE)의 광고 신호를 듣기만 함 — 연결하지 않음(왕눈이와 부딪히지 않게).
/// 설정 'TITA 신호'를 켰을 때만 돎.
/// - 확정된 값(기어·속도·깜빡이·P일 때 문·잠금)을 풀어 CarStore로 넘김 (v1.0.7, v1.0.8 고침)
/// - 해석용: 광고 묶음의 첫 바이트별로 값이 바뀔 때만, 같은 종류는 0.3초에 한 번까지 주행 기록에 남김
final class TitaSniffer: NSObject, CBCentralManagerDelegate {
    static let shared = TitaSniffer()
    private static let key = "titaSniff"
    private let q = DispatchQueue(label: "tita.sniff")
    private var cm: CBCentralManager?
    private var last: [UInt8: (Data, Date)] = [:]
    private var seen = 0
    private var sentAt = Date.distantPast
    private var sent: TitaFrame?
    private var idLogged = false

    /// 풀린 값을 받는 곳 (메인 스레드에서 부름)
    var onFrame: ((TitaFrame) -> Void)?

    // 다른 스레드(차 블루투스 세션)에서 읽음
    private let lock = NSLock()
    private var _gearAt = Date.distantPast
    /// 최근 2초 안에 TITA에서 확정 기어를 받았는지 — 받는 동안은 차에 기어를 덜 물음
    var isLive: Bool { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(_gearAt) < 2 }

    /// v1.0.12: 설정과 상관없이 늘 들음 (값은 늘 씀). 설정은 해석용 'TITA ..' 기록 줄만 켜고 끔
    var enabled: Bool { true }
    private static let logKey = "titaLog"
    /// 예전 설정 'TITA 신호'를 켜 두었으면 기록도 켠 채로 시작
    var logOn: Bool {
        let d = UserDefaults.standard
        return d.object(forKey: Self.logKey) as? Bool ?? (d.object(forKey: Self.key) as? Bool ?? true)
    }

    func setLog(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.logKey)
        DriveLog.shared.log("TITA 기록 " + (on ? "켬" : "끔"))
    }

    /// 앱이 켜질 때 부름
    func resume() { q.async { self.start() } }

    private func start() {
        if cm == nil { cm = CBCentralManager(delegate: self, queue: q); return }
        if cm?.state == .poweredOn { scan() }
    }

    private func scan() {
        guard let cm, !cm.isScanning else { return }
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
        let now = Date()

        // 받은 묶음의 앞 2바이트(회사 번호)를 켤 때마다 한 번 남김 — v1.0.7은 54 E7만 풀어서 실제 차에서 한 번도 안 풀렸음
        if !idLogged {
            idLogged = true
            DriveLog.shared.log("TITA 회사 번호 " + String(format: "%02X %02X", b[0], b[1]) + ", 이름 " + (name.isEmpty ? "-" : name))
        }

        // 1) 해석: 위에서 TITA로 본 신호 중 24바이트 묶음 전부 (기록 'TITA ..' 줄과 같은 묶음, 6바이트 묶음 등은 뜻 모름)
        if b.count >= 26, let f = TitaFrame.decode(Array(b[2..<26])) {
            if f.gear != nil { lock.lock(); _gearAt = now; lock.unlock() }
            // 같은 값이면 0.5초에 한 번만, 바뀌면 바로 넘김
            if f != sent || now.timeIntervalSince(sentAt) >= 0.5 {
                sent = f; sentAt = now
                DispatchQueue.main.async { self.onFrame?(f) }
            }
        }

        // 2) 해석용 기록 (설정 'TITA 신호 기록'이 켜져 있을 때만)
        guard logOn else { return }
        let kind = b[2]
        if let (d, t) = last[kind], d == m || now.timeIntervalSince(t) < 0.3 { return }
        last[kind] = (m, now)
        seen += 1
        let hex = b.dropFirst(2).map { String(format: "%02X", $0) }.joined(separator: " ")
        DriveLog.shared.log("TITA \(hex) (\(rssi)dBm)")
    }
}
