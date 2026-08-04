import Foundation
import SwiftData
import SwiftUI

struct AccountView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<Place> { $0.deletedAt == nil })
    private var places: [Place]
    @Query(filter: #Predicate<Pin> { $0.deletedAt == nil })
    private var pins: [Pin]
    @Query(filter: #Predicate<UserCollection> { $0.deletedAt == nil })
    private var collections: [UserCollection]
    @Query(filter: #Predicate<PublishedList> { $0.deletedAt == nil })
    private var publishedLists: [PublishedList]

    @AppStorage(CloudKitSyncSettings.isEnabledKey) private var iCloudSyncEnabled = false
    @AppStorage(CloudKitSyncSettings.lastSyncAtKey) private var lastSyncTimestamp = 0.0
    @State private var mediaSummary = MediaStore.Summary()
    @State private var iCloudAccountAvailability: CloudKitAccountAvailability = .couldNotDetermine
    @State private var didLoadICloudAccount = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var showingDeleteConfirmation = false

    var body: some View {
        Form {
            Section("iCloud自動同期") {
                Toggle("iCloud自動同期", isOn: iCloudSyncBinding)
                    .disabled(!iCloudActionsAvailable || isWorking)
                LabeledContent("状態", value: iCloudStatusTitle)
                Text(iCloudStatusMessage)
                    .font(.az(12))
                    .foregroundStyle(.secondary)
                LabeledContent("同期対象", value: formattedMegabytes(localSyncBytes))
                LabeledContent("最終同期", value: lastSyncTitle)
                Button {
                    syncNow()
                } label: {
                    Label("今すぐ同期", systemImage: "icloud.and.arrow.up")
                }
                .disabled(!iCloudActionsAvailable || isWorking)

                Button {
                    restoreFromICloud()
                } label: {
                    Label("iCloudから復元", systemImage: "icloud.and.arrow.down")
                }
                .disabled(!iCloudActionsAvailable || isWorking)

                Button(role: .destructive) {
                    showingDeleteConfirmation = true
                } label: {
                    Label("iCloud上のデータを削除", systemImage: "trash")
                }
                .disabled(!iCloudActionsAvailable || isWorking)
            }

            Section("公開リスト") {
                LabeledContent("合計", value: formattedMegabytes(publicListBytes))
                Text("公開リストはPublic DBに保存されます。上の削除ボタンでは取り下げません。")
                    .font(.az(12))
                    .foregroundStyle(.secondary)
                if publicVersionedLists.isEmpty {
                    Text("なし")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(publicVersionedLists, id: \.id) { list in
                        LabeledContent(list.title, value: "v\(list.publicVersionNumber) / \(formattedMegabytes(estimatedPublicListBytes(list)))")
                            .lineLimit(1)
                    }
                }
            }
        }
        .navigationTitle("データ管理")
        .task {
            CloudKitSyncSettings.migrateLegacyBackupSetting()
            refreshSummaries()
            await refreshICloudAccountAvailability()
            await syncOnOpenIfNeeded()
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        }
        .confirmationDialog(
            "iCloud上の同期データを削除しますか？",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("iCloud上のデータを削除", role: .destructive) {
                deletePrivateICloudData()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("CloudKit Private DBのバックアップ/同期データとメディアを削除します。公開済みリストは削除されません。")
        }
    }

    private var iCloudActionsAvailable: Bool {
        didLoadICloudAccount && iCloudAccountAvailability.isAvailable
    }

    private var iCloudSyncBinding: Binding<Bool> {
        Binding(
            get: { iCloudSyncEnabled },
            set: { newValue in
                guard iCloudActionsAvailable else {
                    iCloudSyncEnabled = false
                    return
                }
                iCloudSyncEnabled = newValue
                if newValue {
                    syncNow()
                }
            }
        )
    }

    private var localSyncBytes: Int64 {
        let modelBytes = Int64(max(1, pins.count + places.count + collections.count + publishedLists.count) * 1024)
        return mediaSummary.totalBytes + modelBytes
    }

    private var lastSyncTitle: String {
        guard lastSyncTimestamp > 0 else { return "未実行" }
        let date = Date(timeIntervalSince1970: lastSyncTimestamp)
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private var publicVersionedLists: [PublishedList] {
        publishedLists
            .filter { $0.publicVersionNumber > 0 }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private var publicListBytes: Int64 {
        publicVersionedLists.reduce(0) { $0 + estimatedPublicListBytes($1) }
    }

    private func refreshSummaries() {
        mediaSummary = MediaStore.summary()
    }

    private func refreshICloudAccountAvailability() async {
        iCloudAccountAvailability = await CloudKitBackupService.accountAvailability()
        didLoadICloudAccount = true
    }

    private func syncOnOpenIfNeeded() async {
        guard iCloudActionsAvailable, iCloudSyncEnabled else { return }
        await CloudKitSyncService.syncIfEnabled(context: context, trigger: .appLaunch)
        refreshSummaries()
    }

    private func syncNow() {
        isWorking = true
        Task {
            do {
                let result = try await CloudKitSyncService.syncNow(context: context, trigger: .manual)
                refreshSummaries()
                message = result.message
            } catch {
                message = shortErrorMessage(error)
            }
            isWorking = false
        }
    }

    private func restoreFromICloud() {
        isWorking = true
        Task {
            do {
                let result = try await CloudKitSyncService.restoreLatest(context: context)
                refreshSummaries()
                message = result.message
            } catch {
                message = shortErrorMessage(error)
            }
            isWorking = false
        }
    }

    private func deletePrivateICloudData() {
        isWorking = true
        Task {
            do {
                let result = try await CloudKitSyncService.deletePrivateData()
                iCloudSyncEnabled = false
                refreshSummaries()
                message = "\(result.message)。iCloud自動同期はオフにしました。"
            } catch {
                message = shortErrorMessage(error)
            }
            isWorking = false
        }
    }

    private var iCloudStatusTitle: String {
        guard didLoadICloudAccount else { return "確認中" }
        switch iCloudAccountAvailability {
        case .available:
            return "利用できます"
        case .noAccount:
            return "iCloudにサインインしていません"
        case .restricted:
            return "制限中"
        case .temporarilyUnavailable:
            return "一時的に利用できません"
        case .couldNotDetermine:
            return "確認できません"
        }
    }

    private var iCloudStatusMessage: String {
        guard didLoadICloudAccount else {
            return "このiPhoneのiCloud状態を確認しています。"
        }
        switch iCloudAccountAvailability {
        case .available:
            return iCloudSyncEnabled
            ? "このiPhoneでサインイン中のiCloudへ自動保存します。普段の保存先はこのiPhone内です。"
            : "オンにすると、このiPhoneでサインイン中のiCloudへ自動保存します。"
        case .noAccount:
            return "設定アプリでApple Accountにサインインすると使えます。"
        case .restricted:
            return "スクリーンタイムや管理プロファイルによりiCloudが制限されています。"
        case .temporarilyUnavailable:
            return "iCloudが一時的に利用できません。少し時間を置いてからもう一度試してください。"
        case .couldNotDetermine:
            return "通信状態やiCloud設定を確認してから、もう一度開いてください。"
        }
    }

    private func shortErrorMessage(_ error: Error) -> String {
        let text = error.localizedDescription
        return text.isEmpty ? "iCloud操作に失敗しました" : text
    }

    private func estimatedPublicListBytes(_ list: PublishedList) -> Int64 {
        var bytes = list.title.utf8.count
        bytes += list.summary.utf8.count
        bytes += list.theme.utf8.count
        bytes += list.emoji.utf8.count
        bytes += list.colorHex.utf8.count
        bytes += list.creatorDisplayName.utf8.count
        bytes += list.creatorHandle.utf8.count
        for spot in list.activeSpots {
            bytes += spot.name.utf8.count
            bytes += spot.publicNote.utf8.count
            bytes += (spot.category?.rawValue.utf8.count ?? 0)
            bytes += (spot.mapItemIdentifier?.utf8.count ?? 0)
            bytes += (spot.pointOfInterestCategory?.utf8.count ?? 0)
            bytes += 96
        }
        return Int64(max(bytes, 1))
    }

    private func formattedMegabytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        let megabytes = Double(bytes) / 1_048_576
        if megabytes < 0.01 {
            return "0.01 MB"
        }
        return String(format: "%.2f MB", megabytes)
    }
}
