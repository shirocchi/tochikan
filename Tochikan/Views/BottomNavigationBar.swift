import SwiftUI

struct BottomNavigationItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    let systemImage: String
    var selectedSystemImage: String? = nil
    var isAction: Bool = false
}

struct FloatingNavigationControls<ID: Hashable>: View {
    let items: [BottomNavigationItem<ID>]
    let selected: ID
    let action: ID
    let onSelect: (ID) -> Void

    private let sheetHeight: CGFloat = 80
    private let bottomOverlapHeight: CGFloat = 44

    var body: some View {
        ZStack(alignment: .top) {
            navigationSurface

            HStack(spacing: 10) {
                ForEach(items) { item in
                    Button {
                        TochikanHaptics.selection()
                        onSelect(item.id)
                    } label: {
                        navigationButton(for: item)
                    }
                    .buttonStyle(FloatingNavigationButtonStyle())
                    .accessibilityLabel(item.title)
                }
            }
            .frame(maxWidth: 400)
            .padding(.horizontal, 26)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .frame(height: sheetHeight, alignment: .top)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func navigationButton(for item: BottomNavigationItem<ID>) -> some View {
        let isSelected = item.id == selected
        let isAction = item.id == action || item.isAction
        let systemName = iconName(for: item, isSelected: isSelected)
        let fontSize: CGFloat = isAction ? TochikanDesign.FontSize.actionIcon : TochikanDesign.FontSize.navIcon
        let foregroundColor = foregroundColor(isSelected: isSelected, isAction: isAction)

        return ZStack {
            if isSelected || isAction {
                Circle()
                    .fill((isAction ? Color.accentColor : Color.primary).opacity(isAction ? 0.16 : 0.08))
                    .frame(width: isAction ? 52 : 46, height: isAction ? 52 : 46)
                    .transition(.scale(scale: 0.72).combined(with: .opacity))
            }

            NavigationSheetFlipIcon(systemName: systemName,
                                    fontSize: fontSize,
                                    foregroundColor: foregroundColor,
                                    flipKey: "\(systemName)-\(isSelected)-\(isAction)")
        }
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .contentShape(Rectangle())
        .animation(TochikanDesign.Motion.settle, value: isSelected)
    }

    private func iconName(for item: BottomNavigationItem<ID>, isSelected: Bool) -> String {
        if isSelected, let selectedSystemImage = item.selectedSystemImage {
            return selectedSystemImage
        }
        return item.systemImage
    }

    private func foregroundColor(isSelected: Bool, isAction: Bool) -> Color {
        if isAction {
            return .primary
        }
        return isSelected ? .primary : Color(.systemGray3)
    }

    private var navigationSurface: some View {
        UnevenRoundedRectangle(topLeadingRadius: TochikanDesign.Radius.navigationSheet,
                               bottomLeadingRadius: 0,
                               bottomTrailingRadius: 0,
                               topTrailingRadius: TochikanDesign.Radius.navigationSheet,
                               style: .continuous)
            .fill(Color(.systemBackground))
            .overlay {
                UnevenRoundedRectangle(topLeadingRadius: TochikanDesign.Radius.navigationSheet,
                                       bottomLeadingRadius: 0,
                                       bottomTrailingRadius: 0,
                                       topTrailingRadius: TochikanDesign.Radius.navigationSheet,
                                       style: .continuous)
                    .stroke(.primary.opacity(0.08), lineWidth: 1)
            }
            .tochikanShadow(TochikanDesign.Shadow.floating)
            .background(alignment: .bottom) {
                Color(.systemBackground)
                    .frame(height: bottomOverlapHeight)
                    .offset(y: bottomOverlapHeight)
            }
    }
}

private struct NavigationSheetFlipIcon: View {
    let systemName: String
    let fontSize: CGFloat
    let foregroundColor: Color
    let flipKey: String

    @State private var displayedSystemName: String
    @State private var displayedFontSize: CGFloat
    @State private var displayedForegroundColor: Color
    @State private var rotationDegrees: Double = 0
    @State private var verticalOffset: CGFloat = 0
    @State private var scale: CGFloat = 1
    @State private var opacity: Double = 1
    @State private var flipTask: Task<Void, Never>?

    init(systemName: String, fontSize: CGFloat, foregroundColor: Color, flipKey: String) {
        self.systemName = systemName
        self.fontSize = fontSize
        self.foregroundColor = foregroundColor
        self.flipKey = flipKey
        _displayedSystemName = State(initialValue: systemName)
        _displayedFontSize = State(initialValue: fontSize)
        _displayedForegroundColor = State(initialValue: foregroundColor)
    }

    var body: some View {
        Image(systemName: displayedSystemName)
            .font(.az(displayedFontSize))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(displayedForegroundColor)
            .opacity(opacity)
            .scaleEffect(scale)
            .offset(y: verticalOffset)
            .rotation3DEffect(.degrees(rotationDegrees),
                              axis: (x: 0, y: 1, z: 0),
                              perspective: 0.55)
            .onChange(of: flipKey) { _, _ in
                flip(to: systemName, fontSize: fontSize, foregroundColor: foregroundColor)
            }
            .onDisappear {
                flipTask?.cancel()
            }
    }

    private func flip(to systemName: String, fontSize: CGFloat, foregroundColor: Color) {
        flipTask?.cancel()
        flipTask = Task { @MainActor in
            withAnimation(.easeOut(duration: 0.13)) {
                rotationDegrees = 90
                verticalOffset = -7
                scale = 1.08
                opacity = 0.70
            }

            try? await Task.sleep(nanoseconds: 130_000_000)
            guard !Task.isCancelled else { return }

            displayedSystemName = systemName
            displayedFontSize = fontSize
            displayedForegroundColor = foregroundColor
            rotationDegrees = -90

            withAnimation(.spring(response: 0.28, dampingFraction: 0.68)) {
                rotationDegrees = 0
                verticalOffset = 0
                scale = 1
                opacity = 1
            }
        }
    }
}

private struct FloatingNavigationButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
