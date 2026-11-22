import SwiftUI

/// 오른쪽에서 나오는 설정 카드: 연결 상태, VIN, 키 등록, 정보
struct SettingsCard: View {
    @EnvironmentObject var store: CarStore
    @State private var vinInput = ""
    @State private var keyMsg = ""
    @FocusState private var vinFocus: Bool

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "v\(v) (\(b))"
    }

    private var cameraData: String {
        let i = CameraIndex.info
        guard let n = i["cameras"] as? Int else { return "없음" }
        return "\(n.formatted())곳 · \((i["built"] as? String) ?? "")"
    }

    private var vinReady: Bool {
        let v = vinInput.trimmingCharacters(in: .whitespaces).uppercased()
        return v.count == 17 && v != store.vin
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("설정").font(.system(size: 17, weight: .bold))
                Spacer()
                Button("완료") { vinFocus = false; store.showSettings = false }
                    .font(.system(size: 15, weight: .semibold))
                    .frame(minWidth: 44, minHeight: 36)
            }

            row("연결") {
                HStack(spacing: 6) {
                    LinkIcon(state: store.link)
                    Text(LinkIcon.label(store.link)).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("차량 VIN").font(.system(size: 13)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    TextField("17자리", text: $vinInput)
                        .font(.system(size: 15, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($vinFocus)
                        .submitLabel(.done)
                        .padding(.horizontal, 10).frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
                    Button("저장") { store.saveVIN(vinInput); vinFocus = false }
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 60, height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(vinReady ? Palette.blue : Color.white.opacity(0.07)))
                        .foregroundStyle(vinReady ? Color.black : Color.white.opacity(0.35))
                        .disabled(!vinReady)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                let canKey = store.link == .unpaired || store.link == .connected
                Button {
                    keyMsg = "보내는 중…"
                    store.requestKey { ok in keyMsg = ok ? "차 안 카드 리더에 키 카드를 대 주세요" : "차와 연결된 뒤 다시 눌러 주세요" }
                } label: {
                    Text("차에 키 등록 요청").font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RoundedRectangle(cornerRadius: 10).fill(canKey ? Color.white.opacity(0.14) : Color.white.opacity(0.05)))
                        .foregroundStyle(canKey ? Color.white : Color.white.opacity(0.35))
                }
                .buttonStyle(.plain)
                .disabled(!canKey)
                if !keyMsg.isEmpty { Text(keyMsg).font(.system(size: 12)).foregroundStyle(.secondary) }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("테마").font(.system(size: 13)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(Theme.allCases) { t in
                        let on = store.theme == t
                        Button { store.theme = t } label: {
                            Text(t.name).font(.system(size: 14, weight: on ? .bold : .medium))
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(RoundedRectangle(cornerRadius: 10).fill(on ? Palette.blue : Color.white.opacity(0.07)))
                                .foregroundStyle(on ? Color.black : Color.white.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 차 안 버튼 1~3: 누르면 기능 목록, 다른 버튼에 이미 할당된 기능은 고를 수 없음
            VStack(alignment: .leading, spacing: 6) {
                Text("버튼 설정").font(.system(size: 13)).foregroundStyle(.secondary)
                ForEach(0..<3, id: \.self) { i in
                    HStack {
                        Text("버튼 \(i + 1)").font(.system(size: 14, weight: .medium))
                        Spacer()
                        // 메뉴는 할당 값만 받는 별도 뷰 — 속도·카메라 등 다른 값이 1초마다 바뀌어도 열린 메뉴가 다시 그려지지 않게
                        SlotMenu(index: i, slots: store.cabinSlots) { a in store.assign(a, to: i) }
                            .equatable()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                row("버전") { Text(version).foregroundStyle(.secondary) }
                row("카메라 자료") { Text(cameraData).foregroundStyle(.secondary) }
                // 실제 주행에서 과속 안내·버튼 판단을 확인하기 위한 기록 (최근 15회)
                let logs = DriveLog.files()
                row("주행 기록") {
                    if logs.isEmpty { Text("없음").foregroundStyle(.secondary) }
                    else {
                        ShareLink(items: logs) {
                            Label("\(logs.count)개 보내기", systemImage: "square.and.arrow.up").font(.system(size: 13, weight: .semibold))
                        }
                    }
                }
                Text("앨범 자켓: Apple iTunes 검색 · 카메라: 공공데이터포털").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
        }
        .font(.system(size: 14))
        .padding(16)
        }
        .onAppear { vinInput = store.vin }
    }

    private func row<V: View>(_ title: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(.secondary)
            Spacer()
            value()
        }
    }
}

/// 버튼 할당 메뉴. 할당 값(slots)이 같으면 다시 그리지 않음 (EquatableView)
/// 예전엔 설정 화면 전체가 차 상태(1초마다 바뀌는 속도 등)를 따라 다시 그려지면서 열린 메뉴가 새로 만들어져 스크롤이 맨 위로 돌아갔음
struct SlotMenu: View, Equatable {
    let index: Int
    let slots: [CabinAction]
    let pick: (CabinAction) -> Void

    static func == (a: SlotMenu, b: SlotMenu) -> Bool { a.index == b.index && a.slots == b.slots }

    var body: some View {
        let cur = slots[index]
        Menu {
            ForEach(CabinAction.allCases) { a in
                let usedElsewhere = a != .none && slots.enumerated().contains { $0.offset != index && $0.element == a }
                Button { pick(a) } label: {
                    if cur == a { Label(a.title, systemImage: "checkmark") } else { Text(a.title) }
                }
                .disabled(usedElsewhere)
            }
        } label: {
            HStack(spacing: 6) {
                Text(cur.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(cur == .none ? Color.white.opacity(0.6) : Color.white)
            .padding(.horizontal, 10).frame(minHeight: 34)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(cur == .none ? 0.06 : 0.12)))
        }
    }
}
