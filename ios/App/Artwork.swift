import UIKit

/// 차가 알려 준 곡 제목·아티스트로 애플 iTunes 검색에서 앨범 자켓을 찾아옴
/// - 통신이 잠깐 안 될 때(주행 중 흔함)는 '없음'으로 못박지 않고 몇 번 다시 찾음
/// - 같은 앨범의 다음 곡은 앨범 자켓을 그대로 씀
enum Artwork {
    private static var cache: [String: UIImage] = [:]
    private static var albumCache: [String: UIImage] = [:]
    private static var missing: Set<String> = []      // 검색은 됐는데 결과가 없던 곡만

    private enum Found { case image(UIImage), none, netError }

    static func fetch(title: String, artist: String, album: String, done: @escaping (UIImage?, String) -> Void) {
        let key = "\(artist)|\(title)"
        let akey = album.isEmpty ? "" : "\(artist)|\(album)"
        if let img = cache[key] { done(img, ""); return }
        if !akey.isEmpty, let img = albumCache[akey] { done(img, ""); return }
        if title.isEmpty { done(nil, "제목 없음"); return }
        if missing.contains(key) { done(nil, "검색 결과 없음(앞서 확인)"); return }
        Task {
            var tries = 0
            while true {
                tries += 1
                switch await search(title: title, artist: artist, album: album) {
                case .image(let img):
                    await MainActor.run {
                        cache[key] = img
                        if !akey.isEmpty { albumCache[akey] = img }
                        done(img, "")
                    }
                    return
                case .none:
                    await MainActor.run { missing.insert(key); done(nil, "검색 결과 없음") }
                    return
                case .netError:
                    if tries >= 5 { await MainActor.run { done(nil, "통신 안 됨(\(tries)번 시도)") }; return }
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                }
            }
        }
    }

    /// 미국 스토어 → 한국 스토어 → 앨범 이름 순서로 찾음
    private static func search(title: String, artist: String, album: String) async -> Found {
        var net = false
        for country in ["US", "KR"] {
            switch await lookup(term: "\(artist) \(title)", entity: "song", country: country, title: title, artist: artist, album: album) {
            case .url(let u): if let img = await load(u) { return .image(img) } else { net = true }
            case .netError: net = true
            case .none: break
            }
        }
        if !album.isEmpty {
            for country in ["US", "KR"] {
                switch await lookup(term: "\(artist) \(album)", entity: "album", country: country, title: "", artist: artist, album: album) {
                case .url(let u): if let img = await load(u) { return .image(img) } else { net = true }
                case .netError: net = true
                case .none: break
                }
            }
        }
        return net ? .netError : .none
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 8
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    private static func load(_ url: URL) async -> UIImage? {
        guard let (d, _) = try? await session.data(from: url) else { return nil }
        return UIImage(data: d)
    }

    private static func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    private enum Lookup { case url(URL), none, netError }

    private static func lookup(term: String, entity: String, country: String,
                               title: String, artist: String, album: String) async -> Lookup {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            .init(name: "term", value: term),
            .init(name: "media", value: "music"),
            .init(name: "entity", value: entity),
            .init(name: "limit", value: "10"),
            .init(name: "country", value: country),
        ]
        guard let url = c.url else { return .none }
        guard let (d, _) = try? await session.data(from: url),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return .netError }
        guard let results = j["results"] as? [[String: Any]], !results.isEmpty else { return .none }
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
              let small = r["artworkUrl100"] as? String,
              let u = URL(string: small.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")) else { return .none }
        return .url(u)
    }
}
