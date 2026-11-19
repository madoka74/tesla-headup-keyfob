import UIKit

/// 차가 알려 준 곡 제목·아티스트로 애플 iTunes 검색에서 앨범 자켓을 찾아옴
enum Artwork {
    private static var cache: [String: UIImage] = [:]
    private static var missing: Set<String> = []

    static func fetch(title: String, artist: String, album: String, done: @escaping (UIImage?) -> Void) {
        let key = "\(artist)|\(title)"
        if let img = cache[key] { done(img); return }
        if missing.contains(key) || title.isEmpty { done(nil); return }
        Task {
            let img = await search(title: title, artist: artist, album: album)
            await MainActor.run {
                if let img { cache[key] = img } else { missing.insert(key) }
                done(img)
            }
        }
    }

    private static func search(title: String, artist: String, album: String) async -> UIImage? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            .init(name: "term", value: "\(artist) \(title)"),
            .init(name: "media", value: "music"),
            .init(name: "entity", value: "song"),
            .init(name: "limit", value: "10"),
            .init(name: "country", value: "KR"),
        ]
        guard let url = c.url,
              let (d, _) = try? await URLSession.shared.data(from: url),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let results = j["results"] as? [[String: Any]], !results.isEmpty else { return nil }
        func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let a = norm(artist), t = norm(title), al = norm(album)
        func score(_ r: [String: Any]) -> Int {
            var s = 0
            let ra = norm(r["artistName"] as? String ?? ""), rt = norm(r["trackName"] as? String ?? "")
            let rc = norm(r["collectionName"] as? String ?? "")
            if !a.isEmpty && (ra.contains(a) || a.contains(ra)) { s += 3 }
            if !t.isEmpty && (rt.contains(t) || t.contains(rt)) { s += 2 }
            if !al.isEmpty && (rc.contains(al) || al.contains(rc)) { s += 2 }
            return s
        }
        let pick = results.max { score($0) < score($1) }
        guard let r = pick, score(r) >= 3,
              let small = r["artworkUrl100"] as? String,
              let big = URL(string: small.replacingOccurrences(of: "100x100bb", with: "1200x1200bb")),
              let (img, _) = try? await URLSession.shared.data(from: big) else { return nil }
        return UIImage(data: img)
    }
}
