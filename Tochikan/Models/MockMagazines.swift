import Foundation
import CoreLocation

struct MockMagazine: Identifiable {
    let id: String
    let title: String
    let dateString: String
    let imageName: String
    let summary: String
    let emoji: String
    let colorHex: String
    let places: [MockMagazinePlace]
}

struct MockMagazinePlace: Identifiable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let comment: String
}

// ダミーデータ群
let mockMagazines: [MockMagazine] = []
