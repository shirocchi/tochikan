import Foundation

// MARK: - データの語彙(地図SDK非依存)
//
// 設計方針:
//   - rawValue は必ず String。将来 Web/共有で JSON にシリアライズしても意味が壊れない。
//   - 全て Codable・CaseIterable。AI の @Generable で「この中から選べ」と型で強制できる。

/// ピンを立てた意図。`memo` が種類不明の受け皿(catch-all / default)。
enum PinKind: String, Codable, CaseIterable {
    case wishlist     // 行きたい・気になる(未訪問)
    case visited      // 行った・体験した
    case recommend    // おすすめしたい
    case memo         // 種類不明の受け皿(default)
}

/// Place がどの情報源で作られた/確定されたか。
enum PlaceSource: String, Codable {
    case manual
    case nearbyPin
    case mapKitSuggested
    case mapKitConfirmed
    case aiSuggested
}

/// 場所の大分類。基本は AI が付与し、その場で人が直せる(`LabelSource` で由来を記録)。
enum PinCategory: String, Codable, CaseIterable {
    // App-owned broad categories kept for existing data and Tochikan-specific labels.
    case food         // 飲食(店・カフェ・屋台)
    case shop         // 買い物
    case scenery      // 景観・眺め
    case nature       // 自然(公園・川・木)
    case culture      // 文化・歴史(寺社・建築・アート)
    case facility     // 施設(トイレ・休憩・駅)
    case street       // 通り・路地そのものの雰囲気
    case person       // 人物(写っている人)
    case other

    // MapKit MKPointOfInterestCategory coverage. These raw values intentionally stay
    // app-level camelCase; the MKPOICategory* raw strings live in PinCategory+MapKit.
    case animalService
    case airport
    case airportTerminal
    case amusementPark
    case aquarium
    case atm
    case automotiveDealership
    case automotiveRepair
    case bakery
    case bank
    case baseball
    case basketball
    case beach
    case beauty
    case bowling
    case brewery
    case cafe
    case campground
    case carRental
    case castle
    case commercialVehicleDealership
    case conventionCenter
    case distillery
    case evCharger
    case fairground
    case fireStation
    case fishing
    case fitnessCenter
    case foodMarket
    case fortress
    case gasStation
    case golf
    case goKart
    case hiking
    case hospital
    case hotel
    case informationBooth
    case kayaking
    case landmark
    case laundry
    case library
    case mailbox
    case marina
    case miniGolf
    case motorbikeDealership
    case movieTheater
    case museum
    case musicVenue
    case nationalMonument
    case nationalPark
    case nightlife
    case park
    case parking
    case pharmacy
    case picnicArea
    case planetarium
    case police
    case postOffice
    case publicTransport
    case rangerStation
    case restArea
    case restaurant
    case restroom
    case rockClimbing
    case rvPark
    case scenicView
    case school
    case skatePark
    case skating
    case skiing
    case soccer
    case spa
    case stadium
    case store
    case surfing
    case swimming
    case tennis
    case theater
    case ticketOffice
    case university
    case visitorCenter
    case winery
    case volleyball
    case zoo
}

/// 写真の撮影スタイル。BeReal 風の前後同時撮影をペアで表現する。
enum PhotoCaptureStyle: String, Codable {
    case single       // 通常の1枚
    case dualBack     // 前後同時撮影の背面(既定では大きく表示)
    case dualFront    // 前後同時撮影の前面(既定では小窓表示)
}

/// ラベル(カテゴリ・タグ)の由来。AI 提案の再生成・精度改善のために必須。
enum LabelSource: String, Codable {
    case ai           // AI が付けた(未確認)
    case userEdited   // 人が修正した
    case confirmed    // 人が承認した
}

/// その土地に対する立場。身元(authorId)とは別物。
/// 同じ人でも地元では .local、旅先では .traveler。
enum Perspective: String, Codable {
    case local        // 地元民・生活者目線
    case traveler     // 旅行者・よそ者目線
}

/// 公開範囲。MVP では全て .private。`public` のピンだけ将来サーバへ同期する。
enum Visibility: String, Codable {
    case `private`    // 自分だけ
    case friends      // 限定共有
    case `public`     // 全体公開(投稿)
}

/// 逆ジオコーディング(座標→住所)の状態。座標は即保存、住所は後から非同期で埋める。
enum GeocodeStatus: String, Codable {
    case pending      // 座標だけ保存済、住所未取得
    case resolved     // 住所取得済
    case failed       // 取得失敗(オフライン等)→ 後でリトライ
}
