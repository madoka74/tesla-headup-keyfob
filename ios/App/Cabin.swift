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
        switch a {
        case .none, .prevTrack, .nextTrack: return false
        case .lock: return locked.map { !$0 }
        case .chargePort: return portOpen
        case .climate: return climateOn
        case .bioweapon: return bioOn
        case .camp: return keeper.map { $0 == "camp" }
        case .dog: return keeper.map { $0 == "dog" }
        case .windows: return windowsOpen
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
        guard let on = isActive(a) else { return .disabled }
        return on ? .open : .enabled
    }

    func tapCabin(_ a: CabinAction) {
        let st = cabinState(a)
        guard st == .enabled || st == .open else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let turnOn = st == .enabled                 // 꺼짐→켜기, 켜짐→끄기
        pendingCabin.insert(a)
        if !a.momentary { cabinTarget[a] = turnOn }
        DriveLog.shared.log("명령 \(a.title) → " + (a.momentary ? "누름" : (turnOn ? "켜기" : "끄기")))
        switch a {
        case .none: break
        case .lock: tesla.setLocked(!turnOn)        // 켜짐 = 풀림
        case .chargePort: tesla.setChargePort(turnOn)
        case .climate: tesla.setClimate(turnOn)
        case .bioweapon: tesla.setBioweapon(turnOn)
        case .camp: tesla.setKeeper(turnOn ? 2 : 0)
        case .dog: tesla.setKeeper(turnOn ? 1 : 0)
        case .windows: if turnOn { tesla.ventWindows() } else { tesla.closeWindows() }
        case .sentry: tesla.setSentry(turnOn)
        case .playPause: tesla.toggleMedia()
        case .prevTrack: tesla.mediaPrev()
        case .nextTrack: tesla.mediaNext()
        }
        // 차 값이 바뀌면 바로 풀림, 안 바뀌면 이 시간 뒤 원래대로 (명령은 연결 대기 12초 포함)
        let wait: Double = a.momentary ? 1.5 : 18
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.pendingCabin.contains(a) else { return }
            self.pendingCabin.remove(a); self.cabinTarget[a] = nil
            if !a.momentary { DriveLog.shared.log("명령 \(a.title): \(Int(wait))초 안에 상태 안 바뀜") }
        }
    }

    /// 새 차 값이 오면 기다리던 명령이 끝났는지 확인
    func settleCabin() {
        for a in pendingCabin where !a.momentary {
            if let t = cabinTarget[a], isActive(a) == t {
                pendingCabin.remove(a); cabinTarget[a] = nil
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
