import SwiftUI

struct PublishedListHeroEffectConfig: Equatable {
    var expandDetailView = false
    var sourceIndex: Int?
    var dismissIndex: Int?
    var activeShelfID: String?

    var spacing: CGFloat = 10
    var destinationCornerRadius: CGFloat = 30
}

struct PublishedListSourceHeroScrollView<Content: View, Data: RandomAccessCollection>: View where Data.Element: Identifiable {
    @Binding var config: PublishedListHeroEffectConfig

    let shelfID: String
    let namespace: Namespace.ID
    var cardWidth: CGFloat = 156
    var data: Data
    var id: KeyPath<Data.Element, UUID>
    @ViewBuilder var content: (Data.Element) -> Content

    @State private var scrollPosition: ScrollPosition = .init()

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: config.spacing) {
                    ForEach(data, id: id) { item in
                        ZStack {
                            if !isExpandedSource {
                                content(item)
                                    .background {
                                        Rectangle()
                                            .foregroundStyle(.clear)
                                            .matchedGeometryEffect(id: item[keyPath: id], in: namespace)
                                    }
                            }
                        }
                        .frame(width: cardWidth, height: size.height, alignment: .top)
                        .contentShape(.rect)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            .scrollPosition($scrollPosition)
            .scrollClipDisabled()
            .onChange(of: config.dismissIndex) { _, newValue in
                guard config.activeShelfID == shelfID, let index = newValue else { return }
                let contentWidth = CGFloat(index) * cardWidth
                let spacing = config.spacing * CGFloat(index)
                scrollPosition.scrollTo(x: contentWidth + spacing)
            }
        }
        .allowsHitTesting(config.sourceIndex == nil)
    }

    private var isExpandedSource: Bool {
        config.expandDetailView && config.activeShelfID == shelfID
    }
}

struct PublishedListDetailHeroScrollView<Content: View, Data: RandomAccessCollection>: View where Data.Element: Identifiable {
    @Binding var config: PublishedListHeroEffectConfig

    let namespace: Namespace.ID
    var data: Data
    var id: KeyPath<Data.Element, UUID>
    @ViewBuilder var content: (Data.Element, CGFloat) -> Content

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size

            if let sourceIndex = config.sourceIndex, config.expandDetailView, !data.isEmpty {
                let count = max(data.count - 1, 1)
                let anchorX = (CGFloat(sourceIndex) * size.width) / (CGFloat(count) * size.width)

                ScrollView(.horizontal) {
                    HStack(spacing: config.spacing) {
                        ForEach(data, id: id) { item in
                            Rectangle()
                                .foregroundStyle(.clear)
                                .overlay {
                                    GeometryReader { innerProxy in
                                        let innerSize = innerProxy.size
                                        let progress = max(min(innerSize.width / size.width, 1), 0)

                                        content(item, progress)
                                            .frame(width: size.width, height: size.height)
                                            .frame(width: innerSize.width, height: innerSize.height, alignment: .top)
                                            .background(.background)
                                            .clipShape(.rect(cornerRadius: config.destinationCornerRadius))
                                    }
                                }
                                .matchedGeometryEffect(id: item[keyPath: id], in: namespace)
                                .frame(width: size.width, height: size.height)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
                .defaultScrollAnchor(.init(x: anchorX, y: 0.5), for: .initialOffset)
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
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
                Rectangle()
                    .fill(.gray.opacity(0.75))
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(config.sourceIndex != nil)
    }
}
