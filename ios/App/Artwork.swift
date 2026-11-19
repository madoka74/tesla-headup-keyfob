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

    /// 한국 스토어에 없는 곡이 많아(영문 표기 아티스트 등) 한국 → 미국 순서로 찾음
    private static func search(title: String, artist: String, album: String) async -> UIImage? {
        for country in ["KR", "US"] {
            if let u = await lookup(term: "\(artist) \(title)", entity: "song", country: country, title: title, artist: artist, album: album) {
                return await load(u)
            }
        }
        if !album.isEmpty {
            for country in ["KR", "US"] {
                if let u = await lookup(term: "\(artist) \(album)", entity: "album", country: country, title: "", artist: artist, album: album) {
                    return await load(u)
                }
            }
        }
        return nil
    }

    private static func load(_ url: URL) async -> UIImage? {
        guard let (d, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: d)
    }

    private static func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    private static func lookup(term: String, entity: String, country: String,
                               title: String, artist: String, album: String) async -> URL? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            .init(name: "term", value: term),
            .init(name: "media", value: "music"),
            .init(name: "entity", value: entity),
            .init(name: "limit", value: "10"),
            .init(name: "country", value: country),
        ]
        guard let url = c.url,
              let (d, _) = try? await URLSession.shared.data(from: url),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let results = j["results"] as? [[String: Any]], !results.isEmpty else { return nil }
        let a = norm(artist), t = norm(title), al = norm(album)
        func score(_ r: [String: Any]) -> Int {
            var s = 0
            let ra = norm(r["artistName"] as? String ?? ""), rt = norm(r["trackName"] as? String ?? "")
            let rc = norm(r["collectionName"] as? String ?? "")
            if !a.isEmpty && !ra.isEmpty && (ra.contains(a) || a.contains(ra)) { s += 3 }
            if !t.isEmpty && !rt.isEmpty && (rt.contains(t) || t.contains(rt)) { s += 2 }
            if !al.isEmpty && !rc.isEmpty && (rc.contains(al) || al.contains(rc)) { s += 2 }
            return s
        }
        guard let r = results.max(by: { score($0) < score($1) }), score(r) >= 4,
              let small = r["artworkUrl100"] as? String else { return nil }
        return URL(string: small.replacingOccurrences(of: "100x100bb", with: "1200x1200bb"))
    }
}
