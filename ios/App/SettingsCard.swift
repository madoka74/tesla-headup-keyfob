import SwiftUI

/// 오른쪽에서 나오는 설정 카드: 연결 상태, VIN, 키 등록, 정보
struct SettingsCard: View {
    @EnvironmentObject var store: CarStore
    @State private var vinInput = ""
    @State private var keyMsg = ""
    @State private var showFacePreview = false
    @State private var openSlot: Int?        // 기능 목록을 펼친 버튼 (한 번에 하나)
    @FocusState private var vinFocus: Bool

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "v\(v) (\(b))"
    }

    @State private var titaOn = TitaSniffer.shared.enabled

    private var cameraData: String {
        guard let i = CameraData.current()?.info, let n = i["cameras"] as? Int else { return "없음" }
        let date = (i["dataDate"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return "\(n.formatted())곳 · 기준 \(date ?? "-") · 만든 날 \((i["built"] as? String).map { String($0.prefix(10)) } ?? "-")"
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

            // 과속 카메라 카드: 링 화면은 늘 보임, 왕눈이 화면은 이 설정에 따름
            Toggle(isOn: $store.camOnFace) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("과속 카드 왕눈이에서도").font(.system(size: 14, weight: .medium))
                    Text("끄면 왕눈이 표정으로만 알려 줌").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .tint(Palette.blue)

            // 왕눈이 동작 전부(v1.0.11 92개)를 차 없이 하나씩 틀어 봄 (docs/face.md 3장 번호)
            Button { showFacePreview = true } label: {
                Text("왕눈이 동작 미리보기 (\(FaceCatalog.items.count)개)").font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.14)))
                    .foregroundStyle(Color.white)
            }
            .buttonStyle(.plain)

            // 차 안 버튼 1~3: 누르면 기능 목록, 다른 버튼에 이미 할당된 기능은 고를 수 없음
            VStack(alignment: .leading, spacing: 6) {
                Text("버튼 설정").font(.system(size: 13)).foregroundStyle(.secondary)
                // 시스템 메뉴(Menu)는 차 상태가 1초마다 바뀔 때 다시 만들어지며 스크롤이 맨 위로 돌아가서,
                // 설정 카드 안에 목록을 직접 펼침 (설정 카드의 스크롤을 그대로 씀)
                ForEach(0..<3, id: \.self) { i in
                    let cur = store.cabinSlots[i]
                    let open = openSlot == i
                    VStack(spacing: 0) {
                        HStack {
                            Text("버튼 \(i + 1)").font(.system(size: 14, weight: .medium))
                            Spacer()
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) { openSlot = open ? nil : i }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(cur.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                                        .rotationEffect(.degrees(open ? 180 : 0))
                                }
                                .foregroundStyle(cur == .none ? Color.white.opacity(0.6) : Color.white)
                                .padding(.horizontal, 10).frame(minHeight: 34)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(open ? 0.18 : (cur == .none ? 0.06 : 0.12))))
                            }
                            .buttonStyle(.plain)
                        }
                        if open {
                            VStack(spacing: 0) {
                                ForEach(CabinAction.allCases) { a in
                                    let used = a != .none && store.cabinSlots.enumerated().contains { $0.offset != i && $0.element == a }
                                    Button {
                                        store.assign(a, to: i)
                                        withAnimation(.easeInOut(duration: 0.2)) { openSlot = nil }
                                    } label: {
                                        HStack {
                                            Text(a.title).font(.system(size: 14))
                                            Spacer()
                                            if a == cur { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.blue) }
                                            else if used { Text("다른 버튼").font(.system(size: 11)) }
                                        }
                                        .foregroundStyle(used ? Color.white.opacity(0.3) : Color.white)
                                        .padding(.horizontal, 12).frame(minHeight: 40)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(used)
                                    if a != CabinAction.allCases.last { Divider().overlay(Color.white.opacity(0.06)) }
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                            .padding(.top, 6)
                            .transition(.opacity)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                row("버전") { Text(version).foregroundStyle(.secondary) }
                row("카메라 자료") { Text(cameraData).foregroundStyle(.secondary) }
                // TITA 송신기 광고 신호 듣기 (연결은 하지 않음). 켜면 확정된 값(기어·속도·깜빡이·P일 때 문)을 TITA로 받아 쓰고,
                // 해석용으로 신호 변화도 주행 기록에 남김. 끄면 예전처럼 차 블루투스 값만 씀.
                row("TITA 신호 (쓰기·기록)") {
                    Toggle("", isOn: Binding(get: { titaOn }, set: { titaOn = $0; TitaSniffer.shared.setEnabled($0) })).labelsHidden()
                }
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
        .fullScreenCover(isPresented: $showFacePreview) { FacePreview() }
    }

    private func row<V: View>(_ title: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(.secondary)
            Spacer()
            value()
        }
    }
}
