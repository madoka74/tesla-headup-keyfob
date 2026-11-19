import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: CarStore
    @Environment(\.dismiss) private var dismiss
    @State private var vinInput = ""
    @State private var keyMsg = ""

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "v\(v) (\(b))"
    }

    private var speedData: String {
        let i = SpeedLimitIndex.info
        guard let src = i["source"] as? String else { return "없음" }
        let date = (i["built"] as? String) ?? ""
        return "\(src) \(date)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("차량") {
                    TextField("VIN 17자리", text: $vinInput)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                    Button("저장") { store.saveVIN(vinInput) }
                        .disabled(vinInput.trimmingCharacters(in: .whitespaces).count != 17 ||
                                  vinInput.uppercased() == store.vin)
                    LabeledContent("상태", value: LinkIcon.label(store.link))
                }
                Section("키") {
                    Button("차에 키 등록 요청") {
                        keyMsg = "보내는 중…"
                        store.requestKey { ok in
                            keyMsg = ok ? "차 안 카드 리더에 키 카드를 대 주세요" : "차와 연결된 뒤 다시 눌러 주세요"
                        }
                    }
                    .disabled(!(store.link == .unpaired || store.link == .connected))
                    if !keyMsg.isEmpty { Text(keyMsg).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("정보") {
                    LabeledContent("버전", value: version)
                    LabeledContent("제한속도 자료", value: speedData)
                    if speedData.contains("OpenStreetMap") {
                        Text("© OpenStreetMap contributors (ODbL)").font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("앨범 자켓: Apple iTunes 검색").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { dismiss() } } }
        }
        .onAppear { vinInput = store.vin }
        .preferredColorScheme(.dark)
    }
}
