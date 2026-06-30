import Foundation
import SwiftData

enum AccountProvider: String, Codable {
    case apple
}

@Model
final class UserAccount {
    var id: UUID = UUID()
    var authorId: UUID = UUID()

    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?

    var provider: String = AccountProvider.apple.rawValue
    var providerUserId: String = ""
    var displayName: String = ""
    var email: String?
    var signedInAt: Date = Date()

    init(providerUserId: String, authorId: UUID) {
        self.id = UUID()
        self.authorId = authorId
        self.createdAt = Date()
        self.updatedAt = Date()
        self.signedInAt = Date()
        self.providerUserId = providerUserId
    }
}

extension UserAccount {
    var providerKind: AccountProvider {
        get { AccountProvider(rawValue: provider) ?? .apple }
        set { provider = newValue.rawValue }
    }
}
