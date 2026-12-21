import SwiftUI
import UIKit

/// 화면이 보는 차 상태 (항상 메인 스레드에서 바뀜)
final class CarStore: ObservableObject {
    // 연결
    @Published var link: LinkState = .off
    // 문: 0 운전석 1 조수석 2 뒤 왼쪽 3 뒤 오른쪽 / 값: 0 닫힘 1 열림 2 덜 닫힘 3 모름 5 여는 중 6 닫는 중
    @Published var doors: [Int] = [3, 3, 3, 3] { didSet { latchDriverOut() } }
    /// v1.0.20: P에서 운전석 문이 한 번 열리면(내리는 중) P를 벗어날 때까지 링 화면은 자켓 대신 차 안 버튼을 보여 줌
    @Published private(set) var driverOut = false
    @Published var trunk = 3
    @Published var frunk = 3
    @Published var pendingDoors: Set<Int> = []
    @Published var pendingTrunk = false
    @Published var bodyStale = false
    @Published var pendingFrunk = false
    // 공기압 (psi, 없으면 nil) FL FR RL RR
    @Published var tires: [Double?] = [nil, nil, nil, nil]
    // 음악
    @Published var title = ""
    @Published var artist = ""
    @Published var album = ""
    @Published var artwork: UIImage?
    @Published var mediaPlaying = false       // 차에서 지금 재생 중 (가로 화면은 이때만 자켓을 덮어 보여 줌)
    // 실내 (인포테인먼트가 깨어 있을 때만 값이 옴, 오래되면 모름 = nil)
    @Published var insideC: Double?
    @Published var outsideC: Double?
    @Published var windowsOpen: Bool?
    var winLine = ""                          // 창문 4장 기록 (바뀔 때만 남김)
    @Published var windows4: [Bool]?          // 창문 4장 열림 [운전석, 조수석, 운전석 뒤, 조수석 뒤] (왕눈이 옆바람, v1.0.21)
    @Published var keeper: String?            // off·on·dog·camp
    @Published var climateOn: Bool?
    @Published var bioOn: Bool?
    @Published var sentryOn: Bool?
    // 보안 장치 값 (차가 자도 옴)
    @Published var locked: Bool?
    @Published var portOpen: Bool?
    // 차 안 버튼 (설정에서 할당, 처음엔 모두 할당 없음)
    @Published var cabinSlots: [CabinAction] = CabinAction.loadSlots() {
        didSet { CabinAction.saveSlots(cabinSlots) }
    }
    @Published var pendingCabin: Set<CabinAction> = []
    var cabinTarget: [CabinAction: Bool] = [:]       // 보낸 명령이 끝났을 때 기대하는 '켜짐/열림' 값
    @Published var cabinOverride: [CabinAction: (on: Bool, until: Date)] = [:]   // 명령 직후 먼저 보여 주는 상태
    var cabinToken: [CabinAction: UUID] = [:]        // 마지막으로 누른 명령 (예전 명령의 시간 초과가 새 명령을 건드리지 않게)
    private var disconnectedAt: Date?
    var mediaAt = Date.distantPast, cabinAt = Date.distantPast, bodyAt = Date.distantPast
    // 속도·카메라
    @Published var speedKmh: Double?          // 지금 속도 (차 값 우선, 없으면 GPS)
    @Published var guide: GuideCard = .none   // 과속 안내 카드 (일반 카메라 / 구간단속)
    @Published var guideEstimated = false     // 위치 없이 추정 중(터널)
    @Published var speeding = false
    @Published var operable = false           // 문·트렁크·프렁크 버튼 활성
    // 카드
    @Published var showSettings = false
    // 설정
    @Published var vin: String = UserDefaults.standard.string(forKey: "vin") ?? ""
    /// 지금 보이는 페이지 (왼쪽 왕눈이, 오른쪽 링). 기어가 P로 바뀌면 링, P가 아닌 기어로 바뀌면 왕눈이로 저절로.
    /// 손으로 넘긴 페이지는 다음 기어 바뀜까지 그대로.
    @Published var page: Page = .ring {
        didSet { if page == .face && showSettings { showSettings = false } }
    }
    @Published private(set) var pageFromLeft = false   // 들어오는 페이지가 왼쪽에서 오는지 (손으로 민 방향을 따라감)
    /// 화면용 기어 (P·R·N·D, 모르면 빈 값)
    @Published private(set) var gear = "" { didSet { latchDriverOut() } }

    let tesla = TeslaLink()
    private let cameras = CameraWatcher()
    private var carKmh: Double?, carAt = Date.distantPast
    private var shift = ""
    private var shiftAt = Date.distantPast
    private var lastShift = "" {               // 마지막으로 알게 된 기어 (P/R/N/D)
        didSet { if lastShift != gear { gearChanged(from: gear, to: lastShift) } }
    }
    private var appStartAt = Date()
    private var notPlayingSince: Date?
    private var emptyTitleSince: Date?
    private var lastCarPlaying: Bool?
    private var tempAt = Date.distantPast
    private var lastShiftAt = Date.distantPast
    private var enableSince: Date?             // 켜질 조건이 처음 맞은 때 (1.5초 이어져야 켬)
    private var gpsKmh: Double?, gpsAt = Date.distantPast
    private var active = false
    private var tick: Timer?

    var cameraCount: Int { cameras.cameraCount }

    // TITA (설정 'TITA 신호'를 켰을 때만 옴). 받는 동안은 기어·속도·문(P일 때)·잠금(주차일 때)을 TITA 값으로 씀 — 차 블루투스보다 1~4초 빠름.
    // 2초 넘게 안 오면 예전처럼 차 블루투스 값으로 돌아감.
    @Published var turn = 0                   // 깜빡이 -1 왼쪽 1 오른쪽 0 꺼짐 (왕눈이 화면용)
    // 왕눈이 화면용 TITA 값 (2초 끊기면 꺼짐으로). 사각지대는 '거의 확정'(tita-protocol 3장)
    @Published var fsd = false
    @Published var hazard = false
    @Published var blind = 0                  // -1 왼쪽 1 오른쪽 2 양쪽 0 없음
    @Published var belt: Bool?                // 안전벨트: false = 누군가 풂(차 경고와 같음), true = 다 맴
    @Published var highBeam = false
    @Published var attention = false          // 전방 주시 경고 (TITA 4번 칸 비트6이 1초쯤 켜짐 → 6초 동안 경고로 봄, v1.0.15)
    private var attentionAt: Date?
    var batteryLevel: Double?                 // 배터리 % (차 블루투스 30초마다, 물방울 충전 채우기에 씀, v1.0.28)
    @Published var titaCharge = 0             // TITA 충전 상태: 0 없음, 1 꽂음, 2 시작 중, 3 충전 중, 5 멈춤 (v1.0.15)
    var charging: Bool { titaCharge == 3 }
    @Published var brake = false
    var steerDeg = 0.0                        // 핸들 각도(도, 음수 = 오른쪽). 자주 바뀌어 화면 갱신은 안 부르고 왕눈이가 매 장면 읽음
    @Published var titaLink: TitaLink = .searching   // 화면 TITA 아이콘 (블루투스 아이콘과 따로)
    /// 설정 'TITA 신호 기록' — 해석용 기록 줄과 왕눈이 화면 표시 버튼만 켜고 끔 (TITA 값은 늘 씀)
    @Published var titaLogOn = TitaSniffer.shared.logOn { didSet { TitaSniffer.shared.setLog(titaLogOn) } }
    private var titaKmh: Double?, titaAt = Date.distantPast
    private var titaGearAt = Date.distantPast, titaDoorsAt = Date.distantPast
    private var titaWasLive = false
    private var turnOffSince: Date?
    private var carDoors: [Int] = [], carShift = ""     // 차 블루투스 값 (TITA를 쓰는 동안에도 기록엔 남겨 대조)
    private var titaLockAt = Date.distantPast, carLocked: Bool?, titaRaw = -1
    private var titaLock: Bool { Date().timeIntervalSince(titaLockAt) < 2 }
    private var titaGear: Bool { Date().timeIntervalSince(titaGearAt) < 2 }
    private var titaDoors: Bool { Date().timeIntervalSince(titaDoorsAt) < 2 }

    init() {
        tesla.store = self
        TitaSniffer.shared.onFrame = { [weak self] f in self?.applyTita(f) }
        cameras.speed = { [weak self] in self?.currentSpeed() }
        cameras.onGPS = { [weak self] g in
            guard let self else { return }
            self.gpsKmh = g; self.gpsAt = Date()
            self.evaluateSpeed()
        }
        cameras.onGuide = { [weak self] o in
            guard let self else { return }
            if o.card != self.guide { self.guide = o.card }
            if o.deadReckoning != self.guideEstimated { self.guideEstimated = o.deadReckoning }
            if o.speeding != self.speeding { self.speeding = o.speeding }
        }
    }

    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        UIApplication.shared.isIdleTimerDisabled = on   // 계기판처럼 화면이 꺼지지 않게
        if on {
            appStartAt = Date()
            DriveLog.shared.begin(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            tesla.start(vin: vin)
            cameras.start()
            CameraData.checkForUpdate()
            tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.evaluateSpeed(); self?.expireStale() }
        } else {
            tesla.stop()
            cameras.stop()
            tick?.invalidate(); tick = nil
            speeding = false
            DriveLog.shared.end()
        }
    }

    func saveVIN(_ v: String) {
        let s = v.trimmingCharacters(in: .whitespaces).uppercased()
        vin = s
        UserDefaults.standard.set(s, forKey: "vin")
        if active { tesla.start(vin: s) }
    }

    // MARK: 차에서 온 값

    func linkChanged(_ s: LinkState) {
        if s != link { DriveLog.shared.log("연결 \(s)") }
        if s == .connected { disconnectedAt = nil } else if link == .connected { disconnectedAt = Date() }
        link = s; refreshOperable()
    }

    /// 끄는 건 바로, 켜는 건 조건이 1.5초 이어질 때 (잠깐 튀는 값으로 깜빡이지 않게)
    private func refreshOperable() {
        let (want, why) = canOperate
        var o = operable
        let freshP = (Date().timeIntervalSince(shiftAt) < 5 && shift == "P") || why.hasPrefix("운전석 문 열림")
        if !want { o = false; enableSince = nil }
        else if freshP { o = true }                  // 차가 P라고 알려 오면 바로 켬
        else if !operable {
            if enableSince == nil { enableSince = Date() }
            if Date().timeIntervalSince(enableSince!) >= 1.5 { o = true }
        }
        if o != operable {
            operable = o
            DriveLog.shared.log("버튼 " + (o ? "켬" : "끔") + " — " + why)
        }
    }

    private(set) var carAsleep: Bool?
    func applyBody(_ j: [String: Any]) {
        if let a = j["asleep"] as? Bool, a != carAsleep { carAsleep = a; DriveLog.shared.log("차 " + (a ? "잠듦" : "깨어 있음")) }
        if let d = j["doors"] as? [Int], d.count == 4 {
            if titaDoors {
                // TITA가 문을 주는 동안은 기록만 (차 값이 1~3초 늦어 열림·닫힘이 앞뒤로 뒤집히지 않게)
                if d != carDoors { DriveLog.shared.log("문 \(d.map(String.init).joined(separator: ",")) (차, TITA 우선)") }
            } else if d != doors { DriveLog.shared.log("문 \(d.map(String.init).joined(separator: ","))"); doors = d }
            carDoors = d
        }
        if let t = j["trunk"] as? Int, t != trunk {
            DriveLog.shared.log("트렁크 상태 \(t)")
            trunk = t
            // 누른 뒤 트렁크 상태가 바뀌면(열리기 시작·닫힘) '보내는 중' 끝 — 예전엔 14초 시계로만 풀려서 다 열린 뒤에도 깜빡였음
            if pendingTrunk && t != trunkAtTap { pendingTrunk = false }
        }
        if bodyStale { bodyStale = false }
        if !titaDoors, let f = j["frunk"] as? Int, f != frunk { frunk = f }
        for i in pendingDoors where isOpen(doors[i]) { pendingDoors.remove(i) }
        if pendingFrunk && isOpen(frunk) { pendingFrunk = false }
        bodyAt = Date()
        refreshOperable()
        if let l = j["locked"] as? Bool {
            if titaLock {
                // TITA가 잠금을 주는 동안은 기록만 (v1.0.7 기록: 차 블루투스는 잠금 4번 바뀐 걸 하나도 못 알려 줌)
                if l != carLocked { DriveLog.shared.log((l ? "잠김" : "잠금 풀림") + " (차, TITA 우선)") }
            } else if l != locked { DriveLog.shared.log(l ? "잠김" : "잠금 풀림"); locked = l }
            carLocked = l
        }
        if let p = j["port"] as? Int, p == 0 || p == 1 {
            let o = p == 1
            if o != portOpen { DriveLog.shared.log("충전 포트 " + (o ? "열림" : "닫힘")); portOpen = o }
        }
        settleCabin()
    }

    func applyTires(_ j: [String: Any]) {
        if let b = j["bar"] as? [Double], b.count == 4 {
            tires = b.map { $0 > 0.3 ? $0 * 14.5038 : nil }
        }
    }

    /// 차 값이 오래되면(차가 잠듦·연결 끊김) 모름으로 — 틀린 상태를 보여 주지 않게
    private func expireStale() {
        let now = Date()
        let tl: TitaLink = now.timeIntervalSince(titaAt) < 2 ? .live : .searching   // v1.0.12: 기록 설정과 상관없이 받으면 켜짐
        if tl != titaLink { titaLink = tl }
        if titaWasLive && !titaGear {
            titaWasLive = false
            DriveLog.shared.log("TITA 2초 못 받음 → 차 블루투스 값으로")
        }
        if turn != 0 && now.timeIntervalSince(titaAt) > 2 { turn = 0; DriveLog.shared.log("깜빡이 꺼짐 (TITA 끊김)") }
        if now.timeIntervalSince(titaAt) > 2 {
            if fsd { fsd = false }
            if hazard { hazard = false }
            if blind != 0 { blind = 0 }
            if belt != nil { belt = nil }
            if highBeam { highBeam = false }
            if brake { brake = false }
            steerDeg = 0
        }
        // 블루투스가 잠깐 끊겼다 다시 붙는 동안(60초)은 마지막 값을 그대로 둠 — 자켓·버튼이 깜빡이지 않게
        if link != .connected, let d = disconnectedAt, now.timeIntervalSince(d) < 60 { return }
        // 음악은 '정보가 안 온다'는 이유로 지우지 않음 — 블루투스가 끊기거나 응답이 늦어도 차에서 음악은 계속 나오고 있음.
        // 차가 '멈춤'이라고 알려 올 때만(6초 이어질 때) 내림. 10분 넘게 소식이 없으면(차를 떠남) 그때 내림.
        if now.timeIntervalSince(mediaAt) > 600, mediaPlaying { mediaPlaying = false; DriveLog.shared.log("음악 정보 10분 없음 → 멈춤으로") }
        // 온도는 천천히 변함 → 10분까지는 마지막 값 유지 (예전 20초 — 블루투스 응답이 잠깐 빠져도 온도가 사라졌음)
        if now.timeIntervalSince(tempAt) > 600 {
            if insideC != nil { insideC = nil }
            if outsideC != nil { outsideC = nil }
        }
        if now.timeIntervalSince(cabinAt) > 90 {
            if windowsOpen != nil { windowsOpen = nil }
            if windows4 != nil { windows4 = nil; winLine = "" }
            if keeper != nil { keeper = nil }
            if climateOn != nil { climateOn = nil }
            if bioOn != nil { bioOn = nil }
            if sentryOn != nil { sentryOn = nil }
        }
        if now.timeIntervalSince(bodyAt) > 12 {
            if locked != nil && !titaLock { locked = nil }
            if portOpen != nil { portOpen = nil }
        }
        // 문·트렁크 상태를 20초 넘게 못 받으면 '열림'으로 계속 보이지 않게 모름 처리 (v0.9.3: 차에서 닫았는데 한참 열림으로 보임)
        let stale = now.timeIntervalSince(bodyAt) > 20
        if stale != bodyStale { bodyStale = stale; if stale { DriveLog.shared.log("문 상태 20초 못 받음 → 모름") } }
    }

    /// 배터리 %·주행 가능 거리·충전 상태 — 화면에는 아직 안 씀. 바뀔 때만 주행 기록에 남김(TITA 14~21번 칸 대조용)
    private var chargeLine = ""
    func applyCharge(_ j: [String: Any]) {
        func n(_ k: String) -> String { (j[k] as? Double).map { String(Int($0.rounded())) } ?? "-" }
        let st = (j["state"] as? String) ?? ""
        if let lv = j["level"] as? Double { batteryLevel = lv }
        let line = "배터리 \(n("level"))% (쓸 수 있는 \(n("usable"))%) 거리 \(n("km"))km 예상 \(n("estKm"))km 한도 \(n("limit"))% 충전 \(st.isEmpty ? "-" : st)"
        guard line != chargeLine else { return }
        chargeLine = line
        DriveLog.shared.log(line)
    }

    func applyCabin(_ j: [String: Any]) {
        cabinAt = Date()
        // 공조 값을 못 받은 응답(문·창문만 옴)에는 온도가 없음 → 그때는 온도를 지우지 않음
        // (v0.9.3: 응답 일부가 빠질 때마다 온도가 사라졌던 원인)
        let i = j["in"] as? Double, o = j["out"] as? Double
        if i != nil || o != nil { tempAt = Date() }
        if let i, (i * 2).rounded() != insideC.map({ ($0 * 2).rounded() }) { insideC = i }
        if let o, (o * 2).rounded() != outsideC.map({ ($0 * 2).rounded() }) { outsideC = o }
        func set<T: Equatable>(_ kp: ReferenceWritableKeyPath<CarStore, T?>, _ v: T?, _ name: String) {
            guard let v, v != self[keyPath: kp] else { return }
            DriveLog.shared.log("\(name) \(v)")
            self[keyPath: kp] = v
        }
        set(\.windowsOpen, j["windows"] as? Bool, "창문 열림")
        if let w = j["win"] as? [Bool] {
            let line = w.map { $0 ? "1" : "0" }.joined(separator: ",")
            if line != winLine { winLine = line; windows4 = w; DriveLog.shared.log("창문 4장 \(line) (운전석, 조수석, 운전석 뒤, 조수석 뒤)") }
        }
        set(\.keeper, j["keeper"] as? String, "공조 유지 모드")
        set(\.climateOn, j["climate"] as? Bool, "공조")
        set(\.bioOn, j["bio"] as? Bool, "생화학 방어")
        set(\.sentryOn, j["sentry"] as? Bool, "센트리")
        settleCabin()
    }

    func applyMedia(_ j: [String: Any]) {
        mediaAt = Date()
        let carPlaying = (j["playing"] as? Bool) ?? false
        if carPlaying != lastCarPlaying { lastCarPlaying = carPlaying; DriveLog.shared.log("차 재생 상태 \(carPlaying ? "재생" : "멈춤")") }
        // v1.0.20: 차가 '재생'이라고 해도 제목이 8초 넘게 비어 있으면 멈춘 것으로 봄
        // (주차 후 차가 미디어를 끄면 제목만 비우고 재생 표시는 그대로 두는 일이 있어, 빈 자켓이 버튼을 계속 가렸음)
        let rawTitle = (j["title"] as? String) ?? ""
        let titleGone = rawTitle.isEmpty && (title.isEmpty || (emptyTitleSince.map { Date().timeIntervalSince($0) >= 8 } ?? false))
        let playing = carPlaying && !titleGone
        if playing {
            notPlayingSince = nil
            if !mediaPlaying { mediaPlaying = true; DriveLog.shared.log("음악 재생") }
        } else if mediaPlaying {
            if titleGone { mediaPlaying = false; DriveLog.shared.log("음악 멈춤 (제목 없음)") }
            else {
                if notPlayingSince == nil { notPlayingSince = Date() }
                if Date().timeIntervalSince(notPlayingSince!) >= 6 { mediaPlaying = false; DriveLog.shared.log("음악 멈춤") }
            }
        }
        settleCabin()
        let t = (j["title"] as? String) ?? ""
        var a = (j["artist"] as? String) ?? ""
        // 앨범 등 자세한 정보는 가끔 못 받음 → 그때는 앞 값 유지 (예전엔 앨범이 붙었다 빠졌다 하며 곡이 바뀐 것처럼 처리)
        let detail = (j["detail"] as? Bool) ?? true
        let sameTrack = ((j["title"] as? String) ?? "") == title
        let al = detail ? ((j["album"] as? String) ?? "") : (sameTrack ? album : "")
        let st = detail ? ((j["station"] as? String) ?? "") : ""
        if a.isEmpty && !st.isEmpty { a = st }
        // 곡이 바뀌는 순간 차가 잠깐 빈 제목을 보냄 → 바로 지우지 않고 8초 이어질 때만 비움
        if t.isEmpty && !title.isEmpty {
            if emptyTitleSince == nil { emptyTitleSince = Date() }
            if Date().timeIntervalSince(emptyTitleSince!) < 8 { return }
        } else { emptyTitleSince = nil }
        guard t != title || a != artist || al != album else { return }
        let sameAlbum = !al.isEmpty && al == album && a == artist
        title = t; artist = a; album = al
        DriveLog.shared.log("곡: \(t) — \(a)\(al.isEmpty ? "" : " [\(al)]")")
        // 새 자켓을 찾는 동안엔 앞 자켓을 그대로 둠(같은 앨범이면 찾지 못해도 그대로). 찾으면 바꿈.
        let t0 = Date()
        Artwork.fetch(title: t, artist: a, album: al) { [weak self] img, why in
            guard let self, self.title == t, self.artist == a else { return }
            if let img {
                DriveLog.shared.log(String(format: "자켓 찾음 %.1f초", Date().timeIntervalSince(t0)))
                withAnimation(.easeInOut(duration: 0.4)) { self.artwork = img }
            } else {
                DriveLog.shared.log("자켓 못 찾음: \(why)")
                if !sameAlbum { withAnimation(.easeInOut(duration: 0.4)) { self.artwork = nil } }
            }
        }
    }

    func applyDrive(kmh: Double, shift s: String) {
        if kmh >= 0 { carKmh = kmh; carAt = Date() }
        if titaGear {
            // TITA가 기어를 주는 동안 차 기어는 기록만 (1~4초 늦어 P↔D가 앞뒤로 뒤집히지 않게)
            if !s.isEmpty && s != carShift { DriveLog.shared.log("기어 \(s) (차, TITA 우선)") }
            if !s.isEmpty { carShift = s }
            if kmh >= 0 { DriveLog.shared.log(String(format: "차 속도 %.1f (TITA 대조용)", kmh)) }   // TITA 속도는 2km/h 단위라 맞춰 보려고 남김 (5초마다)
            refreshOperable()
            evaluateSpeed()
            return
        }
        if !s.isEmpty { carShift = s }
        shift = s
        if !s.isEmpty {
            shiftAt = Date()
            if s != lastShift { DriveLog.shared.log("기어 \(s)") }
            lastShift = s; lastShiftAt = Date()
        }
        refreshOperable()
        evaluateSpeed()
    }

    /// TITA에서 푼 값 (확정된 것만: 기어 P·R·D, 속도, 깜빡이, P일 때 문·프렁크)
    private func expireAttention() {
        if attention, let a = attentionAt, Date().timeIntervalSince(a) >= 6 { attention = false }
    }

    func applyTita(_ f: TitaFrame) {
        let now = Date()
        titaKmh = f.kmh; titaAt = now
        if titaLink != .live { titaLink = .live }
        if let g = f.gear {
            if !titaWasLive { titaWasLive = true; DriveLog.shared.log("TITA 받음 → 기어·속도·문·잠금을 TITA 값으로") }
            titaGearAt = now
            shift = g; shiftAt = now
            if g != lastShift || f.gearRaw != titaRaw {
                DriveLog.shared.log("기어 \(g) (TITA" + (f.gearRaw == 7 ? ", 구동 꺼짐" : "") + ")")
            }
            lastShift = g; lastShiftAt = now
        }
        titaRaw = f.gearRaw
        if let l = f.locked {
            titaLockAt = now
            if l != locked { DriveLog.shared.log((l ? "잠김" : "잠금 풀림") + " (TITA)"); locked = l; settleCabin() }
        }
        if let d = f.doors, let fr = f.frunk {
            titaDoorsAt = now
            // 열림이면 차가 준 자세한 열림 값(덜 닫힘·여는 중)은 그대로, 닫힘이면 0
            func merge(_ cur: Int, _ open: Bool) -> Int { open ? (isOpen(cur) ? cur : 1) : 0 }
            let nd = (0..<4).map { merge(doors[$0], d[$0]) }
            if nd != doors { DriveLog.shared.log("문 \(nd.map(String.init).joined(separator: ",")) (TITA)"); doors = nd }
            let nf = merge(frunk, fr)
            if nf != frunk { DriveLog.shared.log("프렁크 \(nf) (TITA)"); frunk = nf }
            for i in pendingDoors where isOpen(doors[i]) { pendingDoors.remove(i) }
            if pendingFrunk && isOpen(frunk) { pendingFrunk = false }
        }
        // 깜빡이: 켜짐은 바로, 꺼짐은 1초 이어질 때 (깜빡이는 사이 0이 잠깐 끼어도 꺼짐으로 보지 않게)
        if f.turn != 0 {
            turnOffSince = nil
            if f.turn != turn { turn = f.turn; DriveLog.shared.log("깜빡이 " + (f.turn < 0 ? "왼쪽" : "오른쪽") + " (TITA)") }
        } else if turn != 0 {
            if turnOffSince == nil { turnOffSince = now }
            else if now.timeIntervalSince(turnOffSince!) >= 1 { turn = 0; turnOffSince = nil; DriveLog.shared.log("깜빡이 꺼짐 (TITA)") }
        }
        // 왕눈이 화면용 (확정·거의 확정 값). 바뀔 때만 기록 — 다음 검증 주행에서 대조
        if f.fsd != fsd { fsd = f.fsd; DriveLog.shared.log("FSD " + (f.fsd ? "켜짐" : "꺼짐") + " (TITA)") }
        if f.hazard != hazard { hazard = f.hazard; DriveLog.shared.log("비상등 " + (f.hazard ? "켜짐" : "꺼짐") + " (TITA)") }
        if f.blind != blind {
            blind = f.blind
            DriveLog.shared.log("사각지대 " + ["왼쪽", "없음", "오른쪽", "양쪽"][f.blind + 1] + " (TITA)")
        }
        if f.belt != belt { belt = f.belt; DriveLog.shared.log("안전벨트 경고 " + (f.belt ? "꺼짐(다 맴)" : "켜짐(누군가 풂)") + " (TITA)") }
        if let h = f.highBeam, h != highBeam { highBeam = h; DriveLog.shared.log("상향등 " + (h ? "켜짐" : "꺼짐") + " (TITA)") }
        if f.brake != brake { brake = f.brake }
        // 전방 주시 경고: 신호는 1초쯤만 켜지므로 마지막으로 켜진 뒤 6초까지 경고로 둠
        if f.attention {
            if attentionAt == nil || now.timeIntervalSince(attentionAt!) > 1.5 { DriveLog.shared.log("전방 주시 경고 (TITA)") }
            attentionAt = now
            if !attention { attention = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.2) { [weak self] in self?.expireAttention() }
        } else { expireAttention() }
        if f.charge != titaCharge {
            titaCharge = f.charge
            DriveLog.shared.log("충전 상태 \(f.charge) " + (["없음", "꽂음", "시작 중", "충전 중", "?", "멈춤"][safe: f.charge] ?? "?") + " (TITA)")
        }
        steerDeg = f.steer
        refreshOperable()
        evaluateSpeed()
    }

    /// 기어가 바뀌면 페이지를 저절로: P → 링, 그 밖 → 왕눈이
    private func gearChanged(from old: String, to new: String) {
        gear = new
        guard !new.isEmpty else { return }
        let want: Page = new == "P" ? .ring : .face
        if want != page { showPage(want, fromLeft: want == .face, why: "기어 \(new)") }
    }

    /// 페이지 넘기기. 방향을 먼저 화면에 반영한 뒤 넘겨야 나가는 페이지도 맞는 쪽으로 빠짐
    func showPage(_ p: Page, fromLeft: Bool, why: String) {
        pageFromLeft = fromLeft
        DispatchQueue.main.async {
            guard self.page != p else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.9)) { self.page = p }
            DriveLog.shared.log("화면 " + (p == .face ? "왕눈이" : "링") + " (\(why))")
        }
    }

    func commandFailed(_ why: String = "") {
        DriveLog.shared.log("명령 실패 " + why)
        pendingDoors.removeAll(); pendingTrunk = false; pendingFrunk = false
        pendingCabin.removeAll(); cabinTarget.removeAll()
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    /// 속도는 TITA(2초 안) → 차 값(블루투스, 3초 안) → GPS(3초 안) 순서.
    private func currentSpeed() -> Double? {
        let now = Date()
        if now.timeIntervalSince(titaAt) < 2, let t = titaKmh { return t }
        return now.timeIntervalSince(carAt) < 3 ? carKmh : (now.timeIntervalSince(gpsAt) < 3 ? gpsKmh : nil)
    }

    /// 과속 판단은 과속 안내 엔진(SpeedGuide)이 1초마다 함 — 여기서는 표시 속도만 갱신
    private func evaluateSpeed() {
        let v = currentSpeed()
        if v.map({ ($0 * 2).rounded() }) != speedKmh.map({ ($0 * 2).rounded() }) { speedKmh = v }
        refreshOperable()
    }

    // MARK: 버튼 (문·트렁크·프렁크는 연결돼 있고 P일 때만 — 차가 P가 아니면 열기 명령을 받지 않음)

    /// 판단 순서:
    /// 1) 키 미등록·VIN 없음·블루투스 꺼짐 → 끔 (연결 중·찾는 중은 켤 수 있음 — 누르면 연결될 때까지 기다렸다 보냄)
    /// 2) 움직이는 중(차 속도 3km/h 초과 또는 GPS 6km/h 초과) → 끔
    /// 3) 기어를 5초 안에 받았으면 그대로 (P만 켬)
    /// 4) 기어가 끊겼어도 마지막 기어가 P가 아니고 3분이 안 지났으면 → 끔 (주행 중 상태 읽기가 잠깐 늦는 경우)
    /// 5) 그 밖(차가 잠들어 기어를 안 줌 = 주차) → 켬
    private var canOperate: (Bool, String) {
        switch link {
        case .off, .noVIN, .unpaired: return (false, "연결 \(link)")
        default: break
        }
        let now = Date()
        if now.timeIntervalSince(titaAt) < 2, let k = titaKmh, k > 3 { return (false, "TITA 속도 \(Int(k))") }
        if now.timeIntervalSince(carAt) < 3, let k = carKmh, k > 3 { return (false, "차 속도 \(Int(k))") }
        if now.timeIntervalSince(gpsAt) < 3, let g = gpsKmh, g > 6 { return (false, "GPS 속도 \(Int(g))") }
        // 운전석 문이 열려 있으면 차가 스스로 P로 바꿈 → 켬 (v1.0.2: 기어 답이 늦어 내려서 기다리다 손으로 열었음)
        if now.timeIntervalSince(bodyAt) < 3, isOpen(doors[0]) { return (true, "운전석 문 열림(주차)") }
        if now.timeIntervalSince(shiftAt) < 5 { return (lastShift == "P", "기어 \(lastShift)") }   // 빈 값(차가 기어를 안 줌)은 마지막 기어로
        if !lastShift.isEmpty && lastShift != "P" && now.timeIntervalSince(lastShiftAt) < 180 {
            return (false, "마지막 기어 \(lastShift) \(Int(now.timeIntervalSince(lastShiftAt)))초 전")
        }
        // 기어를 모를 때: 차가 잠들었으면 주차 → 켬. 깨어 있으면 기어가 올 때까지 끔 (앱을 연 직후 D인데 켜져 보이던 문제)
        if carAsleep == true { return (true, "차 잠듦(주차)") }
        if carAsleep == false && now.timeIntervalSince(appStartAt) < 25 && lastShift.isEmpty { return (false, "기어 기다리는 중") }
        return (true, "기어 모름(주차로 봄) 마지막 \(lastShift.isEmpty ? "-" : lastShift)")
    }

    private func latchDriverOut() {
        if gear != "P" { if driverOut { driverOut = false } ; return }
        if !driverOut, isOpen(doors[0]) { driverOut = true; DriveLog.shared.log("운전석 내림(P에서 문 열림) → 링 화면은 버튼 먼저") }
    }

    func isOpen(_ s: Int) -> Bool { s == 1 || s == 2 || s == 5 }

    // 버튼 상태 (모든 테마 공통 규칙)
    func doorState(_ i: Int) -> PartState {
        if bodyStale { return .disabled }
        if isOpen(doors[i]) { return .open }
        if pendingDoors.contains(i) { return .busy }
        return operable ? .enabled : .disabled
    }
    var frunkState: PartState {
        if bodyStale { return .disabled }
        if isOpen(frunk) { return .open }
        if pendingFrunk { return .busy }
        return operable ? .enabled : .disabled
    }
    var trunkState: PartState {
        if bodyStale { return .disabled }
        if pendingTrunk { return .busy }
        if isOpen(trunk) { return .open }
        return operable ? .enabled : .disabled
    }
    /// 공기압 정수(psi)와 색 (38 이하 빨강, 가장 높은 타이어보다 2 이상 낮으면 노랑)
    var psi: [Int?] { tires.map { $0.map { Int($0.rounded()) } } }
    /// 노랑·빨강 경고인지 (경고가 아니면 공기압은 흐리게 — 평소엔 눈에 띄지 않게)
    func tireAlert(_ i: Int) -> Bool {
        guard let v = psi[i] else { return false }
        return v <= 38 || (psi.compactMap { $0 }.max() ?? v) - v >= 2
    }

    func tireTint(_ i: Int) -> Color {
        let all = psi
        guard let v = all[i] else { return Color(white: 0.92) }
        if v <= 38 { return Palette.red }
        if (all.compactMap { $0 }.max() ?? v) - v >= 2 { return Palette.amber }
        return Color(white: 0.92)
    }

    /// 문: 누르면 바로 보냄. 보내는 중(깜빡임)에도 2초 지나면 다시 눌러 또 보낼 수 있음 (문 열기는 두 번 가도 같은 결과)
    /// (v1.0.2: 답이 늦으면 16초 동안 다시 눌러도 아무 반응이 없었음)
    func tapDoor(_ i: Int) {
        guard operable, !isOpen(doors[i]) else { return }
        if let t = doorTapAt[i], Date().timeIntervalSince(t) < 2 { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let at = Date()
        doorTapAt[i] = at
        pendingDoors.insert(i)
        DriveLog.shared.log("명령 문\(i)")
        tesla.openDoor(i, locked: Date().timeIntervalSince(bodyAt) < 5 ? locked : nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            if self?.doorTapAt[i] == at { self?.pendingDoors.remove(i) }
        }
    }
    private var doorTapAt: [Int: Date] = [:]

    func tapFrunk() {
        guard operable, !isOpen(frunk), !pendingFrunk else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingFrunk = true
        DriveLog.shared.log("명령 프렁크")
        tesla.openFrunk()
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.pendingFrunk = false }
    }

    /// 트렁크: 열리는 중·열린 뒤에도 바로 다시 눌러 닫을 수 있음 (토글). 연달아 두 번 눌림만 1.5초 막음
    func tapTrunk() {
        guard operable, Date().timeIntervalSince(trunkTapAt) > 1.5 else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        trunkTapAt = Date(); trunkAtTap = trunk
        pendingTrunk = true
        DriveLog.shared.log("명령 트렁크 (지금 상태 \(trunk))")
        tesla.toggleTrunk()
        let at = trunkTapAt
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            if self?.trunkTapAt == at { self?.pendingTrunk = false }
        }
    }
    private var trunkTapAt = Date.distantPast
    private var trunkAtTap = -1

    func applyCarLocation(_ j: [String: Any]) {
        guard let la = j["lat"] as? Double, let lo = j["lon"] as? Double else { return }
        cameras.carFix(lat: la, lon: lo, heading: j["heading"] as? Double, acc: j["acc"] as? Double, est: (j["est"] as? Bool) ?? false)
    }

    /// 시험용: 카메라를 지났는데 알림이 없었을 때 누름 (누른 횟수는 이 버전 동안 유지)
    @Published var missedCount: Int = {
        // 버전이 바뀌었으면 0부터 (기록도 이때 지워짐)
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return UserDefaults.standard.string(forKey: "driveLogVersion") == v ? UserDefaults.standard.integer(forKey: "missedCount") : 0
    }()
    @Published var missedToast: Int?
    func markMissed() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        missedCount += 1
        UserDefaults.standard.set(missedCount, forKey: "missedCount")
        cameras.markMissed(index: missedCount)
        missedToast = missedCount
        let n = missedCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in if self?.missedToast == n { self?.missedToast = nil } }
    }

    func requestKey(done: @escaping (Bool) -> Void) { tesla.requestKey(done: done) }
}
