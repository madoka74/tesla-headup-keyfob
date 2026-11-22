import Foundation

/// 주행 기록 — 과속 안내·버튼 상태가 실제 차에서 어떻게 판단됐는지 남김 (설정에서 내보내기)
/// 1초마다: 위치·정확도·방향·속도·카드, 주변 카메라(앞 거리/옆 거리/각도), 판단 이벤트, 기어·버튼·연결 변화
final class DriveLog {
    static let shared = DriveLog()
    private let q = DispatchQueue(label: "drivelog")
    private var handle: FileHandle?
    private var current: URL?
    private let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()

    static var folder: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 최근 기록 파일들 (새것 먼저)
    static func files() -> [URL] {
        let fm = FileManager.default
        let fs = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return fs.filter { $0.pathExtension == "txt" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// 앱이 화면에 나올 때마다 새 파일 (최근 15개만 남김)
    func begin(version: String) {
        q.async {
            // 버전이 바뀌면 이전 버전 기록은 모두 지움 (판단 규칙이 달라 섞이면 분석에 방해)
            let key = "driveLogVersion"
            if UserDefaults.standard.string(forKey: key) != version {
                self.handle?.closeFile(); self.handle = nil
                for f in Self.files() { try? FileManager.default.removeItem(at: f) }
                UserDefaults.standard.set(version, forKey: key)
                UserDefaults.standard.set(0, forKey: "missedCount")   // 놓침 표시 횟수도 새로
            }
            self.handle?.closeFile()
            // 버전마다 파일 하나에 이어 씀 (앱을 열 때마다 새 파일을 만들지 않음)
            let url = Self.folder.appendingPathComponent("drive-v\(version).txt")
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            self.handle?.closeFile()
            self.handle = try? FileHandle(forWritingTo: url)
            self.handle?.seekToEndOfFile()
            self.current = url
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; f.locale = Locale(identifier: "en_US_POSIX")
            self.raw("\n======== 앱 열림 \(f.string(from: Date())) · v\(version) ========")
        }
    }

    func end() { q.async { self.raw("-------- 앱 닫힘 --------"); self.handle?.synchronizeFile(); self.handle?.closeFile(); self.handle = nil } }

    func log(_ s: String) { let t = Date(); q.async { self.raw(self.fmt.string(from: t) + " " + s) } }

    private func raw(_ s: String) {
        guard let h = handle, let d = (s + "\n").data(using: .utf8) else { return }
        h.write(d)
    }
}
