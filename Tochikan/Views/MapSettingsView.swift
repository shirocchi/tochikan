import SwiftUI
import MapKit
import SwiftData

/// 地図の詳細設定(POIカテゴリ・交通量・muted)。設定は @AppStorage で永続化。
struct MapSettingsView: View {
    @AppStorage("poiMode") private var poiMode = "custom"          // all / none / custom
    @AppStorage("poiCustomCSV") private var poiCustomCSV = "MKPOICategoryPublicTransport,MKPOICategoryPark"
    @AppStorage("mapTraffic") private var mapTraffic = false
    @AppStorage("mapMuted") private var mapMuted = true
    @AppStorage("mapShowExecutionSpots") private var mapShowExecutionSpots = true
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<ListRun> { $0.deletedAt == nil },
           sort: \ListRun.mapAddedAt, order: .forward)
    private var runs: [ListRun]

    private var activeRuns: [ListRun] {
        runs.filter(\.isActiveExecution)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("マイリスト") {
                    Toggle("未訪問スポットを地図に表示", isOn: $mapShowExecutionSpots)

                    if activeRuns.isEmpty {
                        Text("追加済みのリストはありません")
                            .font(.az(13))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(activeRuns) { run in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(run.titleSnapshot)
                                if let list = run.list {
                                    Text("\(run.activeCheckIns.count)/\(list.activeSpots.count) か所")
                                        .font(.az(12))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Text("マイリストに追加したリストの未訪問スポットを地図に表示します。")
                        .font(.az(12))
                        .foregroundStyle(.secondary)
                }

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
        Set(poiCustomCSV.split(separator: ",").compactMap { MapPOICatalog.canonicalRawValue(String($0)) })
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
    static let items: [(raw: String, label: String)] = PinCategory.mapKitCategories.compactMap { category in
        guard let raw = category.mapKitRawValue else { return nil }
        return (raw, category.label)
    }

    static func categories(from csv: String) -> [MKPointOfInterestCategory] {
        csv.split(separator: ",")
            .compactMap { canonicalRawValue(String($0)) }
            .map { MKPointOfInterestCategory(rawValue: $0) }
    }

    static func canonicalRawValue(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("MKPOICategory") { return trimmed }
        return PinCategory(rawValue: trimmed)?.mapKitRawValue
    }
}
