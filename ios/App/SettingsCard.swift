import SwiftUI
import AVFoundation

/// 오른쪽에서 나오는 설정 카드: 연결 상태, VIN, 키 등록, 정보
struct SettingsCard: View {
    @EnvironmentObject var store: CarStore
    @State private var vinInput = ""
    @State private var keyMsg = ""
    @State private var showFacePreview = false
    @State private var showDrive = false          // 가상주행 (v1.0.24)
    @State private var openSlot: Int?        // 기능 목록을 펼친 버튼 (한 번에 하나)
    @State private var themeOpen = false     // 캐릭터 테마 목록 펼침
    @AppStorage(FaceTheme.key) private var themeID = FaceTheme.bigEyes.rawValue
    @AppStorage(Ambience.weatherKey) private var dropWeather = true      // v1.0.28 물방울 비 효과
    @AppStorage(SoundFeed.key) private var dropSound = false             // v1.0.28 물방울 소리 반응 (마이크)
    @State private var soundMsg = ""
    @FocusState private var vinFocus: Bool

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "v\(v) (\(b))"
    }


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

            // 캐릭터 테마 (v1.0.21, v1.0.23 물방울 더함). 버튼 설정처럼 카드 안에 목록을 펼침
            VStack(spacing: 0) {
                let cur = FaceTheme(rawValue: themeID) ?? .bigEyes
                HStack {
                    Text("캐릭터 테마").font(.system(size: 14, weight: .medium))
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { themeOpen.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(cur.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                                .rotationEffect(.degrees(themeOpen ? 180 : 0))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10).frame(minHeight: 34)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(themeOpen ? 0.18 : 0.12)))
                    }
                    .buttonStyle(.plain)
                }
                if themeOpen {
                    VStack(spacing: 0) {
                        ForEach(FaceTheme.allCases) { t in
                            Button {
                                themeID = t.rawValue
                                withAnimation(.easeInOut(duration: 0.2)) { themeOpen = false }
                            } label: {
                                HStack {
                                    Text(t.title).font(.system(size: 14))
                                    Spacer()
                                    if t == cur { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.blue) }
                                }
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 12).frame(minHeight: 40)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
                    .padding(.top, 6)
                    .transition(.opacity)
                }
            }

            // v1.0.28: 물방울만 쓰는 설정 (docs/droplet.md 0-2장)
            if themeID == FaceTheme.droplet.rawValue {
                VStack(alignment: .leading, spacing: 6) {
                    row("비·눈 효과 (날씨)") { Toggle("", isOn: $dropWeather).labelsHidden() }
                    Text("비나 눈이 오면 빗방울이 물방울에 붙어 스며들어요. 대략 위치(약 5km 단위)로 Open-Meteo 날씨를 15분마다 물어요. 밤에 어둡게는 늘 저절로.")
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                    row("소리·음악에 반응 (마이크)") {
                        Toggle("", isOn: Binding(get: { dropSound }, set: { on in
                            guard on else { dropSound = false; SoundFeed.shared.stop(); soundMsg = ""; return }
                            AVAudioApplication.requestRecordPermission { ok in
                                DispatchQueue.main.async {
                                    dropSound = ok
                                    soundMsg = ok ? "" : "설정 앱에서 마이크를 허용해야 켤 수 있어요"
                                }
                            }
                        })).labelsHidden()
                    }
                    Text(soundMsg.isEmpty ? "음악의 박자를 잡아 리듬에 맞춰 들썩이고 흔들려요. 차에서는 차가 음악을 틀 때만(차 상태 알림이 먼저), 집(연결 없음)에서는 늘. 소리는 저장하지 않아요." : soundMsg)
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                }
            }

            // 고른 테마의 요소(감정·방향·아이템·배경·테두리·반응)와 상황 조합을 차 없이 틀어 봄 (docs/face.md)
            Button { showFacePreview = true } label: {
                Text("\((FaceTheme(rawValue: themeID) ?? .bigEyes).title) 요소·상황 미리보기 (\(FaceCatalog.list(FaceTheme(rawValue: themeID) ?? .bigEyes).count)개)").font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.14)))
                    .foregroundStyle(Color.white)
            }
            .buttonStyle(.plain)

            // 가상주행 (v1.0.24): 주행 한 바퀴를 꾸며 지금 캐릭터가 상황마다 이어서 움직이는 것을 봄
            Button { showDrive = true } label: {
                Text("\((FaceTheme(rawValue: themeID) ?? .bigEyes).title) 가상주행 (약 4분, 되풀이)").font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.14)))
                    .foregroundStyle(Color.white)
            }
            .buttonStyle(.plain)
            .fullScreenCover(isPresented: $showDrive) { FaceDrive().keepLandscape() }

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
                // TITA 송신기 광고 신호는 늘 듣고 값도 늘 씀 (v1.0.12). 이 설정은 해석용 신호 기록 줄과 왕눈이 화면 표시 버튼만 켜고 끔
                row("TITA 신호 기록") {
                    Toggle("", isOn: $store.titaLogOn).labelsHidden()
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
        .fullScreenCover(isPresented: $showFacePreview) { FacePreview().keepLandscape() }
    }

    private func row<V: View>(_ title: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(.secondary)
            Spacer()
            value()
        }
    }
}
