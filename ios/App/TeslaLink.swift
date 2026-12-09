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
    func boostPolling() { lock.lock(); _fastUntil = Date().addingTimeInterval(12); _refresh = true; lock.unlock() }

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
        lock.lock(); _ready = true; lock.unlock()
        setState(.connected)

        var info = false, infoFails = 0, asleep = false
        lock.lock(); _asleep = false; lock.unlock()
        q.async { self.lastRx = Date(); self.watch(gen: g) }
        // 오래 걸린 읽기는 기록 (블루투스가 끊기기 전에 응답이 느려지는지 보기 위해)
        func timed<T>(_ name: String, _ f: () -> T) -> T {
            let t0 = Date(); let r = f(); let dt = Date().timeIntervalSince(t0)
            if dt > 2 { DriveLog.shared.log(String(format: "블루투스 느림: %@ %.1f초", name, dt)) }
            return r
        }
        // 문·잠금(보안 장치)은 따로 읽음 — 인포테인먼트 요청 하나가 답 없이 2~4초 걸려도 문 상태는 계속 따라오게
        // (v1.0.2: 한 줄로 읽느라 시간 초과가 몇 개 겹치면 문 열림 표시가 15초 넘게 늦었음)
        Thread.detachNewThread { [weak self] in self?.bodyLoop(gen: g, client: c) }
        var tInfo = Date.distantPast, tMedia = Date.distantPast, tTire = Date.distantPast, tDrive = Date.distantPast
        var tCabin = Date.distantPast
        // 묶음 읽기(한 번에 여러 값)는 이 차가 답하지 않음(v0.9.3 기록: 매번 3초 시간 초과) → 한 번 확인되면 다시 시도하지 않음
        var combined = !UserDefaults.standard.bool(forKey: "combinedUnsupported"), combinedFails = 0, everCombined = false
        var tLoc = Date.distantPast
        while isCurrent(g) {
            let now = Date()
            lock.lock(); let refresh = _refresh; _refresh = false; let fast = now < _fastUntil; lock.unlock()
            if refresh { tMedia = .distantPast; tCabin = .distantPast }
            lock.lock(); asleep = _asleep; lock.unlock()
            if !info && !asleep && now.timeIntervalSince(tInfo) >= 8 {
                tInfo = now
                info = timed("인포테인먼트 세션") { (try? c.startInfotainment()) != nil }
                if !info { DriveLog.shared.log("인포테인먼트 세션 실패") }
                if info { tTire = .distantPast; tMedia = .distantPast }
            }
            if info {
                if now.timeIntervalSince(tDrive) >= 1 {
                    tDrive = now
                    // 기어·속도·위치(3초마다 음악·실내도)를 한 번에 물음 — 요청 수를 1/3로 줄임
                    let slow = now.timeIntervalSince(tMedia) >= 3 || (fast && now.timeIntervalSince(tCabin) >= 1)
                    if combined {
                        let j = Self.json(timed(slow ? "한 번에 읽기(전부)" : "한 번에 읽기") { c.snapshot(slow) })
                        if let j, j["err"] == nil, let d = j["drive"] as? [String: Any] {
                            infoFails = 0; combinedFails = 0
                            let k = (d["kmh"] as? Double) ?? -1
                            let sh = (d["shift"] as? String) ?? ""
                            DispatchQueue.main.async { self.store?.applyDrive(kmh: k, shift: sh) }
                            if let l = j["loc"] as? [String: Any] { DispatchQueue.main.async { self.store?.applyCarLocation(l) } }
                            if slow {
                                tMedia = now; tCabin = now
                                if let m = j["media"] as? [String: Any] { DispatchQueue.main.async { self.store?.applyMedia(m) } }
                                if let cb = j["cabin"] as? [String: Any] { DispatchQueue.main.async { self.store?.applyCabin(cb) } }
                            }
                        } else {
                            infoFails += 1; combinedFails += 1
                            if let e = j?["err"] as? String { DriveLog.shared.log("한 번에 읽기 실패: \(e)") }
                            // 기어 값조차 안 오면(차가 묶음 요청을 못 알아들으면) 이번 연결 동안은 나눠 읽기
                            if combinedFails >= 3 && !everCombined {
                                combined = false; DriveLog.shared.log("묶음 읽기 안 됨 → 나눠 읽기 (다음부터 바로)")
                                UserDefaults.standard.set(true, forKey: "combinedUnsupported")
                            }
                        }
                        if combinedFails == 0 { everCombined = true }
                    } else {
                        if let j = Self.json(timed("기어·속도") { c.drive() }), j["err"] == nil {
                            infoFails = 0
                            let k = (j["kmh"] as? Double) ?? -1
                            let sh = (j["shift"] as? String) ?? ""
                            DispatchQueue.main.async { self.store?.applyDrive(kmh: k, shift: sh) }
                        } else { infoFails += 1 }
                        // 차 위치는 3초마다 (과속 안내는 휴대폰 GPS가 주; 요청을 줄여 차가 답을 빠뜨리는 일을 줄임)
                        if now.timeIntervalSince(tLoc) >= 3 {
                            tLoc = now
                            if let j = Self.json(timed("위치") { c.location() }), j["err"] == nil {
                                DispatchQueue.main.async { self.store?.applyCarLocation(j) }
                            }
                        }
                        if now.timeIntervalSince(tMedia) >= 3 {
                            tMedia = now
                            if let j = Self.json(timed("음악") { c.media() }), j["err"] == nil {
                                DispatchQueue.main.async { self.store?.applyMedia(j) }
                            }
                        }
                        if now.timeIntervalSince(tCabin) >= (fast ? 1 : 6) {
                            tCabin = now
                            if let j = Self.json(timed("실내") { c.cabin() }), j["err"] == nil {
                                DispatchQueue.main.async { self.store?.applyCabin(j) }
                            }
                        }
                    }
                }
                if now.timeIntervalSince(tTire) >= 60 {   // 공기압은 1분에 한 번
                    tTire = now
                    if let j = Self.json(timed("공기압") { c.tirePressure() }), j["err"] == nil {
                        DispatchQueue.main.async { self.store?.applyTires(j) }
                    }
                }
                if infoFails >= 5 { info = false; infoFails = 0 }   // 차가 잠들었거나 세션이 끊김 → 다시 열기
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    /// 문·트렁크·잠금 상태 읽기 (1초마다, 명령 직후엔 0.4초마다). 답이 없으면 2초에 끊고 바로 다시 물음
    private func bodyLoop(gen g: Int, client c: TeslableClient) {
        var t = Date.distantPast
        while isCurrent(g) {
            lock.lock(); let fast = Date() < _fastUntil; lock.unlock()
            if Date().timeIntervalSince(t) >= (fast ? 0.4 : 1) {
                t = Date()
                let s = c.bodyStatus()
                let dt = Date().timeIntervalSince(t)
                if dt > 1.5 { DriveLog.shared.log(String(format: "블루투스 느림: 문 상태 %.1f초", dt)) }
                if let j = Self.json(s), j["err"] == nil {
                    let a = (j["asleep"] as? Bool) ?? false
                    lock.lock(); _asleep = a; lock.unlock()
                    DispatchQueue.main.async { self.store?.applyBody(j) }
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    private static func json(_ s: String) -> [String: Any]? {
        guard let d = s.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    // MARK: 명령 (cmdQ에서 실행, 상태 읽기와 따로)

    /// 명령: 연결·세션이 준비될 때까지 최대 12초 기다렸다 보냄.
    /// tries: 답이 없으면 바로(0.3초 뒤) 다시 보내는 횟수 — 문·프렁크 열기는 두 번 가도 같은 결과라 3번, 트렁크(열기·닫기 번갈아)는 1번.
    /// 한 번에 4초까지만 기다림 (v1.0.2: 답 하나가 빠지면 20초 동안 문이 안 열렸음)
    private func command(_ name: String, tries: Int = 2, done: ((Bool) -> Void)? = nil, _ body: @escaping (TeslableClient) throws -> Void) {
        cmdQ.async {
            let t0 = Date()
            let deadline = t0.addingTimeInterval(12)
            var c: TeslableClient?
            while Date() < deadline {
                self.lock.lock(); let ready = self._ready; let cl = self._client; self.lock.unlock()
                if ready, let cl { c = cl; break }
                Thread.sleep(forTimeInterval: 0.2)
            }
            guard let c else {
                DispatchQueue.main.async { self.store?.commandFailed("\(name): 12초 안에 연결 안 됨"); done?(false) }
                return
            }
            self.boostPolling()
            var err: Error?
            for attempt in 0..<tries {
                do { try body(c); err = nil; break } catch {
                    err = error
                    DriveLog.shared.log("명령 \(name) 시도 \(attempt + 1) 오류: \(error.localizedDescription)")
                    // 차가 '거절함'이면 다시 보내도 같음
                    if error.localizedDescription.contains("거절") { break }
                    Thread.sleep(forTimeInterval: 0.3)
                }
            }
            if let err { DispatchQueue.main.async { self.store?.commandFailed("\(name): \(err.localizedDescription)"); done?(false) } }
            else { DriveLog.shared.log(String(format: "명령 %@ 보냄 (%.1f초)", name, Date().timeIntervalSince(t0))); DispatchQueue.main.async { done?(true) } }
            self.boostPolling()
        }
    }

    /// locked: 앱이 아는 잠금 상태 (true 잠김, false 풀림, nil 모름)
    func openDoor(_ i: Int, locked: Bool?) { command("문\(i)", tries: 3) { try $0.openDoor(i, locked: locked.map { $0 ? 1 : 0 } ?? -1) } }
    func openFrunk() { command("프렁크", tries: 3) { try $0.openFrunk() } }
    func toggleTrunk() { command("트렁크", tries: 1) { try $0.toggleTrunk() } }
    func toggleMedia(done: ((Bool) -> Void)? = nil) { command("음악", done: done) { try $0.toggleMedia() } }
    func ventWindows(done: ((Bool) -> Void)? = nil) { command("창문 환기", done: done) { try $0.ventWindows() } }
    func closeWindows(done: ((Bool) -> Void)? = nil) { command("창문 닫기", done: done) { try $0.closeWindows() } }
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
            if let c = self.client() { ok = (try? c.sendAddKeyRequest()) != nil }
            DispatchQueue.main.async { done(ok) }
        }
    }
}
