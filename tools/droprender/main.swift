// 물방울 장면 그림 뽑기 (v1.0.32, 사실감 작업용 도구)
// 앱과 같은 그리기 코드(Drop.swift 등)를 iPhone 시뮬레이터에서 돌려, 미리보기 상황을 실제 화면 크기 PNG로 남김.
// 앱에는 안 들어감. 돌리는 법은 .github/workflows/drop-render.yml
import SwiftUI
import UIKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/droprender"
let only = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

/// iPhone 16 Pro 가로 (pt)
let full = CGSize(width: 874, height: 402)
let small = CGSize(width: 874.0 / 4, height: 402.0 / 4)

struct Shot {
    let name: String
    let input: (Double) -> FaceInput
    let stills: [Double]                 // 이 시각(초)의 장면을 크게 저장
    var seq: (from: Double, to: Double, fps: Double)? = nil   // 움직임 보기용 연속 장면 (작게)
}

func scene(_ name: String) -> FaceInput {
    if let s = FaceCatalog.scenes.first(where: { $0.0 == name }) { return s.1 }
    if let s = FaceCatalog.dropScenes.first(where: { $0.0 == name }) { return s.1 }
    fatalError("상황 없음: \(name)")
}
func cat(_ name: String) -> (Double) -> FaceInput {
    let base = scene(name)
    return { t in FaceCatalog.animate(base, t) }
}

let shots: [Shot] = [
    Shot(name: "fsd", input: cat("FSD 주행"), stills: [4, 7, 10], seq: (6, 9, 15)),
    Shot(name: "fsd_blind", input: cat("FSD + 왼쪽 사각 + 오른쪽 깜빡이"), stills: [4, 8]),
    Shot(name: "wait", input: cat("신호 대기"), stills: [5, 9]),
    Shot(name: "over", input: cat("과속 많이"), stills: [4]),
    Shot(name: "park", input: cat("주차"), stills: [5, 9]),
    Shot(name: "charge", input: cat("충전: 물이 차오름 (배터리 64%)"), stills: [7]),
    Shot(name: "rainnight", input: cat("비 오는 밤 + 오른쪽 깜빡이"), stills: [6]),
    Shot(name: "home", input: cat("연결 없음 (집: 톡 치기·기울이기·소리)"), stills: [5, 9, 13], seq: (8, 12, 15)),
    Shot(name: "inertia", input: cat("관성: 가속·제동·커브 되풀이"), stills: [6]),
]

nonisolated(unsafe) var timing: [String] = []

@MainActor func runAll() {
    func image(_ size: CGSize, _ scale: CGFloat, _ draw: @escaping (GraphicsContext, CGSize) -> Void) -> UIImage? {
        let r = ImageRenderer(content: Canvas { ctx, s in draw(ctx, s) }.frame(width: size.width, height: size.height))
        r.scale = scale
        r.isOpaque = true
        return r.uiImage
    }
    func save(_ img: UIImage?, _ name: String) {
        guard let d = img?.jpegData(compressionQuality: 0.9) else { print("그림 실패 \(name)"); return }
        try? d.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name + ".jpg"))
    }

    for s in shots where only.isEmpty || only.split(separator: ",").contains(Substring(s.name)) {
        let dir = FaceDirector()
        dir.pace = FaceTheme.droplet.pace
        let drop = DropEngine()
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let dt = 1.0 / 45
        let end = max(s.stills.max() ?? 0, s.seq?.to ?? 0)
        var stillLeft = s.stills.sorted()
        var nextSeq = s.seq?.from ?? .infinity
        var seqN = 0
        var fullMs: [Double] = []
        var n = 0
        while Double(n) * dt <= end + 1e-6 {
            let t = Double(n) * dt
            let date = t0.addingTimeInterval(t)
            var inp = s.input(t)
            let wantStill = !stillLeft.isEmpty && t + 1e-6 >= stillLeft[0]
            let wantSeq = s.seq != nil && t + 1e-6 >= nextSeq && t <= s.seq!.to + 1e-6
            let size = wantStill ? full : (wantSeq ? CGSize(width: 437, height: 201) : small)
            let card = FaceDrive.cardRect(size, lead: 0)
            if inp.camera { inp.leftInset = card.maxX }
            let f = dir.frame(date, inp)
            let now = date.timeIntervalSinceReferenceDate
            let inpC = inp
            let a = CFAbsoluteTimeGetCurrent()
            let img = image(size, wantStill ? 2 : 1) { ctx, sz in
                FaceTheme.droplet.draw(ctx, size: sz, f: f, now: now, drop: drop)
                if inpC.camera { FaceDrive.drawCard(ctx, card, inpC, t) }
            }
            let ms = (CFAbsoluteTimeGetCurrent() - a) * 1000
            if wantStill {
                fullMs.append(ms)
                save(img, String(format: "%@_%04.1f", s.name, t))
                stillLeft.removeFirst()
                print(s.name, String(format: "%.1fs", t), f.label)
            }
            if wantSeq {
                save(img, String(format: "seq_%@_%03d", s.name, seqN))
                seqN += 1
                nextSeq += 1 / s.seq!.fps
            }
            n += 1
        }
        _ = fullMs
    }
    // 그리기 시간: 같은 장면을 실제 화면 크기(3배)로 90장 이어 그려 가운데 값 (시뮬레이터라 폰과 다르지만 전·후 비교용)
    for name in ["fsd", "rainnight", "home"] where only.isEmpty {
        guard let s = shots.first(where: { $0.name == name }) else { continue }
        let dir = FaceDirector(); dir.pace = FaceTheme.droplet.pace
        let drop = DropEngine()
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var ms: [Double] = []
        for n in 0..<180 {
            let t = Double(n) / 45
            let date = t0.addingTimeInterval(t)
            let f = dir.frame(date, s.input(t))
            let now = date.timeIntervalSinceReferenceDate
            let a = CFAbsoluteTimeGetCurrent()
            _ = image(full, 3) { ctx, sz in FaceTheme.droplet.draw(ctx, size: sz, f: f, now: now, drop: drop) }
            if n >= 90 { ms.append((CFAbsoluteTimeGetCurrent() - a) * 1000) }
        }
        ms.sort()
        timing.append("\(name) 그리기 가운데 \(String(format: "%.1f", ms[ms.count / 2])) ms, 느린 쪽 10% \(String(format: "%.1f", ms[ms.count * 9 / 10])) ms")
    }
}
MainActor.assumeIsolated { runAll() }
let tx = timing.joined(separator: "\n")
print(tx)
try? tx.write(toFile: outDir + "/timing.txt", atomically: true, encoding: .utf8)
