import SwiftUI

struct BooksHeroEffectReferenceView: View {
    @State private var config: BooksHeroReferenceScrollHeroEffectConfig = .init()
    @State private var config1: BooksHeroReferenceScrollHeroEffectConfig = .init()
    @Namespace private var namespace

    var body: some View {
        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 20) {
                    scenericScrollView()

                    illustrationsScrollView()
                }
            }
            .safeAreaPadding(.horizontal, 15)
            .navigationTitle("Photos")
            .toolbarTitleDisplayMode(.inlineLarge)
        }
        .overlay {
            ZStack {
                BooksHeroReferenceDetailHeroeEffectScrollView(config: $config,
                                                              namespace: namespace,
                                                              data: booksHeroReferenceSceneric,
                                                              id: \.id) { item, progress in
                    BooksHeroReferenceDetailItemView(config: $config,
                                                     photo: item,
                                                     progress: progress,
                                                     namespace: namespace)
                }

                BooksHeroReferenceDetailHeroeEffectScrollView(config: $config1,
                                                              namespace: namespace,
                                                              data: booksHeroReferenceIllustrations,
                                                              id: \.id) { item, progress in
                    BooksHeroReferenceDetailItemView(config: $config1,
                                                     photo: item,
                                                     progress: progress,
                                                     namespace: namespace)
                }
            }
            .safeAreaPadding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private func scenericScrollView() -> some View {
        Section("Sceneric") {
            BooksHeroReferenceSourceHeroeEffectScrollView(config: $config,
                                                          namespace: namespace,
                                                          data: booksHeroReferenceSceneric,
                                                          id: \.id) { item in
                imageView(item)
                    .onTapGesture {
                        if let index = booksHeroReferenceSceneric.firstIndex(where: { $0.id == item.id }) {
                            withAnimation(.interpolatingSpring(duration: 0.3)) {
                                config.sourceIndex = index
                                config.expandDetailView = true
                            }
                        }
                    }
                    .transition(.offset(x: 1))
            }
            .frame(height: 220)
            .scrollIndicators(.hidden)
        }
        .font(.az(22, .bold))
    }

    @ViewBuilder
    private func illustrationsScrollView() -> some View {
        Section("Illustartions") {
            BooksHeroReferenceSourceHeroeEffectScrollView(config: $config1,
                                                          namespace: namespace,
                                                          data: booksHeroReferenceIllustrations,
                                                          id: \.id) { item in
                imageView(item)
                    .onTapGesture {
                        if let index = booksHeroReferenceIllustrations.firstIndex(where: { $0.id == item.id }) {
                            withAnimation(.interpolatingSpring(duration: 0.3)) {
                                config1.sourceIndex = index
                                config1.expandDetailView = true
                            }
                        }
                    }
                    .transition(.offset(x: 1))
            }
            .frame(height: 220)
            .scrollIndicators(.hidden)
        }
        .font(.az(22, .bold))
    }

    @ViewBuilder
    private func imageView(_ item: BooksHeroReferencePhoto) -> some View {
        Rectangle()
            .foregroundStyle(.clear)
            .overlay {
                Image(item.assetName)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
            .clipShape(.rect(cornerRadius: 10))
            .matchedGeometryEffect(id: item.imageID, in: namespace)
    }
}

private struct BooksHeroReferenceDetailItemView: View {
    @Binding var config: BooksHeroReferenceScrollHeroEffectConfig
    var photo: BooksHeroReferencePhoto
    var progress: CGFloat
    var namespace: Namespace.ID

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 15) {
                Image(photo.assetName)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 160, height: 220)
                    .clipShape(.rect(cornerRadius: 20))
                    .matchedGeometryEffect(id: photo.imageID, in: namespace)

                VStack(spacing: 12) {
                    Text(photo.author)
                        .font(.az(20, .bold))

                    Text("Lorem Ipsum is simply dummy text of the printing and typesetting industry. Lorem Ipsum has been the industry's standard dummy text ever since the 1500s, when an unknown printer took a galley of type and scrambled it to make a type specimen book.\n\nIt has survived not only five centuries, but also the leap into electronic typesetting, remaining essentially unchanged. It was popularised in the 1960s with the release of Letraset sheets containing Lorem Ipsum passages, and more recently with desktop publishing software like Aldus PageMaker including versions of Lorem Ipsum")
                        .font(.az(14))
                        .foregroundStyle(.secondary)
                        .kerning(0.5)
                }
                .compositingGroup()
                .blur(radius: blur)
                .opacity(opacity)
                .padding(.top, 10)
            }
            .padding(15)
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar()
                .compositingGroup()
                .blur(radius: blur)
                .opacity(opacity)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(.interpolatingSpring(duration: 0.3)) {
                    config.expandDetailView = false
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.az(24))
                    .foregroundStyle(Color.primary.secondary)
                    .padding(15)
                    .contentShape(.rect)
            }
            .opacity(opacity)
        }
    }

    @ViewBuilder
    private func bottomBar() -> some View {
        HStack(spacing: 10) {
            Button {

            } label: {
                Text("+Favourites")
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
            }
            .tint(.red)

            Button {

            } label: {
                Text("Download")
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
            }
            .tint(.blue)
        }
        .font(.az(16))
        .fontWeight(.semibold)
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private var opacity: CGFloat {
        progress > 0.7 ? min((progress - 0.7) * 3.4, 1) : 0
    }

    private var blur: CGFloat {
        (1 - progress) * 6
    }
}

private struct BooksHeroReferenceScrollHeroEffectConfig {
    var expandDetailView: Bool = false
    var sourceIndex: Int?
    var dismissIndex: Int?
    var spacing: CGFloat = 10
    var destinationCornerRadius: CGFloat = 30
}

private struct BooksHeroReferenceSourceHeroeEffectScrollView<Content: View, Data: RandomAccessCollection>: View where Data.Element: Identifiable {
    @Binding var config: BooksHeroReferenceScrollHeroEffectConfig
    var namespace: Namespace.ID
    var cardWidth: CGFloat = 160
    var data: Data
    var id: KeyPath<Data.Element, UUID>
    @ViewBuilder var content: (Data.Element) -> Content

    @State private var scrollPosition: ScrollPosition = .init()

    var body: some View {
        GeometryReader {
            let size = $0.size

            ScrollView(.horizontal) {
                HStack(spacing: config.spacing) {
                    ForEach(data, id: id) { item in
                        ZStack {
                            if !config.expandDetailView {
                                content(item)
                                    .background {
                                        Rectangle()
                                            .foregroundStyle(.clear)
                                            .matchedGeometryEffect(id: item.id, in: namespace)
                                    }
                            }
                        }
                        .frame(width: cardWidth, height: size.height)
                        .contentShape(.rect)
                    }
                }
            }
            .scrollPosition($scrollPosition)
            .scrollClipDisabled()
            .onChange(of: config.dismissIndex) { _, newValue in
                guard let index = newValue else { return }
                let contentWidth = CGFloat(index) * cardWidth
                let spacing = config.spacing * CGFloat(index)
                scrollPosition.scrollTo(x: contentWidth + spacing)
            }
        }
        .allowsHitTesting(config.sourceIndex == nil)
    }
}

private struct BooksHeroReferenceDetailHeroeEffectScrollView<Content: View, Data: RandomAccessCollection>: View where Data.Element: Identifiable {
    @Binding var config: BooksHeroReferenceScrollHeroEffectConfig
    var namespace: Namespace.ID
    var data: Data
    var id: KeyPath<Data.Element, UUID>
    @ViewBuilder var content: (Data.Element, CGFloat) -> Content

    var body: some View {
        GeometryReader {
            let size = $0.size

            if let sourceIndex = config.sourceIndex, config.expandDetailView {
                let anchorX: CGFloat = (CGFloat(sourceIndex) * size.width) / (CGFloat(data.count - 1) * size.width)

                ScrollView(.horizontal) {
                    HStack(spacing: config.spacing) {
                        ForEach(data, id: id) { item in
                            Rectangle()
                                .foregroundStyle(.clear)
                                .overlay {
                                    GeometryReader {
                                        let innerSize = $0.size
                                        let progress = max(min(innerSize.width / size.width, 1), 0)

                                        content(item, progress)
                                            .frame(
                                                width: size.width,
                                                height: size.height
                                            )
                                            .frame(
                                                width: innerSize.width,
                                                height: innerSize.height,
                                                alignment: .top
                                            )
                                            .background(.background)
                                            .clipShape(.rect(cornerRadius: config.destinationCornerRadius))
                                    }
                                }
                                .matchedGeometryEffect(id: item.id, in: namespace)
                                .frame(width: size.width, height: size.height)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
                .defaultScrollAnchor(.init(x: anchorX, y: 0.5), for: .initialOffset)
                .scrollClipDisabled()
                .onScrollPhaseChange { oldPhase, newPhase, context in
                    guard oldPhase != .idle && newPhase == .idle else { return }
                    let geometry = context.geometry
                    let offset = geometry.contentOffset.x + geometry.contentInsets.leading
                    let index = Int((offset / size.width).rounded())

                    guard config.sourceIndex != index else { return }
                    config.dismissIndex = index
                }
                .onDisappear {
                    config = .init()
                }
            }
        }
        .background {
            if config.expandDetailView {
                ZStack {
                    Rectangle()
                        .fill(.ultraThinMaterial)

                    Rectangle()
                        .fill(.black.opacity(0.3))
                }
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(config.sourceIndex != nil)
    }
}

private struct BooksHeroReferencePhoto: Identifiable {
    var id: UUID = .init()
    var assetName: String
    var author: String

    var imageID: String {
        "IMG:\(id.uuidString)"
    }
}

private let booksHeroReferenceSceneric: [BooksHeroReferencePhoto] = [
    .init(assetName: "S1", author: "Eberhard Grossgasteiger"),
    .init(assetName: "S2", author: "Symeon Ekizoglou"),
    .init(assetName: "S3", author: "Mikhail Nilov"),
    .init(assetName: "S4", author: "Dalton Douglas")
]

private let booksHeroReferenceIllustrations: [BooksHeroReferencePhoto] = [
    .init(assetName: "I1", author: "Moose Photos"),
    .init(assetName: "I2", author: "Steve Johnson"),
    .init(assetName: "I3", author: "Johannes Plenio"),
    .init(assetName: "I4", author: "Steve Johnson")
]

#Preview {
    BooksHeroEffectReferenceView()
}
