import SwiftUI
import UIKit

/// 차 안 버튼에 할당할 수 있는 기능 (설정에서 버튼 1~3에 하나씩, 같은 기능은 한 번만)
enum CabinAction: String, CaseIterable, Identifiable, Hashable {
    case none, lock, chargePort, climate, bioweapon, camp, dog, windows, sentry, playPause, prevTrack, nextTrack
    var id: String { rawValue }

    /// 설정에 보이는 이름
    var title: String {
        switch self {
        case .none: return "할당 없음"
        case .lock: return "잠금·잠금 해제"
        case .chargePort: return "충전 포트 열기·닫기"
        case .climate: return "공조 켜기·끄기"
        case .bioweapon: return "생화학 방어 모드 켜기·끄기"
        case .camp: return "캠핑 모드 켜기·끄기"
        case .dog: return "도그 모드 켜기·끄기"
        case .windows: return "창문 환기·닫기"
        case .sentry: return "센트리 모드 켜기·끄기"
        case .playPause: return "음악 재생·일시정지"
        case .prevTrack: return "음악 이전 곡"
        case .nextTrack: return "음악 다음 곡"
        }
    }

    /// 메인 화면 아이콘 (켜짐/열림이면 바뀌는 것도 있음)
    func icon(active: Bool) -> String {
        switch self {
        case .none: return "circle"
        case .lock: return active ? "lock.open.fill" : "lock.fill"
        case .chargePort: return symbol("bolt.car.fill", "bolt.fill")
        case .climate: return symbol("fan.fill", "snowflake")
        case .bioweapon: return symbol("aqi.high", "shield.fill")
        case .camp: return symbol("tent.fill", "moon.zzz.fill")
        case .dog: return "pawprint.fill"
        case .windows: return symbol("arrowtriangle.up.arrowtriangle.down.window.right", "wind")
        case .sentry: return symbol("record.circle", "eye.fill")
        case .playPause: return active ? "pause.fill" : "play.fill"
        case .prevTrack: return "backward.fill"
        case .nextTrack: return "forward.fill"
        }
    }

    /// P에서만 되는 기능 (차가 주행 중엔 거절하거나 주차용 기능)
    var needsPark: Bool {
        switch self {
        case .chargePort, .camp, .dog, .windows, .sentry: return true
        default: return false
        }
    }

    /// 켜짐/열림이 없는 한 번 누르는 기능
    var momentary: Bool { self == .prevTrack || self == .nextTrack }

    static func loadSlots() -> [CabinAction] {
        let raw = UserDefaults.standard.stringArray(forKey: "cabinSlots") ?? []
        var out = (0..<3).map { i in i < raw.count ? (CabinAction(rawValue: raw[i]) ?? .none) : .none }
        // 같은 기능이 두 번 저장돼 있으면 뒤쪽은 비움
        for i in 1..<3 where out[i] != .none && out[..<i].contains(out[i]) { out[i] = .none }
        return out
    }
    static func saveSlots(_ s: [CabinAction]) {
        UserDefaults.standard.set(s.map(\.rawValue), forKey: "cabinSlots")
    }
}

extension CarStore {
    /// 지금 '켜짐/열림'인지 (모르면 nil). 잠금은 '풀림'이 켜짐(파랑).
    func isActive(_ a: CabinAction) -> Bool? {
        // 명령이 차에 들어간 직후엔 기대 상태를 먼저 보여 줌 (차 값이 따라오면 그 값으로, 15초 안에 안 따라오면 원래대로)
        if let o = cabinOverride[a], o.until > Date() { return o.on }
        return realActive(a)
    }

    /// 차가 알려 준 실제 상태
    func realActive(_ a: CabinAction) -> Bool? {
        switch a {
        case .none, .prevTrack, .nextTrack: return false
        case .lock: return locked.map { !$0 }
        case .chargePort: return portOpen
        case .climate: return climateOn
        case .bioweapon: return bioOn
        case .camp: return keeper.map { $0 == "camp" }
        case .dog: return keeper.map { $0 == "dog" }
        // 창문 값이 20초 넘게 안 왔으면 모름 (예전엔 묵은 값을 그대로 보여 줌)
        case .windows: return Date().timeIntervalSince(cabinAt) < 20 ? windowsOpen : nil
        case .sentry: return sentryOn
        case .playPause: return Date().timeIntervalSince(mediaAt) < 12 ? mediaPlaying : nil
        }
    }

    /// 버튼 상태 — 다른 버튼과 같은 규칙: 비활성(점선) · 활성(실선) · 보내는 중(깜빡임) · 켜짐/열림(파랑)
    /// 연결돼 있고, 차 값을 알고 있을 때만 누를 수 있음. P 전용 기능은 문 버튼과 같은 '조작 가능' 판단을 따름
    func cabinState(_ a: CabinAction) -> PartState {
        if a == .none { return .disabled }
        if pendingCabin.contains(a) { return .busy }
        guard link == .connected else { return .disabled }
        if a.needsPark && !operable { return .disabled }
        if a.momentary { return Date().timeIntervalSince(mediaAt) < 12 ? .enabled : .disabled }
        // 창문은 누를 때 차 값을 다시 읽어 고르므로, 지금 값을 몰라도 누를 수 있음 (v1.0.14)
        guard let on = isActive(a) else { return a == .windows ? .enabled : .disabled }
        return on ? .open : .enabled
    }

    func tapCabin(_ a: CabinAction) {
        let st = cabinState(a)
        guard st == .enabled || st == .open else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let turnOn = st == .enabled                 // 꺼짐→켜기, 켜짐→끄기
        let token = UUID()
        cabinToken[a] = token
        pendingCabin.insert(a)
        cabinOverride[a] = nil
        if !a.momentary { cabinTarget[a] = turnOn }
        DriveLog.shared.log("명령 \(a.title) → " + (a.momentary ? "누름" : (turnOn ? "켜기" : "끄기")))
        // 차가 명령을 받으면 바로 새 상태로 표시 (순정 앱처럼), 실패하면 원래대로
        let finish: (Bool, Bool) -> Void = { [weak self] ok, turnOn in
            guard let self, self.cabinToken[a] == token else { return }
            self.pendingCabin.remove(a)
            if ok, !a.momentary {
                self.cabinOverride[a] = (turnOn, Date().addingTimeInterval(15))
                self.cabinTarget[a] = turnOn
                self.settleCabin()
                DispatchQueue.main.asyncAfter(deadline: .now() + 15.2) { [weak self] in
                    guard let self, self.cabinToken[a] == token, self.cabinOverride[a] != nil else { return }
                    self.cabinOverride[a] = nil; self.cabinTarget[a] = nil
                    DriveLog.shared.log("명령 \(a.title): 15초 안에 차 상태가 안 바뀜 → 실제 상태로 표시")
                    self.objectWillChange.send()
                }
            } else { self.cabinTarget[a] = nil }
        }
        let done: (Bool) -> Void = { ok in finish(ok, turnOn) }
        switch a {
        case .none: break
        case .lock: tesla.setLocked(!turnOn, done: done)        // 켜짐 = 풀림
        case .chargePort: tesla.setChargePort(turnOn, done: done)
        case .climate: tesla.setClimate(turnOn, done: done)
        case .bioweapon: tesla.setBioweapon(turnOn, done: done)
        case .camp: tesla.setKeeper(turnOn ? 2 : 0, done: done)
        case .dog: tesla.setKeeper(turnOn ? 1 : 0, done: done)
        case .windows:
            // v1.0.14: 앱에 남은 값(최대 6초 묵음)으로 고르지 않고, 누른 순간 차 값으로 고름
            // (예전: 손으로 연 운전석 창문을 앱이 '닫힘'으로 알고 있어 환기를 보냄 → 운전석은 환기 높이로 올라가고 나머지는 열림)
            tesla.toggleWindows(hint: windowsOpen) { r in
                if let r { DriveLog.shared.log("명령 창문: \(r.hasPrefix("close") ? "모두 닫기" : "환기") (그때 창문 \(r.split(separator: " ").last ?? ""))") }
                finish(r != nil, r.map { !$0.hasPrefix("close") } ?? turnOn)
            }
        case .sentry: tesla.setSentry(turnOn, done: done)
        case .playPause: tesla.toggleMedia(done: done)
        case .prevTrack: tesla.mediaPrev(done: done)
        case .nextTrack: tesla.mediaNext(done: done)
        }
    }

    /// 새 차 값이 오면: 기대 상태와 같아졌으면 미리 보여 주던 값을 치움
    func settleCabin() {
        for a in Array(cabinOverride.keys) {
            if let o = cabinOverride[a], realActive(a) == o.on {
                cabinOverride[a] = nil; cabinTarget[a] = nil
            }
        }
    }

    /// 버튼 1~3 중 i번에 a를 할당 (다른 칸에 이미 있으면 거부)
    func assign(_ a: CabinAction, to i: Int) {
        guard (0..<3).contains(i) else { return }
        if a != .none, cabinSlots.enumerated().contains(where: { $0.offset != i && $0.element == a }) { return }
        var s = cabinSlots; s[i] = a; cabinSlots = s
    }
}
