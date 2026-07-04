import SwiftUI

struct TochikanPageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    private let trailing: Trailing

    init(title: String, subtitle: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.az(TochikanDesign.FontSize.pageTitle, .bold))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.az(TochikanDesign.FontSize.pageSubtitle, .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 16)

            trailing
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }
}

extension TochikanPageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) {
            EmptyView()
        }
    }
}

struct TochikanPageHeaderActionGroup<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 16) {
            content
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 18)
        .frame(height: 58)
        .background(Color(.systemBackground), in: Capsule())
        .tochikanShadow(TochikanDesign.Shadow.small)
        .overlay {
            Capsule()
                .stroke(.black.opacity(0.08), lineWidth: 1)
        }
    }
}
