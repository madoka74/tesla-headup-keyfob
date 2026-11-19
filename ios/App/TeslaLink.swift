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
    func write(_ frame: Data?) throws {
        guard let f = frame, let l = link else {
            throw NSError(domain: "ble", code: 1, userInfo: [NSLocalizedDescriptionKey: "연결 없음"])
        }
        l.enqueueWrite(f)
    }
    func close() { link?.dropConnection() }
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

    private var vin = ""
    private var localName = ""
    private var wanted = false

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
        setState(.searching)
        cm.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func teardown() {
        if cm.isScanning { cm.stopScan() }
        lock.lock(); _gen += 1; let c = _client; _client = nil; lock.unlock()
        if let c { pollQ.async { c.disconnect() } }
        if let p = peripheral { cm.cancelPeripheralConnection(p) }
        peripheral = nil
        toCar = nil
        pending.removeAll()
        writing = false
        transport = nil
    }

    /// Go 쪽이 연결을 닫을 때
    func dropConnection() {
        q.async { if let p = self.peripheral { self.cm.cancelPeripheralConnection(p) } }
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
        p.delegate = self
        setState(.connecting)
        central.connect(p, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([Self.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        retryLater()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        retryLater()
    }

    private func retryLater() {
        teardown()
        guard wanted else { return }
        setState(.searching)
        q.asyncAfter(deadline: .now() + 2) { self.kick() }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == Self.serviceUUID }) else { retryLater(); return }
        p.discoverCharacteristics([Self.toCarUUID, Self.fromCarUUID], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let cs = s.characteristics,
              let tx = cs.first(where: { $0.uuid == Self.toCarUUID }),
              let rx = cs.first(where: { $0.uuid == Self.fromCarUUID }) else { retryLater(); return }
        toCar = tx
        p.setNotifyValue(true, for: rx)
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == Self.fromCarUUID, c.isNotifying, error == nil else { retryLater(); return }
        let t = BLETransport()
        t.link = self
        transport = t
        let v = vin
        lock.lock(); _gen += 1; let g = _gen; lock.unlock()
        pollQ.async {
            var err: NSError?
            guard let c = TeslableNewClient(v, KeyStore.privateScalar(), t, &err) else {
                self.q.async { self.retryLater() }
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
        guard c.uuid == Self.fromCarUUID, let d = c.value else { return }
        client()?.feed(d)
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        writing = false
        if error != nil { pending.removeAll() }
        pump()
    }

    /// 길이 머리가 붙은 묶음을 연결 MTU 크기로 잘라 순서대로 씀
    func enqueueWrite(_ frame: Data) {
        q.async {
            guard let p = self.peripheral else { return }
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
        guard !writing, let p = peripheral, let t = toCar, !pending.isEmpty else { return }
        writing = true
        p.writeValue(pending.removeFirst(), for: t, type: .withResponse)
    }

    // MARK: 세션 + 상태 읽기 반복 (pollQ에서 실행)

    private func session(gen g: Int, client c: TeslableClient) {
        // 1) 보안 장치 세션 — 실패하면 키가 아직 등록되지 않은 것
        var paired = false
        while isCurrent(g) {
            do { try c.startSecurity(); paired = true; break } catch {
                setState(.unpaired)
                Thread.sleep(forTimeInterval: 4)
            }
        }
        guard paired, isCurrent(g) else { return }
        setState(.connected)

        var info = false, infoFails = 0, asleep = false
        var tBody = Date.distantPast, tInfo = Date.distantPast, tMedia = Date.distantPast, tTire = Date.distantPast, tDrive = Date.distantPast
        while isCurrent(g) {
            let now = Date()
            lock.lock(); let refresh = _refresh; _refresh = false; lock.unlock()
            if refresh || now.timeIntervalSince(tBody) >= 1.5 {
                tBody = now
                if let j = Self.json(c.bodyStatus()), j["err"] == nil {
                    asleep = (j["asleep"] as? Bool) ?? false
                    DispatchQueue.main.async { self.store?.applyBody(j) }
                }
            }
            if !info && !asleep && now.timeIntervalSince(tInfo) >= 8 {
                tInfo = now
                info = (try? c.startInfotainment()) != nil
                if info { tTire = .distantPast; tMedia = .distantPast }
            }
            if info {
                if now.timeIntervalSince(tDrive) >= 1 {
                    tDrive = now
                    if let j = Self.json(c.drive()), j["err"] == nil {
                        infoFails = 0
                        let k = (j["kmh"] as? Double) ?? -1
                        let sh = (j["shift"] as? String) ?? ""
                        DispatchQueue.main.async { self.store?.applyDrive(kmh: k, shift: sh) }
                    } else { infoFails += 1 }
                }
                if now.timeIntervalSince(tMedia) >= 3 {
                    tMedia = now
                    if let j = Self.json(c.media()), j["err"] == nil {
                        DispatchQueue.main.async { self.store?.applyMedia(j) }
                    }
                }
                if now.timeIntervalSince(tTire) >= 60 {   // 공기압은 1분에 한 번
                    tTire = now
                    if let j = Self.json(c.tirePressure()), j["err"] == nil {
                        DispatchQueue.main.async { self.store?.applyTires(j) }
                    }
                }
                if infoFails >= 3 { info = false; infoFails = 0 }   // 차가 잠들었거나 세션이 끊김 → 다시 열기
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    private static func json(_ s: String) -> [String: Any]? {
        guard let d = s.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    // MARK: 명령 (cmdQ에서 실행, 상태 읽기와 따로)

    private func command(_ body: @escaping (TeslableClient) throws -> Void) {
        cmdQ.async {
            guard let c = self.client() else { return }
            do { try body(c) } catch {
                DispatchQueue.main.async { self.store?.commandFailed() }
            }
            self.lock.lock(); self._refresh = true; self.lock.unlock()
        }
    }

    /// 0 운전석, 1 조수석, 2 뒤 왼쪽, 3 뒤 오른쪽
    func openDoor(_ i: Int) { command { try $0.openDoor(i) } }
    func openFrunk() { command { try $0.openFrunk() } }
    func toggleTrunk() { command { try $0.toggleTrunk() } }

    func requestKey(done: @escaping (Bool) -> Void) {
        cmdQ.async {
            var ok = false
            if let c = self.client() { ok = (try? c.sendAddKeyRequest()) != nil }
            DispatchQueue.main.async { done(ok) }
        }
    }
}
