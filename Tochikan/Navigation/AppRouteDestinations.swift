import SwiftData
import SwiftUI

extension View {
    func withAppNavigationDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            AppRouteDestinationView(route: route)
        }
    }
}

private struct AppRouteDestinationView: View {
    let route: Route

    var body: some View {
        switch route {
        case .pinDetail(let pinId):
            PinDetailView(pinId: pinId)
        case .place(let placeId):
            PlaceView(placeId: placeId)
        case .dayDetail(let date):
            DayDetailView(date: date)
        case .account:
            AccountView()
        case .collectionDetail(let collectionId):
            CollectionDetailRouteView(collectionId: collectionId)
        case .publishedListDetail(let listId):
            PublishedListDetailView(listId: listId)
        case .listRun(let runId):
            PublishedListRunView(runId: runId)
        }
    }
}

private struct CollectionDetailRouteView: View {
    @Query private var collections: [UserCollection]

    init(collectionId: UUID) {
        let targetId = collectionId
        _collections = Query(filter: #Predicate<UserCollection> { collection in
            collection.id == targetId && collection.deletedAt == nil
        })
    }

    var body: some View {
        if let collection = collections.first {
            CollectionDetailView(collection: collection)
        } else {
            ContentUnavailableView("リストが見つかりません", systemImage: "list.bullet.rectangle")
        }
    }
}
