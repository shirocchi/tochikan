import SwiftUI
import SwiftData
import CoreLocation

struct CollectionDetailView: View {
    @Bindable var collection: UserCollection
    @Environment(\.modelContext) private var context
    
    @State private var showingEditSheet = false
    @State private var editName = ""
    @State private var editSummary = ""
    @State private var editColor = Color.blue
    @State private var editIcon = "📌"

    let commonEmojis = ["📌", "📍", "⭐", "❤️", "🍔", "☕", "🍺", "🍰", "🍜", "🍣", "🍎", "🎒", "🐶", "🐱", "📚", "💻", "🎬", "🎵", "⚽", "🚗", "✈️", "🏖", "🏕", "🗼", "🏰", "♨️", "🛍", "🎁", "🔥", "✨", "💡"]

    var body: some View {
        List {
            if let summary = collection.summary, !summary.isEmpty {
                Section {
                    Text(summary)
                        .font(.az(14))
                        .foregroundStyle(.secondary)
                }
            }
            
            if let places = collection.places, !places.isEmpty {
                ForEach(places.sorted(by: { $0.updatedAt > $1.updatedAt })) { place in
                    NavigationLink(destination: PlaceView(placeId: place.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(place.name.isEmpty ? "(名称未設定)" : place.name)
                                .font(.az(16, .bold))
                            if let address = place.location.formattedAddress {
                                Text(address)
                                    .font(.az(12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { indexSet in
                    var sorted = places.sorted(by: { $0.updatedAt > $1.updatedAt })
                    for i in indexSet {
                        let p = sorted[i]
                        collection.places?.removeAll(where: { $0.id == p.id })
                    }
                    collection.updatedAt = Date()
                    try? context.save()
                }
            } else {
                Text("このリストにはまだ場所が登録されていません。")
                    .font(.az(14))
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(collection.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("編集") {
                    showingEditSheet = true
                }
            }
        }
        .sheet(isPresented: $showingEditSheet) {
            NavigationStack {
                Form {
                    Section(header: Text("リストの名前")) {
                        TextField("例: カフェまとめ", text: $editName)
                    }
                    Section(header: Text("リストのテーマ（説明）")) {
                        TextField("例: 作業しやすかったカフェをまとめる", text: $editSummary)
                    }
                    Section(header: Text("外観（絵文字）")) {
                        ColorPicker("色を選択", selection: $editColor)
                        HStack {
                            Text("リストの絵文字")
                            Spacer()
                            TextField("絵文字", text: $editIcon)
                                .onChange(of: editIcon) { _, newValue in
                                    if newValue.count > 1 {
                                        editIcon = String(newValue.suffix(1))
                                    }
                                }
                                .multilineTextAlignment(.trailing)
                                .frame(width: 50)
                                .font(.title2)
                        }
                        
                        VStack(alignment: .leading) {
                            Text("よく使う絵文字から選ぶ")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(commonEmojis, id: \.self) { emoji in
                                        Text(emoji)
                                            .font(.title)
                                            .onTapGesture {
                                                editIcon = emoji
                                            }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                .navigationTitle("リストを編集")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("キャンセル") { showingEditSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            let name = editName.trimmingCharacters(in: .whitespaces)
                            if !name.isEmpty {
                                collection.name = name
                                collection.summary = editSummary.trimmingCharacters(in: .whitespaces)
                                collection.systemIconName = editIcon
                                if let hex = editColor.toHex() {
                                    collection.colorHex = hex
                                }
                                collection.updatedAt = Date()
                                do {
                                    try context.save()
                                } catch {
                                    print("CollectionDetailView save error: \(error)")
                                }
                                showingEditSheet = false
                            }
                        }
                        .disabled(editName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .onAppear {
                    editName = collection.name
                    editSummary = collection.summary ?? ""
                    editColor = Color(hex: collection.colorHex)
                    editIcon = collection.systemIconName
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}
