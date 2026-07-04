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
        cornerRadius: CGFloat = TochikanDesign.Radius.card,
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
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let sideInset = max(12, width * 0.07)
            let topInset = max(12, width * 0.07)
            let minimumInfoHeight = max(84, width * 0.22)
            let photoSide = min(
                max(80, width - sideInset * 2),
                max(80, height - topInset - minimumInfoHeight)
            )
            let infoHeight = max(0, height - topInset - photoSide)
            let photoCornerRadius = max(5, cornerRadius * 0.72)

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.white)
                .overlay(alignment: .top) {
                    media
                        .frame(width: photoSide, height: photoSide)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: photoCornerRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: photoCornerRadius, style: .continuous)
                                .stroke(.black.opacity(0.035), lineWidth: 1)
                        }
                        .padding(.top, topInset)
                }
                .overlay(alignment: .bottom) {
                    paperInfo(width: width, sideInset: sideInset)
                        .frame(height: infoHeight, alignment: .top)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(.black.opacity(0.075), lineWidth: 1)
                }
        }
        .aspectRatio(VisitPhotoLayout.paperAspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .tochikanShadow(TochikanDesign.Shadow.card)
    }

    private func paperInfo(width: CGFloat, sideInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                titleContent
                    .layoutPriority(1)

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 1) {
                    Text(timestamp)
                        .font(.az(TochikanDesign.FontSize.cardTitle, .bold))
                        .monospacedDigit()
                        .foregroundStyle(.black.opacity(0.88))
                    if let dateText, !dateText.isEmpty {
                        Text(dateText)
                            .font(.az(TochikanDesign.FontSize.smallMeta, .semibold))
                            .lineLimit(1)
                            .foregroundStyle(.black.opacity(0.45))
                    }
                }
            }

            if !trimmedCaption.isEmpty {
                Text(trimmedCaption)
                    .font(.az(TochikanDesign.FontSize.meta, .semibold))
                    .foregroundStyle(.black.opacity(0.64))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }

            metadataLine

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Text("TOCHIKAN")
                    .font(.az(9, .semibold))
                    .tracking(1.5)
                    .foregroundStyle(.black.opacity(0.34))
                Spacer(minLength: 0)
                if !tags.isEmpty {
                    Text(tags.prefix(2).map { "#\($0)" }.joined(separator: " "))
                        .font(.az(TochikanDesign.FontSize.smallMeta, .semibold))
                        .foregroundStyle(.black.opacity(0.42))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .padding(.horizontal, sideInset)
        .padding(.top, max(8, width * 0.034))
        .padding(.bottom, max(8, width * 0.03))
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
            .font(.az(22, .bold))
            .foregroundStyle(.black.opacity(0.92))
            .lineLimit(1)
            .minimumScaleFactor(0.68)
            .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private var metadataLine: some View {
        let hasCategory = categoryText?.isEmpty == false
        let hasLocation = locationText?.isEmpty == false

        if hasCategory || hasLocation {
            HStack(spacing: 8) {
                if let categoryText, !categoryText.isEmpty {
                    Label(categoryText, systemImage: categorySystemImage ?? "tag.fill")
                        .lineLimit(1)
                        .layoutPriority(1)
                }

                if let locationText, !locationText.isEmpty {
                    Label(locationText, systemImage: "mappin.and.ellipse")
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                }
            }
            .font(.az(TochikanDesign.FontSize.smallMeta, .bold))
            .foregroundStyle(.black.opacity(0.45))
        }
    }

    private var trimmedCaption: String {
        caption.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
