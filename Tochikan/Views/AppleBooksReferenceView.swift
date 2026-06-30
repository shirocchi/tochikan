import SwiftUI
import UIKit

struct AppleBooksReferenceView: View {
    var body: some View {
        AppleBooksReferenceSearchView()
            .toolbarBackground(.visible, for: .tabBar)
    }
}

private struct AppleBooksReferenceSearchView: View {
    @State private var config: AppleBooksReferenceHeroConfig = .init()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 15) {
                    ForEach(appleBooksReferenceBooks) { book in
                        AppleBooksReferenceListBookCardView(book: book, config: $config)
                    }
                }
                .padding(15)
            }
            .navigationTitle("Search")
            .allowsHitTesting(config.selectedBook == nil)
        }
        .overlay {
            if config.selectedBook != nil {
                AppleBooksReferenceSearchDetailView(config: $config)
            }
        }
    }
}

private struct AppleBooksReferenceListBookCardView: View {
    var book: AppleBooksReferenceBook
    @Binding var config: AppleBooksReferenceHeroConfig
    @State private var thumbnailSize: CGSize = .zero
    @State private var frameRect: CGRect = .zero

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Image(book.thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .opacity(config.selectedBook?.id == book.id ? 0 : 1)
                    .animation(.none, value: config.showDetailView)
                    .onGeometryChange(for: CGSize.self) {
                        $0.size
                    } action: { newValue in
                        thumbnailSize = newValue
                    }
            }
            .frame(width: 80)

            VStack(alignment: .leading, spacing: 4) {
                Text(book.title)
                    .fontWeight(.bold)

                Text(book.author)
                    .font(.az(16))

                Text("\(Image(systemName: "star.fill")) 4.8 (32)")
                    .font(.az(16))
                    .foregroundStyle(.gray)
            }

            Spacer()

            Button("GET") {

            }
            .foregroundStyle(.primary)
            .tint(.gray.opacity(0.15))
            .buttonBorderShape(.capsule)
            .buttonStyle(.borderedProminent)
        }
        .contentShape(.rect)
        .onTapGesture {
            config.sourceFrame = frameRect
            config.sourceThumbnailSize = thumbnailSize
            config.selectedBook = book

            Task { @MainActor in
                config.scrollPosition.scrollTo(id: book.id)
                try? await Task.sleep(for: .seconds(0.01))
                withAnimation(.easeInOut(duration: 0.3)) {
                    config.showDetailView = true
                }
            }
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: { newValue in
            frameRect = newValue
        }
        .onChange(of: config.scrollPosition.viewID(type: String.self)) { _, newValue in
            if newValue == book.id {
                config.selectedBook = book
                config.sourceFrame = frameRect
            }
        }
    }
}

private struct AppleBooksReferenceSearchDetailView: View {
    @Binding var config: AppleBooksReferenceHeroConfig
    @State private var isAnyBookCardScrolled: Bool = false
    @Namespace private var animation

    var body: some View {
        GeometryReader { geometry in
            let safeArea = geometry.safeAreaInsets
            let parentPadding: CGFloat = 15

            Rectangle()
                .fill(.gray.opacity(config.showDetailView ? 0.75 : 0))
                .ignoresSafeArea()

            let scaleX = config.sourceThumbnailSize.width / (geometry.size.width - (parentPadding * 2))
            let aspectScale = scaleX

            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(appleBooksReferenceBooks) { book in
                        AppleBooksReferenceBookCardView(
                            book: book,
                            parentHorizontalPadding: parentPadding,
                            size: geometry.size,
                            animationID: animation,
                            config: $config
                        ) { isScrolled in
                            isAnyBookCardScrolled = isScrolled
                        } onClose: {
                            withAnimation(.easeInOut(duration: 0.3), completionCriteria: .removed) {
                                config.showDetailView = false
                            } completion: {
                                config.reset()
                            }
                        }
                        .frame(width: geometry.size.width - (parentPadding * 2))
                        .zIndex(config.activeID == book.id ? 1000 : 0)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollClipDisabled()
            .safeAreaPadding(parentPadding)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollPosition($config.scrollPosition)
            .scrollDisabled(isAnyBookCardScrolled)
            .scrollIndicators(.hidden)
            .offset(
                x: config.showDetailView ? 0 : -parentPadding,
                y: config.showDetailView ? 0 : -parentPadding
            )
            .scaleEffect(
                config.showDetailView ? 1 : aspectScale,
                anchor: .topLeading
            )
            .overlay(alignment: .topLeading) {
                if let selectedBook = config.selectedBook, !config.showDetailView {
                    Image(selectedBook.thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .matchedGeometryEffect(id: selectedBook.id, in: animation)
                        .frame(maxWidth: 80)
                        .transition(.offset(y: 1))
                        .offset(x: config.thumbnailCenterOffsetX / 2)
                }
            }
            .offset(
                x: config.showDetailView ? 0 : config.sourceFrame.minX,
                y: config.showDetailView ? 0 : (config.sourceFrame.minY - safeArea.top)
            )
        }
        .onChange(of: config.scrollPosition.viewID(type: String.self)) { _, newValue in
            config.activeID = newValue
        }
    }
}

private struct AppleBooksReferenceBookCardView: View {
    var book: AppleBooksReferenceBook
    var parentHorizontalPadding: CGFloat = 15
    var size: CGSize
    var animationID: Namespace.ID
    @Binding var config: AppleBooksReferenceHeroConfig
    var isScrolled: (Bool) -> Void
    var onClose: () -> Void

    @State private var scrollProperties: ScrollGeometry = .init(
        contentOffset: .zero,
        contentSize: .zero,
        contentInsets: .init(),
        containerSize: .zero
    )
    @State private var scrollPosition: ScrollPosition = .init()
    @State private var isPageScrolled: Bool = false

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 15) {
                topCardView()
                    .containerRelativeFrame(.vertical) { value, _ in
                        value * 0.9
                    }

                otherTextContents()
                    .padding(.horizontal, 15)
                    .frame(maxWidth: size.width - (parentHorizontalPadding * 2))
                    .padding(.bottom, 50)
            }
            .padding(.horizontal, -parentHorizontalPadding * scrollProperties.appleBooksReferenceTopInsetProgress)
        }
        .scrollPosition($scrollPosition)
        .scrollClipDisabled()
        .onScrollGeometryChange(for: ScrollGeometry.self, of: {
            $0
        }, action: { _, newValue in
            scrollProperties = newValue
            isPageScrolled = newValue.appleBooksReferenceOffsetY > 0
        })
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(AppleBooksReferenceBookScrollEnd(topInset: scrollProperties.contentInsets.top))
        .onChange(of: isPageScrolled) { _, newValue in
            isScrolled(newValue)
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 15,
                                   bottomLeadingRadius: 0,
                                   bottomTrailingRadius: 0,
                                   topTrailingRadius: 15)
                .fill(.background)
                .ignoresSafeArea(.all, edges: .bottom)
                .offset(y: scrollProperties.appleBooksReferenceOffsetY > 0 ? 0 : -scrollProperties.appleBooksReferenceOffsetY)
                .padding(.horizontal, -parentHorizontalPadding * scrollProperties.appleBooksReferenceTopInsetProgress)
                .scaleEffect(y: isExpanded ? 1.5 : 1, anchor: .top)
                .opacity(isExpanded ? 1 : 0)
        }
    }

    private var isExpanded: Bool {
        config.showDetailView
    }

    private func topCardView() -> some View {
        VStack(spacing: 15) {
            fixedHeaderView()
                .opacity(isExpanded ? 1 : 0)

            ZStack {
                if config.selectedBook?.id != book.id {
                    Image(book.thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(isExpanded ? 1 : 0)
                } else {
                    if isExpanded {
                        Image(book.thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .matchedGeometryEffect(id: book.id, in: animationID)
                            .transition(.offset(y: 1))
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.top, 10)

            Group {
                Text(book.title)
                    .appleBooksReferenceSerifText(.az(22), weight: .bold)

                Button {

                } label: {
                    HStack(spacing: 6) {
                        Text(book.author)

                        Image(systemName: "chevron.right")
                            .font(.az(16))
                    }
                }
                .padding(.top, -5)

                Label(book.rating, systemImage: "star.fill")
                    .font(.az(12))
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("Book")
                            .fontWeight(.semibold)

                        Image(systemName: "info.circle")
                            .font(.az(12))
                    }

                    Text("45 Pages")
                        .font(.az(12))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button {

                        } label: {
                            Label("Sample", systemImage: "book.pages")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                        }
                        .tint(.white.opacity(0.2))

                        Button {

                        } label: {
                            Text("Get")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                        }
                        .foregroundStyle(.black)
                        .tint(.white)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 5)
                }
                .padding(15)
                .background(.white.opacity(0.2), in: .rect(cornerRadius: 15))
            }
            .opacity(isExpanded ? 1 : 0)
        }
        .foregroundStyle(.white)
        .padding(15)
        .frame(maxWidth: size.width - (parentHorizontalPadding * 2))
        .frame(maxWidth: .infinity)
        .background {
            Rectangle()
                .fill(book.color.gradient)
                .opacity(isExpanded ? 1 : 0)
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 15,
                                          bottomLeadingRadius: 0,
                                          bottomTrailingRadius: 0,
                                          topTrailingRadius: 15))
    }

    private func otherTextContents() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("From the Publisher")
                .appleBooksReferenceSerifText(.az(20), weight: .semibold)

            Text(appleBooksReferenceDummyText)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .lineLimit(5)

            Text("Requirements")
                .appleBooksReferenceSerifText(.az(20), weight: .semibold)
                .padding(.top, 15)

            VStack(alignment: .leading, spacing: 4) {
                Text("Apple Books")

                Text("Requires iOS 12 or macOS 10.14 or later")
                    .foregroundStyle(.secondary)

                Text("iBooks")
                    .padding(.top, 5)

                Text("Requires iBooks 3 and iOS 4.3 or later")
                    .foregroundStyle(.secondary)

                Text("Versions")
                    .font(.az(20))
                    .fontWeight(.semibold)
                    .padding(.top, 25)

                Text("Updated Mar 16 2022")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 5)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .opacity(isExpanded ? 1 : 0)
    }

    private func fixedHeaderView() -> some View {
        HStack(spacing: 10) {
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }

            Spacer()

            Button {

            } label: {
                Image(systemName: "plus.circle.fill")
            }

            Button {

            } label: {
                Image(systemName: "ellipsis.circle.fill")
            }
        }
        .buttonStyle(.plain)
        .font(.az(28))
        .foregroundStyle(.white, .white.tertiary)
        .background {
            GeometryReader { geometry in
                AppleBooksReferenceTransparentBlurView()
                    .frame(height: scrollProperties.contentInsets.top + 50)
                    .blur(radius: 10, opaque: false)
                    .frame(height: geometry.size.height, alignment: .bottom)
            }
            .opacity(scrollProperties.appleBooksReferenceTopInsetProgress)
        }
        .padding(.horizontal, -parentHorizontalPadding * scrollProperties.appleBooksReferenceTopInsetProgress)
        .offset(y: scrollProperties.appleBooksReferenceOffsetY < parentHorizontalPadding ? 0 : scrollProperties.appleBooksReferenceOffsetY - parentHorizontalPadding)
        .zIndex(1000)
    }
}

private struct AppleBooksReferenceBookScrollEnd: ScrollTargetBehavior {
    var topInset: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        if target.rect.minY < topInset {
            target.rect.origin = .zero
        }
    }
}

private struct AppleBooksReferenceTransparentBlurView: UIViewRepresentable {
    func makeUIView(context: Context) -> AppleBooksReferenceCustomBlurView {
        AppleBooksReferenceCustomBlurView(effect: .init(style: .systemUltraThinMaterial))
    }

    func updateUIView(_ uiView: AppleBooksReferenceCustomBlurView, context: Context) {

    }
}

private final class AppleBooksReferenceCustomBlurView: UIVisualEffectView {
    init(effect: UIBlurEffect) {
        super.init(effect: effect)
        setup()
    }

    private func setup() {
        removeAllFilters()

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            DispatchQueue.main.async {
                self.removeAllFilters()
            }
        }
    }

    private func removeAllFilters() {
        if let filterLayer = layer.sublayers?.first {
            filterLayer.filters = []
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct AppleBooksReferenceHeroConfig {
    var scrollPosition: ScrollPosition = .init(idType: String.self)
    var showDetailView: Bool = false
    var selectedBook: AppleBooksReferenceBook?
    var sourceFrame: CGRect = .zero
    var sourceThumbnailSize: CGSize = .init(width: 80, height: 110)
    var activeID: String?

    mutating func reset() {
        selectedBook = nil
        scrollPosition = .init(idType: String.self)
        sourceFrame = .zero
        sourceThumbnailSize = .init(width: 80, height: 100)
        activeID = nil
    }

    var thumbnailCenterOffsetX: CGFloat {
        80.0 - sourceThumbnailSize.width
    }
}

private struct AppleBooksReferenceBook: Identifiable {
    var id: String = UUID().uuidString
    var title: String
    var author: String
    var rating: String
    var thumbnail: String
    var color: Color
}

private let appleBooksReferenceBooks: [AppleBooksReferenceBook] = [
    .init(
        title: "The Lexington Letter",
        author: "Anonymous",
        rating: "4.8 (32) • Crime & Thrillers",
        thumbnail: "Book 1",
        color: Color("Book 1")
    ),
    .init(
        title: "The You You Are",
        author: "Dr. Ricken Lazlo Hale, PhD",
        rating: "4.5 (6) • Health & Wellness",
        thumbnail: "Book 2",
        color: Color("Book 2")
    ),
    .init(
        title: "iPhone User Guide",
        author: "Apple Inc.",
        rating: "4.8 (878)",
        thumbnail: "Book 3",
        color: Color("Book 3")
    ),
    .init(
        title: "Final Cut Pro User Guide",
        author: "Apple Inc.",
        rating: "4.5 (698)",
        thumbnail: "Book 4",
        color: Color("Book 4")
    )
]

private let appleBooksReferenceDummyText: String = "Lorem Ipsum is simply dummy text of the printing and typesetting industry. Lorem Ipsum has been the industry's standard dummy text ever since the 1500s, when an unknown printer took a galley of type and scrambled it to make a type specimen book. It has survived not only five centuries, but also the leap into electronic typesetting, remaining essentially unchanged. It was popularised in the 1960s with the release of Letraset sheets containing Lorem Ipsum passages, and more recently with desktop publishing software like Aldus PageMaker including versions of Lorem Ipsum."

private extension ScrollGeometry {
    var appleBooksReferenceOffsetY: CGFloat {
        contentOffset.y + contentInsets.top
    }

    var appleBooksReferenceTopInsetProgress: CGFloat {
        guard contentInsets.top > 0 else { return 0 }
        return max(min(appleBooksReferenceOffsetY / contentInsets.top, 1), 0)
    }
}

private extension View {
    func appleBooksReferenceSerifText(_ font: Font, weight: Font.Weight) -> some View {
        self
            .font(font)
            .fontWeight(weight)
    }
}

#Preview {
    AppleBooksReferenceView()
}
