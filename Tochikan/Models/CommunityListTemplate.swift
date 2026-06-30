import Foundation

struct CommunityListTemplate: Identifiable, Hashable {
    let id: String
    let title: String
    let summary: String
    let theme: String
    let emoji: String
    let colorHex: String
    let creatorDisplayName: String
    let creatorHandle: String
    let creatorAvatarEmoji: String
    let isOfficial: Bool
    let spots: [CommunitySpotTemplate]

    static let samples: [CommunityListTemplate] = [
        CommunityListTemplate(
            id: "community-jimbocho-books-curry",
            title: "神保町、古本とカレーの半日",
            summary: "古本街をゆっくり歩いて、最後にカレーで締める小さな回遊リスト。",
            theme: "古本街 / カレー / 半日散歩",
            emoji: "📚",
            colorHex: "#8E5A2A",
            creatorDisplayName: "mika",
            creatorHandle: "@books_and_curry",
            creatorAvatarEmoji: "📖",
            isOfficial: false,
            spots: [
                CommunitySpotTemplate(
                    name: "神保町駅まわり",
                    note: "最初に集合しやすい起点。地上に出たら古本街へ。",
                    latitude: 35.69593,
                    longitude: 139.75764,
                    address: "東京都千代田区神田神保町",
                    category: .publicTransport
                ),
                CommunitySpotTemplate(
                    name: "靖国通りの古本街",
                    note: "店先の棚を眺めながら、気になる一冊を探す。",
                    latitude: 35.69556,
                    longitude: 139.75906,
                    address: "東京都千代田区神田神保町",
                    category: .store
                ),
                CommunitySpotTemplate(
                    name: "路地の喫茶休憩",
                    note: "歩き疲れたら喫茶でひと休み。次に行く店を決める。",
                    latitude: 35.69641,
                    longitude: 139.75812,
                    address: "東京都千代田区神田神保町",
                    category: .cafe
                ),
                CommunitySpotTemplate(
                    name: "カレー店候補",
                    note: "最後はカレー。混んでいたら近くの候補に切り替える。",
                    latitude: 35.69513,
                    longitude: 139.75625,
                    address: "東京都千代田区神田神保町",
                    category: .restaurant
                )
            ]
        ),
        CommunityListTemplate(
            id: "community-yoyogi-morning-coffee",
            title: "代々木公園、朝のコーヒー散歩",
            summary: "朝の公園を歩いて、コーヒーを買って、少し座って帰るだけの気軽なリスト。",
            theme: "朝散歩 / 公園 / コーヒー",
            emoji: "☕",
            colorHex: "#2F80ED",
            creatorDisplayName: "haru",
            creatorHandle: "@morning_walk",
            creatorAvatarEmoji: "🌤",
            isOfficial: false,
            spots: [
                CommunitySpotTemplate(
                    name: "代々木公園入口",
                    note: "朝の空気に切り替える場所。ここからゆっくり歩く。",
                    latitude: 35.67174,
                    longitude: 139.69494,
                    address: "東京都渋谷区代々木神園町",
                    category: .park
                ),
                CommunitySpotTemplate(
                    name: "中央広場まわり",
                    note: "人が少ない時間にベンチを探す。",
                    latitude: 35.67103,
                    longitude: 139.69221,
                    address: "東京都渋谷区代々木神園町",
                    category: .park
                ),
                CommunitySpotTemplate(
                    name: "コーヒースタンド候補",
                    note: "散歩の帰りに寄る用。テイクアウト前提。",
                    latitude: 35.66919,
                    longitude: 139.70031,
                    address: "東京都渋谷区富ヶ谷",
                    category: .cafe
                )
            ]
        ),
        CommunityListTemplate(
            id: "official-nakameguro-night-bites",
            title: "中目黒、夜ごはんの寄り道",
            summary: "駅から少し歩いて、川沿いと小さな飲食店をゆるく回る夜の候補集。",
            theme: "夜ごはん / 川沿い / 寄り道",
            emoji: "🍷",
            colorHex: "#D14D72",
            creatorDisplayName: "Tochikan編集部",
            creatorHandle: "@tochikan",
            creatorAvatarEmoji: "🗺",
            isOfficial: true,
            spots: [
                CommunitySpotTemplate(
                    name: "中目黒駅まわり",
                    note: "集合しやすい起点。ここから目黒川方面へ。",
                    latitude: 35.64430,
                    longitude: 139.69918,
                    address: "東京都目黒区上目黒",
                    category: .publicTransport
                ),
                CommunitySpotTemplate(
                    name: "目黒川沿い",
                    note: "夜の雰囲気を見ながら、混み具合で店を選ぶ。",
                    latitude: 35.64600,
                    longitude: 139.70030,
                    address: "東京都目黒区青葉台",
                    category: .scenicView
                ),
                CommunitySpotTemplate(
                    name: "小さなビストロ候補",
                    note: "席が空いていたら入るくらいの気軽な候補。",
                    latitude: 35.64668,
                    longitude: 139.69837,
                    address: "東京都目黒区上目黒",
                    category: .restaurant
                ),
                CommunitySpotTemplate(
                    name: "締めの甘いもの候補",
                    note: "食後に少し歩いて寄る用。",
                    latitude: 35.64521,
                    longitude: 139.70158,
                    address: "東京都目黒区青葉台",
                    category: .bakery
                )
            ]
        )
    ]
}

struct CommunitySpotTemplate: Hashable {
    let name: String
    let note: String
    let latitude: Double
    let longitude: Double
    let address: String
    let category: PinCategory
}
