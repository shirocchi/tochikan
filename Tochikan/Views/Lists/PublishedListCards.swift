import SwiftUI

struct ListCoverCard: View {
    let emoji: String
    let title: String
    let subtitle: String
    let colorHex: String
    let state: PublishedListUserState
    let checkedCount: Int
    let totalCount: Int
    let footer: String

    private var color: Color {
        Color(hex: colorHex)
    }

    private var progressText: String {
        totalCount == 0 ? "0か所" : "\(checkedCount)/\(totalCount)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Text(emoji)
                        .font(.az(30))
                    Spacer()
                    if state != .notAdded {
                        Image(systemName: state.systemImage)
                            .font(.az(13, .bold))
                            .foregroundStyle(state == .completed ? Color.green : color)
                    }
                }

                Spacer(minLength: 10)

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.az(17, .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.az(11, .bold))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 4)

                HStack {
                    Text(progressText)
                    Spacer()
                    Text(state == .notAdded ? "\(totalCount)か所" : state.label)
                }
                .font(.az(11, .bold))
                .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(width: 156, height: 214)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color.opacity(0.28))
                    .frame(width: 4)
                    .padding(.vertical, 7)
                    .padding(.trailing, 6)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(color.opacity(0.22), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.10), radius: 10, x: 0, y: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.az(13, .bold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                if !footer.isEmpty {
                    Text(footer)
                        .font(.az(11))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 156, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)、\(state.label)、\(progressText)")
    }
}

struct ListDetailCoverCard: View {
    let emoji: String
    let title: String
    let subtitle: String
    let colorHex: String
    let state: PublishedListUserState
    let checkedCount: Int
    let totalCount: Int

    private var color: Color {
        Color(hex: colorHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                Text(emoji)
                    .font(.az(44))
                Spacer()
                Label(state.label, systemImage: state.systemImage)
                    .font(.az(11, .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.24), in: Capsule())
            }

            Spacer()

            VStack(alignment: .leading, spacing: 9) {
                Text(title)
                    .font(.az(28, .bold))
                    .foregroundStyle(.white)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.az(14, .bold))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(3)
                }
            }

            Spacer(minLength: 6)

            HStack {
                Text(totalCount == 0 ? "0か所" : "\(checkedCount)/\(totalCount)")
                Spacer()
                Text("\(totalCount)か所")
            }
            .font(.az(13, .bold))
            .foregroundStyle(.white.opacity(0.70))
        }
        .padding(20)
        .frame(width: 232, height: 318)
        .background(
            LinearGradient(
                colors: [
                    color.opacity(0.96),
                    color.opacity(0.72),
                    Color.black.opacity(0.68)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(.white.opacity(0.18))
                .frame(width: 5)
                .padding(.vertical, 10)
                .padding(.trailing, 8)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 24, x: 0, y: 18)
    }
}

struct PublishedSpotCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let spot: PublishedSpot
    let checkIn: SpotCheckIn?
    let colorHex: String

    private var category: PinCategory {
        spot.category ?? .other
    }

    private var checkedIn: Bool {
        checkIn != nil
    }

    private var isDark: Bool {
        colorScheme == .dark
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: checkedIn ? "checkmark.circle.fill" : category.symbolName)
                    .font(.az(18, .bold))
                    .foregroundStyle(checkedIn ? Color.green : Color(hex: colorHex))
                    .frame(width: 36, height: 36)
                    .background((checkedIn ? Color.green : Color(hex: colorHex)).opacity(isDark ? 0.26 : 0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Spacer()

                Text(checkedIn ? "行った" : "行きたい")
                    .font(.az(11, .bold))
                    .foregroundStyle(isDark ? Color.white : (checkedIn ? Color.green : Color(hex: colorHex)))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((checkedIn ? Color.green : Color(hex: colorHex)).opacity(isDark ? 0.28 : 0.12), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(spot.name)
                    .font(.az(18, .bold))
                    .foregroundStyle(isDark ? .white : .primary)
                    .lineLimit(2)

                if !spot.publicNote.isEmpty {
                    Text(spot.publicNote)
                        .font(.az(12, .bold))
                        .foregroundStyle(isDark ? .white.opacity(0.66) : .secondary)
                        .lineLimit(3)
                } else if let address = spot.location.formattedAddress {
                    Text(address)
                        .font(.az(12, .bold))
                        .foregroundStyle(isDark ? .white.opacity(0.66) : .secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            HStack {
                if let checkIn {
                    Text(checkIn.checkedInAt.formatted(date: .abbreviated, time: .shortened))
                } else {
                    Text("カードを開く")
                }
                Spacer()
                Image(systemName: "circle.fill")
            }
            .font(.az(11, .bold))
            .foregroundStyle(isDark ? Color.white.opacity(0.44) : Color.secondary.opacity(0.58))
        }
        .padding(14)
        .frame(width: 248, height: 176)
        .background(isDark ? Color.white.opacity(0.10) : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isDark ? Color.white.opacity(0.14) : Color(hex: colorHex).opacity(0.16), lineWidth: 1)
        )
    }
}
