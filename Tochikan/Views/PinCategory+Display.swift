import SwiftUI

/// カテゴリの表示属性(地図マーカー・ラベル用)。色やアイコンは後で自由に調整可能。
extension PinCategory {
    var symbolName: String {
        switch self {
        case .food, .restaurant, .cafe, .bakery, .foodMarket, .brewery, .winery, .distillery, .nightlife:
            return "fork.knife"
        case .shop, .store, .beauty, .laundry, .animalService:
            return "bag"
        case .scenery, .scenicView, .landmark, .nationalMonument:
            return "binoculars"
        case .nature, .park, .nationalPark, .beach, .campground, .marina, .hiking, .fishing, .kayaking, .picnicArea, .rangerStation:
            return "leaf"
        case .culture, .museum, .library, .theater, .movieTheater, .musicVenue, .castle, .fortress, .planetarium:
            return "building.columns"
        case .facility, .restroom, .informationBooth, .visitorCenter, .conventionCenter, .ticketOffice:
            return "mappin.and.ellipse"
        case .street:
            return "road.lanes"
        case .person:
            return "person.fill"
        case .airport, .airportTerminal:
            return "airplane"
        case .publicTransport:
            return "tram.fill"
        case .parking:
            return "parkingsign"
        case .gasStation, .evCharger, .automotiveRepair, .automotiveDealership, .commercialVehicleDealership, .motorbikeDealership, .carRental:
            return "car.fill"
        case .hospital, .pharmacy, .spa:
            return "cross.case.fill"
        case .bank, .atm:
            return "banknote"
        case .police, .fireStation:
            return "shield.fill"
        case .school, .university:
            return "graduationcap.fill"
        case .postOffice, .mailbox:
            return "envelope.fill"
        case .hotel, .restArea, .rvPark:
            return "bed.double.fill"
        case .amusementPark, .aquarium, .fairground, .zoo, .goKart:
            return "sparkles"
        case .fitnessCenter, .stadium, .baseball, .basketball, .bowling, .golf, .miniGolf, .rockClimbing, .skatePark, .skating, .skiing, .soccer, .surfing, .swimming, .tennis, .volleyball:
            return "figure.run"
        case .other:
            return "mappin"
        }
    }

    var tint: Color {
        switch self {
        case .food, .restaurant, .cafe, .bakery, .foodMarket, .brewery, .winery, .distillery, .nightlife:
            return .orange
        case .shop, .store, .beauty, .laundry, .animalService:
            return .pink
        case .scenery, .scenicView, .landmark, .nationalMonument:
            return .teal
        case .nature, .park, .nationalPark, .beach, .campground, .marina, .hiking, .fishing, .kayaking, .picnicArea, .rangerStation:
            return .green
        case .culture, .museum, .library, .theater, .movieTheater, .musicVenue, .castle, .fortress, .planetarium:
            return .purple
        case .facility, .restroom, .informationBooth, .visitorCenter, .conventionCenter, .ticketOffice:
            return .blue
        case .street:
            return .brown
        case .person:
            return .indigo
        case .airport, .airportTerminal, .publicTransport, .parking, .gasStation, .evCharger, .automotiveRepair, .automotiveDealership, .commercialVehicleDealership, .motorbikeDealership, .carRental:
            return .blue
        case .hospital, .pharmacy, .spa, .police, .fireStation:
            return .red
        case .bank, .atm, .postOffice, .mailbox, .school, .university:
            return .cyan
        case .hotel, .restArea, .rvPark:
            return .mint
        case .amusementPark, .aquarium, .fairground, .zoo, .goKart:
            return .yellow
        case .fitnessCenter, .stadium, .baseball, .basketball, .bowling, .golf, .miniGolf, .rockClimbing, .skatePark, .skating, .skiing, .soccer, .surfing, .swimming, .tennis, .volleyball:
            return .indigo
        case .other:
            return .gray
        }
    }

    var label: String {
        Self.labels[self] ?? rawValue
    }

    private static let labels: [PinCategory: String] = [
        .food: "飲食",
        .shop: "買い物",
        .scenery: "景観",
        .nature: "自然",
        .culture: "文化・歴史",
        .facility: "施設",
        .street: "通り",
        .person: "人物",
        .other: "その他",
        .animalService: "動物サービス",
        .airport: "空港",
        .airportTerminal: "空港ターミナル",
        .amusementPark: "遊園地",
        .aquarium: "水族館",
        .atm: "ATM",
        .automotiveDealership: "自動車販売",
        .automotiveRepair: "自動車修理",
        .bakery: "パン屋",
        .bank: "銀行",
        .baseball: "野球",
        .basketball: "バスケットボール",
        .beach: "ビーチ",
        .beauty: "美容",
        .bowling: "ボウリング",
        .brewery: "ブルワリー",
        .cafe: "カフェ",
        .campground: "キャンプ場",
        .carRental: "レンタカー",
        .castle: "城",
        .commercialVehicleDealership: "商用車販売",
        .conventionCenter: "コンベンション",
        .distillery: "蒸留所",
        .evCharger: "EV充電",
        .fairground: "催事場",
        .fireStation: "消防署",
        .fishing: "釣り",
        .fitnessCenter: "フィットネス",
        .foodMarket: "食料品店",
        .fortress: "要塞",
        .gasStation: "ガソリンスタンド",
        .golf: "ゴルフ",
        .goKart: "ゴーカート",
        .hiking: "ハイキング",
        .hospital: "病院",
        .hotel: "ホテル",
        .informationBooth: "案内所",
        .kayaking: "カヤック",
        .landmark: "ランドマーク",
        .laundry: "ランドリー",
        .library: "図書館",
        .mailbox: "ポスト",
        .marina: "マリーナ",
        .miniGolf: "ミニゴルフ",
        .motorbikeDealership: "バイク販売",
        .movieTheater: "映画館",
        .museum: "美術館・博物館",
        .musicVenue: "ライブ会場",
        .nationalMonument: "国定記念物",
        .nationalPark: "国立公園",
        .nightlife: "ナイトライフ",
        .park: "公園",
        .parking: "駐車場",
        .pharmacy: "薬局",
        .picnicArea: "ピクニックエリア",
        .planetarium: "プラネタリウム",
        .police: "警察",
        .postOffice: "郵便局",
        .publicTransport: "公共交通",
        .rangerStation: "レンジャーステーション",
        .restArea: "休憩所",
        .restaurant: "レストラン",
        .restroom: "トイレ",
        .rockClimbing: "クライミング",
        .rvPark: "RVパーク",
        .scenicView: "展望地",
        .school: "学校",
        .skatePark: "スケートパーク",
        .skating: "スケート",
        .skiing: "スキー",
        .soccer: "サッカー",
        .spa: "スパ",
        .stadium: "スタジアム",
        .store: "店",
        .surfing: "サーフィン",
        .swimming: "水泳",
        .tennis: "テニス",
        .theater: "劇場",
        .ticketOffice: "チケット売場",
        .university: "大学",
        .visitorCenter: "ビジターセンター",
        .winery: "ワイナリー",
        .volleyball: "バレーボール",
        .zoo: "動物園"
    ]
}

extension Pin {
    /// 一覧・地図・詳細で使う表示名。AIタイトル → コメント → 無題 の順。
    var displayName: String {
        if let title = aiTitle, !title.isEmpty { return title }
        return comment.isEmpty ? "(無題)" : comment
    }
}
