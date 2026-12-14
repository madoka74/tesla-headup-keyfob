import Foundation
import CoreBluetooth
import Teslable

enum LinkState: Equatable {
    case off          // 앱이 화면 밖이거나 블루투스 꺼짐
    case noVIN        // 설정에 VIN 없음
    case searching    // 차를 찾는 중
    case connecting   // 연결·세션 준비 중
    case unpaired     // 연결은 됐지만 이 아이폰 키가 차에 등록되지 않음
    case connected    // 명령·상태 읽기 가능
}

/// Go 쪽(Teslable)이 차로 보낼 묶음을 넘겨주는 통로
final class BLETransport: NSObject, TeslableTransportProtocol {
    weak var link: TeslaLink?
    /// 이 통로가 만들어진 블루투스 연결 — 끊긴 뒤 남은 예전 세션이 새 연결에 쓰거나 새 연결을 끊지 않게
    weak var peripheral: CBPeripheral?
    func write(_ frame: Data?) throws {
        guard let f = frame, let l = link, l.isCurrent(self) else {
            throw NSError(domain: "ble", code: 1, userInfo: [NSLocalizedDescriptionKey: "연결 없음"])
        }
        l.enqueueWrite(f, from: self)
    }
    func close() { link?.transportClosed(self) }
}

/// 차와의 블루투스 연결 + 상태 읽기 반복 + 명령
final class TeslaLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let serviceUUID = CBUUID(string: "00000211-b2d1-43f0-9b88-960cebf8b91e")
    static let toCarUUID = CBUUID(string: "00000212-b2d1-43f0-9b88-960cebf8b91e")
    static let fromCarUUID = CBUUID(string: "00000213-b2d1-43f0-9b88-960cebf8b91e")

    weak var store: CarStore?

    private let q = DispatchQueue(label: "tesla.ble")
    private let pollQ = DispatchQueue(label: "tesla.poll")
    private let cmdQ = DispatchQueue(label: "tesla.cmd")
    private var cm: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var toCar: CBCharacteristic?
    private var pending: [Data] = []
    private var writing = false
    private var transport: BLETransport?

    // 여러 스레드에서 읽는 값
    private let lock = NSLock()
    private var _client: TeslableClient?
    private var _gen = 0
    private var _refresh = false
    private var _ready = false        // 보안 세션까지 준비됨 (명령 가능)
    private var _asleep = false       // 차가 잠듦 (문 상태 읽기에서 앎)

    private var vin = ""
    private var localName = ""
    private var wanted = false
    private var known: CBPeripheral?      // 한 번 찾은 차 — 끊기면 다시 찾지 않고 바로 연결
    private var cancelling = Set<ObjectIdentifier>()   // 앱이 일부러 끊은 연결 — 그 끊김 알림은 '끊김'으로 보지 않음
    private var _fastUntil = Date.distantPast   // 명령 직후 잠깐 상태를 더 자주 읽음

    override init() {
        super.init()
        cm = CBCentralManager(delegate: self, queue: q)
    }

    // MARK: 켜기·끄기

    func start(vin newVIN: String) {
        q.async {
            let v = newVIN.trimmingCharacters(in: .whitespaces).uppercased()
            if v != self.vin { self.teardown(); self.vin = v; self.localName = v.isEmpty ? "" : TeslableLocalName(v) }
            self.wanted = true
            if self.vin.count != 17 { self.setState(.noVIN); return }
            self.kick()
        }
    }

    func stop() {
        q.async {
            self.wanted = false
            self.teardown()
            self.setState(.off)
        }
    }

    private func kick() {
        guard wanted, vin.count == 17, cm.state == .poweredOn, peripheral == nil else {
            if cm.state != .poweredOn && cm.state != .unknown && cm.state != .resetting { setState(.off) }
            return
        }
        // 이미 아는 차면 찾기(스캔) 없이 바로 연결 요청 — 범위 안에 있으면 곧바로 붙음
        if let k = known {
            peripheral = k
            k.delegate = self
            setState(.connecting)
            cm.connect(k, options: nil)
            // 6초 안에 안 붙으면 찾기부터 다시
            let p = k
            q.asyncAfter(deadline: .now() + 6) {
                if self.peripheral === p, self.toCar == nil, p.state != .connected {
                    DriveLog.shared.log("블루투스: 바로 연결 6초 실패 → 다시 찾기")
                    self.cancelling.insert(ObjectIdentifier(p))
                    self.cm.cancelPeripheralConnection(p)
                    self.peripheral = nil; self.known = nil
                    self.kick()
                }
            }
            return
        }
        setState(.searching)
        cm.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    /// cancel: 아직 붙어 있는 연결을 앱이 끊을 때 true (이미 끊긴 뒤 정리만 할 땐 false)
    private func teardown(cancel: Bool = true) {
        if cm.isScanning { cm.stopScan() }
        lock.lock(); _gen += 1; let c = _client; _client = nil; _ready = false; lock.unlock()
        if let c { DispatchQueue.global(qos: .utility).async { c.disconnect() } }   // 예전 세션 정리는 따로 (새 세션을 막지 않게)
        if cancel, let p = peripheral, p.state != .disconnected {
            cancelling.insert(ObjectIdentifier(p))
            cm.cancelPeripheralConnection(p)
        }
        peripheral = nil
        toCar = nil
        pending.removeAll()
        writing = false
        transport = nil
        tlock.lock(); _transport = nil; tlock.unlock()
        lastRx = nil
    }

    /// 지금 쓰는 통로인지 (예전 세션의 통로면 거짓)
    private let tlock = NSLock()
    private weak var _transport: BLETransport?
    func isCurrent(_ t: BLETransport) -> Bool { tlock.lock(); defer { tlock.unlock() }; return _transport === t }

    /// Go 쪽이 통로를 닫을 때 — 지금 쓰는 통로일 때만 연결을 다시 맺음.
    /// (예전엔 끊긴 뒤 늦게 정리되는 예전 세션이 '지금 연결'을 끊어, 다시 붙자마자 또 끊기는 일이 반복됐음)
    func transportClosed(_ t: BLETransport) {
        q.async {
            guard self.isCurrent(t), t.peripheral === self.peripheral, self.peripheral != nil else { return }
            self.reconnect("세션이 연결을 닫음")
        }
    }

    private func setState(_ s: LinkState) {
        DispatchQueue.main.async { self.store?.linkChanged(s) }
    }

    private func client() -> TeslableClient? { lock.lock(); defer { lock.unlock() }; return _client }
    private func isCurrent(_ g: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return g == _gen && _client != nil }

    // MARK: 블루투스

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { kick() } else { teardown(); setState(.off) }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi RSSI: NSNumber) {
        let name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        guard !localName.isEmpty, name == localName, peripheral == nil else { return }
        central.stopScan()
        peripheral = p
        known = p
        p.delegate = self
        setState(.connecting)
        central.connect(p, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([Self.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if cancelling.remove(ObjectIdentifier(p)) != nil { return }
        guard p === peripheral else { return }
        retryLater("연결 실패: " + (error.map { "\(($0 as NSError).code) \($0.localizedDescription)" } ?? "-"))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        // 앱이 일부러 끊은 것의 알림이면 무시 (예전엔 이걸 새 끊김으로 보고 방금 다시 붙인 연결까지 끊어 40초 넘게 못 붙은 적이 있음)
        if cancelling.remove(ObjectIdentifier(p)) != nil { return }
        guard p === peripheral else { return }      // 지금 쓰는 연결이 아니면 무시
        retryLater("끊김: " + (error.map { "\(($0 as NSError).code) \($0.localizedDescription)" } ?? "이유 없음") + (rssi.map { " (마지막 신호 \($0)dBm)" } ?? ""))
    }

    /// 끊기면 바로 다시 (아는 차는 스캔 없이 연결 요청)
    private func retryLater(_ why: String = "") {
        DriveLog.shared.log("블루투스 " + why)
        teardown(cancel: false)
        guard wanted else { return }
        setState(.connecting)
        q.asyncAfter(deadline: .now() + 0.3) { self.kick() }
    }

    /// 붙어 있지만 쓸 수 없는 연결: 앱이 끊고 다시
    private func reconnect(_ why: String) {
        DriveLog.shared.log("블루투스 다시 연결: " + why)
        teardown(cancel: true)
        guard wanted else { return }
        setState(.connecting)
        q.asyncAfter(deadline: .now() + 0.5) { self.kick() }
    }

    /// 차에서 받은 마지막 시각 (q에서만)
    private var lastRx: Date?
    private var rssiAt = Date.distantPast
    /// 붙어 있는데 차가 15초 넘게 아무것도 안 보내면 (요청 하나에 답이 없을 수는 있음 — 그걸로 끊지 않게. v0.9.2는 8초라 오히려 끊었음)(1초에 몇 번씩 묻고 있으므로 정상이면 계속 옴) 바로 다시 연결.
    /// iOS가 끊김을 알아차릴 때까지(20~30초) 기다리지 않음 — 그동안 음악·위치가 멈춰 있었음
    private func watch(gen g: Int) {
        q.asyncAfter(deadline: .now() + 1) {
            self.lock.lock(); let cur = g == self._gen; self.lock.unlock()
            guard cur, let p = self.peripheral else { return }
            if Date().timeIntervalSince(self.rssiAt) > 20 { self.rssiAt = Date(); p.readRSSI() }
            if let r = self.lastRx, Date().timeIntervalSince(r) > 15 {
                self.reconnect(String(format: "차 응답 %.0f초 없음 (신호 %@)", Date().timeIntervalSince(r), self.rssi.map { "\($0)dBm" } ?? "-"))
                return
            }
            self.watch(gen: g)
        }
    }
    private var rssi: Int?
    func peripheral(_ p: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard error == nil else { return }
        let v = RSSI.intValue
        if rssi.map({ abs($0 - v) >= 8 }) ?? true || v < -85 { DriveLog.shared.log("블루투스 신호 \(v)dBm") }
        rssi = v
    }

    /// 명령 직후: 상태를 12초 동안 더 자주 읽어 화면이 빨리 따라오게
    func boostPolling() {}   // v1.0.4: 명령 뒤 읽기 간격은 세션 스레드가 정함 (몰아서 묻지 않음)

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == Self.serviceUUID }) else { reconnect("서비스 없음"); return }
        p.discoverCharacteristics([Self.toCarUUID, Self.fromCarUUID], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let cs = s.characteristics,
              let tx = cs.first(where: { $0.uuid == Self.toCarUUID }),
              let rx = cs.first(where: { $0.uuid == Self.fromCarUUID }) else { reconnect("특성 없음"); return }
        toCar = tx
        p.setNotifyValue(true, for: rx)
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == Self.fromCarUUID, c.isNotifying, error == nil else { reconnect("알림 켜기 실패"); return }
        let t = BLETransport()
        t.link = self
        t.peripheral = p
        transport = t
        tlock.lock(); _transport = t; tlock.unlock()
        let v = vin
        lock.lock(); _gen += 1; let g = _gen; lock.unlock()
        // 세션마다 따로 돌림 — 예전 세션이 응답을 기다리며 막혀 있어도 새 세션이 바로 시작되게
        Thread.detachNewThread {
            var err: NSError?
            guard let c = TeslableNewClient(v, KeyStore.privateScalar(), t, &err) else {
                self.q.async { self.reconnect("세션 만들기 실패") }
                return
            }
            self.lock.lock()
            let ok = g == self._gen
            if ok { self._client = c }
            self.lock.unlock()
            if ok { self.session(gen: g, client: c) } else { c.disconnect() }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == Self.fromCarUUID, p === peripheral, let d = c.value else { return }
        lastRx = Date()
        client()?.feed(d)
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        writing = false
        if let error {
            // 묶음 중간에서 쓰기가 실패하면 차는 반쪽 묶음을 받은 상태 → 차가 받는 쪽을 비울 때까지(1초) 쉬었다 다시
            // (바로 이어 쓰면 다음 요청들이 그 반쪽 뒤에 붙어 차가 한동안 아무 요청도 못 알아들음)
            DriveLog.shared.log("블루투스 쓰기 오류: \((error as NSError).code) \(error.localizedDescription)")
            pending.removeAll()
            writePauseUntil = Date().addingTimeInterval(1.2)
            q.asyncAfter(deadline: .now() + 1.25) { self.pump() }
            return
        }
        pump()
    }
    private var writePauseUntil = Date.distantPast

    /// 길이 머리가 붙은 묶음을 연결 MTU 크기로 잘라 순서대로 씀
    func enqueueWrite(_ frame: Data, from t: BLETransport) {
        q.async {
            guard let p = self.peripheral, self.isCurrent(t), t.peripheral === p else { return }
            let mtu = max(20, p.maximumWriteValueLength(for: .withoutResponse))
            var i = frame.startIndex
            while i < frame.endIndex {
                let j = min(frame.endIndex, i + mtu)
                self.pending.append(frame.subdata(in: i..<j))
                i = j
            }
            self.pump()
        }
    }

    private func pump() {
        guard !writing, Date() >= writePauseUntil, let p = peripheral, let t = toCar, !pending.isEmpty else { return }
        writing = true
        p.writeValue(pending.removeFirst(), for: t, type: .withResponse)
    }

    // MARK: 세션 + 요청 순서 정하기 (세션 스레드 하나에서 모두)
    //
    // v1.0.4: 차에 보내는 요청을 이 스레드 하나가 '한 번에 하나씩'만 보냄.
    // v1.0.3은 문 상태 읽기·인포테인먼트 읽기·명령을 따로 동시에 보냈고, 명령 직후엔 0.4초마다 더 물었음
    // → 실차 기록에서 명령 직후마다 차가 아무 답도 못 하는 상태(시간 초과 연속, 블루투스 끊김)가 됨.
    // 이제: 명령이 맨 먼저 → 명령 뒤 1초는 아무것도 안 물음(차가 문을 움직이는 중) → 문 상태 → 기어 → 나머지 하나.
    // 시간 초과가 나면 쉬었다(0.5~2초) 다음 요청.

    private func session(gen g: Int, client c: TeslableClient) {
        // 1) 보안 장치 세션. '키 미등록'은 차가 실제로 거절했을 때만 (시간 초과는 연결 중으로 둠)
        var paired = false, refusals = 0
        while isCurrent(g) {
            do { try c.startSecurity(); paired = true; break } catch {
                let m = error.localizedDescription.lowercased()
                let timeout = m.contains("deadline") || m.contains("timeout") || m.contains("not connected")
                if !timeout { refusals += 1 }
                DriveLog.shared.log("보안 세션 실패: \(error.localizedDescription)")
                if refusals >= 2 { setState(.unpaired) }
                Thread.sleep(forTimeInterval: timeout ? 1 : 4)
            }
        }
        guard paired, isCurrent(g) else { return }
        lock.lock(); _ready = true; lock.unlock()
        setState(.connected)
        q.async { self.lastRx = Date(); self.watch(gen: g) }

        var info = false, infoFails = 0, asleep = false
        var tInfo = Date.distantPast, tBody = Date.distantPast, tDrive = Date.distantPast
        var tLoc = Date.distantPast, tMedia = Date.distantPast, tCabin = Date.distantPast, tTire = Date.distantPast
        var tCharge = Date.distantPast
        var lastCmd = Date.distantPast, notBefore = Date.distantPast, misses = 0

        /// 요청 하나 보내고 걸린 시간·성공 여부로 다음 요청 간격을 정함
        func ask(_ name: String, limit: Double, _ f: () -> String) -> [String: Any]? {
            let t0 = Date(); let r = f(); let dt = Date().timeIntervalSince(t0)
            let j = Self.json(r)
            let ok = j != nil && j?["err"] == nil
            if dt > limit * 0.9 && !ok {
                misses += 1
                DriveLog.shared.log(String(format: "블루투스 답 없음: %@ %.1f초 (연속 %d)", name, dt, misses))
                notBefore = Date().addingTimeInterval(misses >= 3 ? 2 : 0.5)
            } else {
                if dt > 1.5 { DriveLog.shared.log(String(format: "블루투스 느림: %@ %.1f초", name, dt)) }
                if ok { misses = 0 }
            }
            return ok ? j : nil
        }
        func readBody() -> [String: Any]? {
            tBody = Date()
            guard let j = ask("문 상태", limit: 2, { c.bodyStatus() }) else { return nil }
            asleep = (j["asleep"] as? Bool) ?? false
            DispatchQueue.main.async { self.store?.applyBody(j) }
            return j
        }

        while isCurrent(g) {
            // 1) 명령이 있으면 맨 먼저
            if let cmd = takeCommand() {
                run(cmd, c, readBody)
                lastCmd = Date()
                continue
            }
            let now = Date()
            // 명령 바로 뒤 1초, 시간 초과 뒤 잠깐은 쉼
            if now.timeIntervalSince(lastCmd) < 1 || now < notBefore { Thread.sleep(forTimeInterval: 0.05); continue }
            let afterCmd = now.timeIntervalSince(lastCmd) < 10
            // 2) 문·잠금 (1.5초마다, 명령 뒤 10초 동안은 0.8초마다)
            if now.timeIntervalSince(tBody) >= (afterCmd ? 0.8 : 1.5) { _ = readBody(); continue }
            // 3) 인포테인먼트 세션
            if !info {
                if !asleep && now.timeIntervalSince(tInfo) >= 8 {
                    tInfo = now
                    let t0 = Date()
                    info = (try? c.startInfotainment()) != nil
                    let dt = Date().timeIntervalSince(t0)
                    if !info { DriveLog.shared.log(String(format: "인포테인먼트 세션 실패 %.1f초", dt)); notBefore = Date().addingTimeInterval(1) }
                    else { tTire = .distantPast; tMedia = .distantPast }
                    continue
                }
                Thread.sleep(forTimeInterval: 0.05); continue
            }
            // 4) 기어·속도 (1초마다, TITA에서 기어를 받는 동안은 5초마다 — 차에 덜 묻기. 세션이 살아 있는지 보는 용도로는 남김)
            if now.timeIntervalSince(tDrive) >= (TitaSniffer.shared.isLive ? 5 : 1) {
                tDrive = now
                if let j = ask("기어·속도", limit: 2, { c.drive() }) {
                    infoFails = 0
                    let k = (j["kmh"] as? Double) ?? -1
                    let sh = (j["shift"] as? String) ?? ""
                    DispatchQueue.main.async { self.store?.applyDrive(kmh: k, shift: sh) }
                } else { infoFails += 1 }
                if infoFails >= 5 { info = false; infoFails = 0 }   // 차가 잠들었거나 세션이 끊김 → 다시 열기
                continue
            }
            // 5) 나머지는 한 번에 하나만 (그 사이 문·기어가 다시 차례를 받음)
            if now.timeIntervalSince(tLoc) >= 3 {
                tLoc = now
                if let j = ask("위치", limit: 3, { c.location() }) { DispatchQueue.main.async { self.store?.applyCarLocation(j) } }
                continue
            }
            if now.timeIntervalSince(tMedia) >= 3 {
                tMedia = now
                if let j = ask("음악", limit: 3, { c.media() }) { DispatchQueue.main.async { self.store?.applyMedia(j) } }
                continue
            }
            if now.timeIntervalSince(tCabin) >= (afterCmd ? 2 : 6) {
                tCabin = now
                if let j = ask("실내", limit: 6, { c.cabin() }) { DispatchQueue.main.async { self.store?.applyCabin(j) } }
                continue
            }
            // 배터리 %·주행 가능 거리 (TITA 대조용 기록, 30초마다 — 천천히 변하므로 자주 묻지 않음)
            if now.timeIntervalSince(tCharge) >= 30 {
                tCharge = now
                if let j = ask("배터리", limit: 4, { c.charge() }) { DispatchQueue.main.async { self.store?.applyCharge(j) } }
                continue
            }
            if now.timeIntervalSince(tTire) >= 60 {
                tTire = now
                if let j = ask("공기압", limit: 4, { c.tirePressure() }) { DispatchQueue.main.async { self.store?.applyTires(j) } }
                continue
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    // MARK: 명령 줄 (세션 스레드가 하나씩 꺼내 보냄)

    private final class Command {
        let name: String, tries: Int, at = Date()
        let check: (([String: Any]) -> Bool)?       // 답이 없을 때 문 상태로 '이미 됐는지' 확인
        let done: ((Bool) -> Void)?
        let body: (TeslableClient) throws -> Void
        var started = false
        init(_ n: String, _ t: Int, _ ck: (([String: Any]) -> Bool)?, _ d: ((Bool) -> Void)?, _ b: @escaping (TeslableClient) throws -> Void) {
            name = n; tries = t; check = ck; done = d; body = b
        }
    }
    private var _cmds: [Command] = []

    private func takeCommand() -> Command? {
        lock.lock(); defer { lock.unlock() }
        guard !_cmds.isEmpty else { return nil }
        let c = _cmds.removeFirst(); c.started = true
        return c
    }

    private func run(_ cmd: Command, _ c: TeslableClient, _ readBody: () -> [String: Any]?) {
        let t0 = Date()
        var err: Error?
        for attempt in 0..<cmd.tries {
            do { try cmd.body(c); err = nil; break } catch {
                err = error
                DriveLog.shared.log("명령 \(cmd.name) 시도 \(attempt + 1) 오류: \(error.localizedDescription)")
                if error.localizedDescription.contains("거절") || error.localizedDescription.contains("not connected") { break }
                // 답만 빠지고 실제론 됐을 수 있음 → 문 상태로 확인
                if let ck = cmd.check {
                    Thread.sleep(forTimeInterval: 0.8)
                    if let j = readBody(), ck(j) { err = nil; DriveLog.shared.log("명령 \(cmd.name): 답은 없었지만 문 상태로 확인됨"); break }
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        if let err { DispatchQueue.main.async { self.store?.commandFailed("\(cmd.name): \(err.localizedDescription)"); cmd.done?(false) } }
        else { DriveLog.shared.log(String(format: "명령 %@ 보냄 (%.1f초, 기다림 %.1f초)", cmd.name, Date().timeIntervalSince(t0), t0.timeIntervalSince(cmd.at))); DispatchQueue.main.async { cmd.done?(true) } }
    }

    /// 명령을 줄에 넣음. 12초 안에 보내기 시작하지 못하면(연결 안 됨) 실패로 알림
    private func command(_ name: String, tries: Int = 1, check: (([String: Any]) -> Bool)? = nil, done: ((Bool) -> Void)? = nil, _ body: @escaping (TeslableClient) throws -> Void) {
        let cmd = Command(name, tries, check, done, body)
        lock.lock()
        // 같은 명령이 이미 줄에 있으면 또 넣지 않음 (여러 번 눌러도 한 번)
        let dup = _cmds.contains { $0.name == name }
        if !dup { _cmds.append(cmd) }
        lock.unlock()
        if dup { return }
        cmdQ.asyncAfter(deadline: .now() + 12) {
            self.lock.lock()
            let waiting = !cmd.started
            if waiting { self._cmds.removeAll { $0 === cmd } }
            self.lock.unlock()
            if waiting { DispatchQueue.main.async { self.store?.commandFailed("\(name): 12초 안에 연결 안 됨"); done?(false) } }
        }
    }

    private static func json(_ s: String) -> [String: Any]? {
        guard let d = s.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// locked: 앱이 아는 잠금 상태 (true 잠김, false 풀림, nil 모름)
    func openDoor(_ i: Int, locked: Bool?) {
        command("문\(i)", tries: 2, check: { j in ((j["doors"] as? [Int])?[safe: i]).map { [1, 2, 5].contains($0) } ?? false }) {
            try $0.openDoor(i, locked: locked.map { $0 ? 1 : 0 } ?? -1)
        }
    }
    func openFrunk() { command("프렁크", tries: 2, check: { j in ((j["frunk"] as? Int)).map { [1, 2, 5].contains($0) } ?? false }) { try $0.openFrunk() } }
    func toggleTrunk() { command("트렁크", tries: 1) { try $0.toggleTrunk() } }
    func toggleMedia(done: ((Bool) -> Void)? = nil) { command("음악", done: done) { try $0.toggleMedia() } }
    func ventWindows(done: ((Bool) -> Void)? = nil) { command("창문 환기", done: done) { try $0.ventWindows() } }
    func closeWindows(done: ((Bool) -> Void)? = nil) { command("창문 닫기", done: done) { try $0.closeWindows() } }
    /// 창문 버튼 (v1.0.14): 누른 순간 차에 창문 상태를 다시 물어 하나라도 열려 있으면 모두 닫고, 모두 닫혀 있으면 환기.
    /// done(nil) = 실패, 아니면 "close …" / "vent …" (고른 동작과 그때 창문 4장)
    func toggleWindows(hint: Bool?, done: @escaping (String?) -> Void) {
        final class Box { var r = "" }
        let b = Box()
        command("창문", done: { ok in done(ok ? b.r : nil) }) { c in
            var err: NSError?
            b.r = c.toggleWindows(hint.map { $0 ? 1 : 0 } ?? -1, error: &err)   // gomobile: 문자열+오류는 NSErrorPointer로 옴
            if let err { throw err }
        }
    }
    func setKeeper(_ m: Int, done: ((Bool) -> Void)? = nil) { command("공조 유지 모드", done: done) { try $0.setKeeper(m) } }
    func setLocked(_ l: Bool, done: ((Bool) -> Void)? = nil) { command(l ? "잠금" : "잠금 해제", done: done) { try $0.setLocked(l) } }
    func setChargePort(_ o: Bool, done: ((Bool) -> Void)? = nil) { command("충전 포트", done: done) { try $0.setChargePort(o) } }
    func setClimate(_ on: Bool, done: ((Bool) -> Void)? = nil) { command("공조", done: done) { try $0.setClimate(on) } }
    func setBioweapon(_ on: Bool, done: ((Bool) -> Void)? = nil) { command("생화학 방어", done: done) { try $0.setBioweapon(on) } }
    func setSentry(_ on: Bool, done: ((Bool) -> Void)? = nil) { command("센트리", done: done) { try $0.setSentry(on) } }
    func mediaNext(done: ((Bool) -> Void)? = nil) { command("다음 곡", done: done) { try $0.mediaNext() } }
    func mediaPrev(done: ((Bool) -> Void)? = nil) { command("이전 곡", done: done) { try $0.mediaPrev() } }

    func requestKey(done: @escaping (Bool) -> Void) {
        cmdQ.async {
            var ok = false
            if let c = self.client() { ok = (try? c.sendAddKeyRequest()) != nil }   // 키 등록은 세션 전이라 줄 밖에서
            DispatchQueue.main.async { done(ok) }
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
