import SwiftUI

struct VisitPhotoCard<Media: View>: View {
    let title: String
    let caption: String
    let timestamp: String
    let dateText: String?
    let locationText: String?
    let categoryText: String?
    let categorySystemImage: String?
    let tags: [String]
    let cornerRadius: CGFloat
    let onTitleTap: (() -> Void)?
    private let media: Media

    init(
        title: String,
        caption: String = "",
        timestamp: String,
        dateText: String? = nil,
        locationText: String? = nil,
        categoryText: String? = nil,
        categorySystemImage: String? = nil,
        tags: [String] = [],
        cornerRadius: CGFloat = 8,
        onTitleTap: (() -> Void)? = nil,
        @ViewBuilder media: () -> Media
    ) {
        self.title = title
        self.caption = caption
        self.timestamp = timestamp
        self.dateText = dateText
        self.locationText = locationText
        self.categoryText = categoryText
        self.categorySystemImage = categorySystemImage
        self.tags = tags
        self.cornerRadius = cornerRadius
        self.onTitleTap = onTitleTap
        self.media = media()
    }

    var body: some View {
        ZStack {
            media
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            LinearGradient(
                colors: [
                    .black.opacity(0.76),
                    .black.opacity(0.18),
                    .clear,
                    .black.opacity(0.38),
                    .black.opacity(0.82)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .aspectRatio(VisitPhotoLayout.photoAspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(alignment: .top) {
            topOverlay
                .padding(16)
        }
        .overlay(alignment: .bottom) {
            bottomOverlay
                .padding(16)
        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(.white.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 14, y: 7)
    }

    private var topOverlay: some View {
        HStack(alignment: .top, spacing: 12) {
            titleContent
                .layoutPriority(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(timestamp)
                    .font(.az(20, .bold))
                    .monospacedDigit()
                if let dateText, !dateText.isEmpty {
                    Text(dateText)
                        .font(.az(11, .bold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .shadow(color: .black.opacity(0.52), radius: 6, y: 3)
    }

    @ViewBuilder
    private var titleContent: some View {
        if let onTitleTap {
            Button(action: onTitleTap) {
                titleLabel
            }
            .buttonStyle(.plain)
        } else {
            titleLabel
        }
    }

    private var titleLabel: some View {
        Text(title)
            .font(.az(27, .bold))
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.72)
            .multilineTextAlignment(.leading)
    }

    private var bottomOverlay: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !trimmedCaption.isEmpty {
                Text(trimmedCaption)
                    .font(.az(21, .bold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .minimumScaleFactor(0.78)
            }

            metadataLine

            if !tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(tags.prefix(3)), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.az(11, .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .shadow(color: .black.opacity(0.55), radius: 6, y: 3)
    }

    private var metadataLine: some View {
        HStack(spacing: 8) {
            if let categoryText, !categoryText.isEmpty {
                Label(categoryText, systemImage: categorySystemImage ?? "tag.fill")
                    .font(.az(11, .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
            }

            if let locationText, !locationText.isEmpty {
                Label(locationText, systemImage: "mappin.and.ellipse")
                    .font(.az(11, .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    private var trimmedCaption: String {
        caption.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
