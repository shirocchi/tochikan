import Foundation
import SwiftData

enum ListPublicationState: String, Codable, CaseIterable {
    case draft
    case ready
    case published
}

@Model
final class PublishedList {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var title: String = ""
    var summary: String = ""
    var theme: String = ""
    var emoji: String = "🗺"
    var colorHex: String = "#007AFF"

    var sourceCollectionId: UUID?
    var externalSourceId: String?
    var creatorDisplayName: String = ""
    var creatorHandle: String = ""
    var creatorAvatarEmoji: String = "👤"
    var isOfficial: Bool = false
    var publicationState: String = ListPublicationState.draft.rawValue
    var publishedAt: Date?
    var publicRecordName: String?
    var currentPublicVersionRecordName: String?
    var publicVersionNumber: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \PublishedSpot.list)
    var spots: [PublishedSpot]? = []

    @Relationship(deleteRule: .cascade, inverse: \ListRun.list)
    var runs: [ListRun]? = []

    @Relationship(deleteRule: .cascade, inverse: \PublishedListReview.list)
    var reviews: [PublishedListReview]? = []

    init(title: String, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.title = title
    }
}

extension PublishedList {
    var state: ListPublicationState {
        get { ListPublicationState(rawValue: publicationState) ?? .draft }
        set { publicationState = newValue.rawValue }
    }

    var activeSpots: [PublishedSpot] {
        (spots ?? [])
            .filter { $0.deletedAt == nil }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var activeReviews: [PublishedListReview] {
        (reviews ?? []).filter { $0.deletedAt == nil }
    }

    var averageRating: Double? {
        let ratings = activeReviews.map(\.rating).filter { $0 > 0 }
        guard !ratings.isEmpty else { return nil }
        return Double(ratings.reduce(0, +)) / Double(ratings.count)
    }
}

@Model
final class PublishedSpot {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var sourcePlaceId: UUID?
    var name: String = ""
    var publicNote: String = ""
    var location: PlaceLocation = PlaceLocation(latitude: 0, longitude: 0)
    var category: PinCategory?
    var mapItemIdentifier: String?
    var pointOfInterestCategory: String?

    var listId: UUID?
    var list: PublishedList?

    @Relationship(deleteRule: .cascade, inverse: \SpotCheckIn.spot)
    var checkIns: [SpotCheckIn]? = []

    init(name: String, location: PlaceLocation, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.name = name
        self.location = location
    }
}

@Model
final class ListRun {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var listId: UUID?
    var titleSnapshot: String = ""
    var startedAt: Date = Date()
    var completedAt: Date?
    var isMapVisible: Bool = true
    var archivedAt: Date?
    var mapAddedAt: Date = Date()

    var list: PublishedList?

    @Relationship(deleteRule: .cascade, inverse: \SpotCheckIn.run)
    var checkIns: [SpotCheckIn]? = []

    init(list: PublishedList, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.startedAt = Date()
        self.mapAddedAt = Date()
        self.listId = list.id
        self.titleSnapshot = list.title
        self.list = list
    }
}

@Model
final class SavedPublishedList {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var listId: UUID?
    var titleSnapshot: String = ""
    var summarySnapshot: String = ""
    var emojiSnapshot: String = "🗺"
    var colorHexSnapshot: String = "#007AFF"

    init(list: PublishedList, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.listId = list.id
        self.titleSnapshot = list.title
        self.summarySnapshot = list.summary
        self.emojiSnapshot = list.emoji
        self.colorHexSnapshot = list.colorHex
    }
}

extension ListRun {
    var activeCheckIns: [SpotCheckIn] {
        (checkIns ?? []).filter { $0.deletedAt == nil }
    }

    var isActiveExecution: Bool {
        deletedAt == nil && archivedAt == nil && completedAt == nil
    }

    var isVisibleOnMap: Bool {
        isActiveExecution
    }

    func checkIn(for spot: PublishedSpot) -> SpotCheckIn? {
        activeCheckIns.first { $0.spotId == spot.id }
    }

    func isCheckedIn(_ spot: PublishedSpot) -> Bool {
        checkIn(for: spot) != nil
    }

    var checkedInSpotIds: Set<UUID> {
        Set(activeCheckIns.map(\.spotId))
    }
}

@Model
final class SpotCheckIn {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var runId: UUID?
    var spotId: UUID = UUID()
    var localPinId: UUID?
    var checkedInAt: Date = Date()

    var run: ListRun?
    var spot: PublishedSpot?
    var pin: Pin?

    init(run: ListRun, spot: PublishedSpot, pin: Pin, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.checkedInAt = Date()
        self.runId = run.id
        self.spotId = spot.id
        self.localPinId = pin.id
        self.run = run
        self.spot = spot
        self.pin = pin
    }
}

@Model
final class PublishedListReview {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var listId: UUID?
    var rating: Int = 0
    var comment: String = ""

    var list: PublishedList?

    init(list: PublishedList, authorId: UUID, rating: Int, comment: String = "") {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.listId = list.id
        self.rating = rating
        self.comment = comment
        self.list = list
    }
}
