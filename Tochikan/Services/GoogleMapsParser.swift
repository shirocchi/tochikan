import Foundation
import CoreLocation

enum GoogleMapsParser {
    /// 与えられた URL（ショートURLまたはロングURL）から、場所名と座標を非同期に抽出する
    static func extractInfo(from url: URL) async throws -> (name: String?, coordinate: CLLocationCoordinate2D?) {
        // 1. リダイレクト解決 (URLSessionは自動でリダイレクトを追跡し、最終的なレスポンスURLを返す)
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD" // ボディは不要なのでHEADで高速化
        
        // ユーザーエージェントをPCのものにすると /place/ などのロングURLに確実にリダイレクトされやすい
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let finalURL = response.url else { return (nil, nil) }
        
        let urlString = finalURL.absoluteString
        
        // 2. 正規表現でパース
        var coordinate: CLLocationCoordinate2D? = nil
        // 座標の抽出: @35.681236,139.767125 など
        if let range = urlString.range(of: "@(-?\\d+\\.\\d+),(-?\\d+\\.\\d+)", options: .regularExpression) {
            let match = urlString[range]
            let comps = match.dropFirst().split(separator: ",")
            if comps.count >= 2, let lat = Double(comps[0]), let lon = Double(comps[1]) {
                coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
        }
        
        // 場所名の抽出: /place/場所名/ または ?q=場所名 など
        var name: String? = nil
        if let range = urlString.range(of: "/place/([^/]+)/", options: .regularExpression) {
            let match = urlString[range]
            let nameStr = match.dropFirst(7).dropLast()
            name = String(nameStr).removingPercentEncoding?.replacingOccurrences(of: "+", with: " ")
        } else if let components = URLComponents(string: urlString),
                  let q = components.queryItems?.first(where: { $0.name == "q" })?.value {
            name = q.replacingOccurrences(of: "+", with: " ")
        }
        
        // 名前が座標形式そのものになってしまっている場合は nil にする
        if let n = name, n.range(of: "^-?\\d+\\.\\d+,-?\\d+\\.\\d+$", options: .regularExpression) != nil {
            name = nil
        }
        
        return (name, coordinate)
    }
}
