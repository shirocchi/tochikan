import SwiftUI
import MapKit

/// 地図の詳細設定(POIカテゴリ・交通量・muted)。設定は @AppStorage で永続化。
struct MapSettingsView: View {
    @AppStorage("poiMode") private var poiMode = "custom"          // all / none / custom
    @AppStorage("poiCustomCSV") private var poiCustomCSV = "publicTransport,park"
    @AppStorage("mapTraffic") private var mapTraffic = false
    @AppStorage("mapMuted") private var mapMuted = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("施設ラベル(POI)") {
                    Picker("表示", selection: $poiMode) {
                        Text("すべて").tag("all")
                        Text("カスタム").tag("custom")
                        Text("非表示").tag("none")
                    }
                    .pickerStyle(.segmented)
                }

                if poiMode == "custom" {
                    Section("表示するカテゴリ") {
                        ForEach(MapPOICatalog.items, id: \.raw) { item in
                            Toggle(item.label, isOn: binding(for: item.raw))
                        }
                    }
                }

                Section("地図の見た目") {
                    Toggle("交通量(渋滞)を表示", isOn: $mapTraffic)
                    Toggle("地図を控えめにする", isOn: $mapMuted)
                }
            }
            .navigationTitle("地図設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                }
            }
        }
    }

    private func selected() -> Set<String> {
        Set(poiCustomCSV.split(separator: ",").map(String.init))
    }

    private func binding(for raw: String) -> Binding<Bool> {
        Binding(
            get: { selected().contains(raw) },
            set: { on in
                var s = selected()
                if on { s.insert(raw) } else { s.remove(raw) }
                poiCustomCSV = s.sorted().joined(separator: ",")
            }
        )
    }
}

/// 街歩きで使いそうな POI カテゴリの一覧(rawValue と日本語ラベル)。
enum MapPOICatalog {
    static let items: [(raw: String, label: String)] = [
        (MKPointOfInterestCategory.cafe.rawValue, "カフェ"),
        (MKPointOfInterestCategory.restaurant.rawValue, "レストラン"),
        (MKPointOfInterestCategory.bakery.rawValue, "パン屋"),
        (MKPointOfInterestCategory.foodMarket.rawValue, "食料品店"),
        (MKPointOfInterestCategory.store.rawValue, "店"),
        (MKPointOfInterestCategory.nightlife.rawValue, "バー・ナイトライフ"),
        (MKPointOfInterestCategory.museum.rawValue, "美術館・博物館"),
        (MKPointOfInterestCategory.library.rawValue, "図書館"),
        (MKPointOfInterestCategory.park.rawValue, "公園"),
        (MKPointOfInterestCategory.nationalPark.rawValue, "国立公園"),
        (MKPointOfInterestCategory.beach.rawValue, "ビーチ"),
        (MKPointOfInterestCategory.publicTransport.rawValue, "駅・公共交通"),
        (MKPointOfInterestCategory.hotel.rawValue, "ホテル"),
        (MKPointOfInterestCategory.hospital.rawValue, "病院"),
        (MKPointOfInterestCategory.pharmacy.rawValue, "薬局"),
        (MKPointOfInterestCategory.gasStation.rawValue, "ガソリンスタンド"),
        (MKPointOfInterestCategory.parking.rawValue, "駐車場"),
        (MKPointOfInterestCategory.restroom.rawValue, "トイレ"),
    ]

    static func categories(from csv: String) -> [MKPointOfInterestCategory] {
        csv.split(separator: ",").map { MKPointOfInterestCategory(rawValue: String($0)) }
    }
}
